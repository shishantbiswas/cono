module autobahn_client;

/**
 * autobahn_client - Autobahn-style WebSocket conformance client.
 *
 * Connects to a running WebSocket server and exercises the RFC 6455 behaviors
 * that the Autobahn testsuite checks, over real TCP sockets, using
 * co-fibers so client code looks synchronous over libuv (same pattern as
 * lib/cono-uv).
 *
 * Each conformance case opens its own TCP connection + WebSocket handshake,
 * so cases that close the connection don't break later cases.
 *
 * Fiber model:
 *   - loop fiber runs uv_run() and processes libuv events.
 *   - a driver fiber runs the cases one by one; each case opens a connection,
 *     does the handshake, runs its frames, then returns to the driver.
 *   - read/write/connect callbacks switch between the loop fiber and the
 *     current worker/driver fiber (sync-over-libuv).
 *
 * Cases:
 *   - text echo, binary echo
 *   - ping / pong (payload echoed back)
 *   - close handshake echo (1000, 1001, 1002, 1008)
 *   - fragmented (continuation) text message
 *   - invalid UTF-8 in a text frame -> server must close with 1007
 *
 * Usage:
 *   c3c compile test/autobahn_client.c3
 *   ./autobahn_client ws://127.0.0.1:3000/ws
 *
 * Exit code is 0 only if every case passes.
 */

import std::io;
import std::core::string;
import std::core::mem;
import libc;

import async::tcp;
import async::event_loop;
import co;

import cono::websocket;

// ---------------------------------------------------------------------------
// Results
// ---------------------------------------------------------------------------

int g_pass = 0;
int g_fail = 0;

fn void check(bool cond, String name)
{
	if (cond) { g_pass++; io::printfn("  PASS %s", name); }
	else { g_fail++; io::eprintfn("  FAIL %s", name); }
}

// ---------------------------------------------------------------------------
// URL parsing: ws://host:port/path
// ---------------------------------------------------------------------------

struct ParsedUrl {
	String host;
	ushort port;
	String path;
}

// substring with exclusive end index (C3 `a..b` is inclusive on both ends).
fn String substr(String s, usz start, usz end_exclusive)
{
	if (start >= end_exclusive) { return (char[]){}; }
	return (String)s.ptr[start .. end_exclusive - 1];
}

fn bool parse_ws_url(String url, ParsedUrl* out)
{
	if (url.len < 6) { return false; }
	String rest = substr(url, 5, url.len); // strip "ws://"
	usz colon = rest.len;
	usz slash = rest.len;
	for (usz i = 0; i < rest.len; i++)
	{
		if (rest[i] == ':') { colon = i; }
		if (rest[i] == '/') { slash = i; break; }
	}
	String host;
	ushort port = 3000;
	String path = "/";
	if (slash < rest.len)
	{
		path = substr(rest, slash, rest.len);
		if (colon < slash)
		{
			host = substr(rest, 0, colon);
			String port_s = substr(rest, colon + 1, slash);
			port = 0;
			for (usz i = 0; i < port_s.len; i++)
			{
				if (port_s[i] >= '0' && port_s[i] <= '9')
				{ port = (ushort)(port * 10 + (port_s[i] - '0')); }
			}
		}
		else
		{
			host = substr(rest, 0, slash);
		}
	}
	else
	{
		if (colon < rest.len)
		{
			host = substr(rest, 0, colon);
			String port_s = substr(rest, colon + 1, rest.len);
			port = 0;
			for (usz i = 0; i < port_s.len; i++)
			{
				if (port_s[i] >= '0' && port_s[i] <= '9')
				{ port = (ushort)(port * 10 + (port_s[i] - '0')); }
			}
		}
		else
		{
			host = rest;
		}
	}
	out.host = host;
	out.port = port;
	out.path = path;
	return true;
}

// ---------------------------------------------------------------------------
// Fiber-wrapped TCP read/write (sync-over-libuv, same as lib/cono-uv)
// ---------------------------------------------------------------------------

struct ClientCtx {
	event_loop::EventLoop loop;
	tcp::TcpConnection* conn;
	co::CoThread* loop_fiber;
	co::CoThread* driver_fiber;
	co::CoThread* worker_fiber;
	ParsedUrl url;
	char[] read_buffer;
	bool read_done;
	bool write_done;
	bool done;
}

ClientCtx* g_client;
ClientCtx* g_loop_ctx;

fn void loop_entry(void* data)
{
	(void)data;
	g_loop_ctx.loop.run()!!;
}

fn char[] on_alloc(tcp::TcpConnection* conn, usz suggested_size, void* user_data)
{
	return (char[])mem::new_array(char, (long)suggested_size);
}

fn void on_read(tcp::TcpConnection* conn, char[] data, void* user_data)
{
	ClientCtx* cl = (ClientCtx*)user_data;
	conn.stop_read()!!;
	cl.read_buffer = data;
	cl.read_done = true;
	co::co_switch(cl.worker_fiber);
}

fn char[] read_sync(tcp::TcpConnection* conn, ClientCtx* cl)
{
	cl.read_done = false;
	conn.start_read(&on_alloc, &on_read, cl)!!;
	co::co_switch(cl.loop_fiber);
	return cl.read_buffer;
}

fn void on_write(tcp::TcpConnection* conn, int status, void* user_data)
{
	ClientCtx* cl = (ClientCtx*)user_data;
	cl.write_done = true;
	co::co_switch(cl.worker_fiber);
}

fn bool write_sync(tcp::TcpConnection* conn, char[] data, ClientCtx* cl)
{
	cl.write_done = false;
	if (catch err = conn.write(data, &on_write, cl))
	{
		io::eprintfn("[autobahn] write failed: %s", err);
		return false;
	}
	co::co_switch(cl.loop_fiber);
	return cl.write_done;
}

// ---------------------------------------------------------------------------
// WebSocket framing
// ---------------------------------------------------------------------------

// Read exactly one WebSocket frame, accumulating reads as necessary.
// Leftovers are kept in `buf` for the next call.
fn bool read_frame(tcp::TcpConnection* conn, ClientCtx* cl, DString* buf, websocket::WsFrame* out)
{
	while (true)
	{
		usz consumed = 0;
		int ok = 0;
		websocket::WsFrame f = websocket::ws_decode_frame(buf.str_view(), &consumed, &ok);
		if (ok)
		{
			*out = f;
			if ((usz)consumed < (usz)buf.len())
			{
				char[] leftover = (char[])buf.str_view()[consumed .. buf.len() - 1];
				buf.clear();
				buf.append(leftover);
			}
			else
			{
				buf.clear();
			}
			return true;
		}
		char[] chunk = read_sync(conn, cl);
		if (chunk.len == 0) { return false; } // EOF
		buf.append(chunk);
	}
}

// Perform the WebSocket upgrade handshake on an already-connected socket.
fn bool do_handshake(tcp::TcpConnection* conn, ClientCtx* cl)
{
	DString req_dstr;
	req_dstr.tinit();
	req_dstr.append("GET ");
	req_dstr.append(cl.url.path);
	req_dstr.append(" HTTP/1.1\r\n");
	req_dstr.append("Host: ");
	req_dstr.append(cl.url.host);
	req_dstr.append("\r\n");
	req_dstr.append("Upgrade: websocket\r\n");
	req_dstr.append("Connection: Upgrade\r\n");
	req_dstr.append("Sec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==\r\n");
	req_dstr.append("Sec-WebSocket-Version: 13\r\n");
	req_dstr.append("\r\n");
	char[] req = (char[])req_dstr.str_view();
	if (!write_sync(conn, req, cl)) { return false; }
	char[] resp = read_sync(conn, cl);
	bool ok = resp.len >= 12 && resp[0] == 'H' && resp[1] == 'T' && resp[2] == 'T' && resp[3] == 'P';
	if (!ok) { return false; }
	bool has_101 = false;
	for (usz i = 0; i + 11 < resp.len; i++)
	{
		if (resp[i] == '1' && resp[i+1] == '0' && resp[i+2] == '1') { has_101 = true; break; }
	}
	if (!has_101) { return false; }
	bool has_accept = false;
	for (usz i = 0; i + 23 < resp.len; i++)
	{
		if (resp[i] == 'S' && resp[i+1] == 'e' && resp[i+2] == 'c' && resp[i+3] == '-' &&
		    resp[i+4] == 'W' && resp[i+5] == 'e' && resp[i+6] == 'b' && resp[i+7] == 'S' &&
		    resp[i+8] == 'o' && resp[i+9] == 'c' && resp[i+10] == 'k' && resp[i+11] == 'e' &&
		    resp[i+12] == 't' && resp[i+13] == '-' && resp[i+14] == 'A' && resp[i+15] == 'c' &&
		    resp[i+16] == 'c' && resp[i+17] == 'e' && resp[i+18] == 'p' && resp[i+19] == 't')
		{ has_accept = true; break; }
	}
	return has_accept;
}

// ---------------------------------------------------------------------------
// Case function type and per-case worker fiber entry
// ---------------------------------------------------------------------------

alias CaseFn = fn bool(tcp::TcpConnection*, ClientCtx*, DString*);
CaseFn g_case_fn = null;
bool g_case_passed = false;
DString g_case_buf;

// Worker fiber entry for a single case. Runs handshake + case body, closes the
// connection, then returns to the driver fiber.
fn void case_worker_entry(void* data)
{
	(void)data;
	ClientCtx* cl = g_client;
	tcp::TcpConnection* conn = cl.conn;

	g_case_buf.tinit();
	if (do_handshake(conn, cl)) {
		g_case_passed = g_case_fn(conn, cl, &g_case_buf);
	}
	g_case_buf.free();

	conn.close();
	co::co_switch(cl.driver_fiber);
}

// ---------------------------------------------------------------------------
// Individual conformance cases
// ---------------------------------------------------------------------------

fn bool case_text_echo(tcp::TcpConnection* conn, ClientCtx* cl, DString* buf)
{
	char[] frame = websocket::ws_text_frame("hello autobahn", true);
	if (!write_sync(conn, frame, cl)) { return false; }
	websocket::WsFrame f;
	if (!read_frame(conn, cl, buf, &f)) { return false; }
	bool ok = f.opcode == 1 && f.fin && f.payload.len == 14 &&
		f.payload[0] == 'h' && f.payload[13] == 'n';
	free(f.payload.ptr);
	return ok;
}

fn bool case_binary_echo(tcp::TcpConnection* conn, ClientCtx* cl, DString* buf)
{
	char[] payload = (char[]){0xDE, 0xAD, 0xBE, 0xEF};
	char[] frame = websocket::ws_encode_frame(2, payload, true);
	if (!write_sync(conn, frame, cl)) { return false; }
	websocket::WsFrame f;
	if (!read_frame(conn, cl, buf, &f)) { return false; }
	bool ok = f.opcode == 2 && f.fin && f.payload.len == 4 &&
		f.payload[0] == 0xDE && f.payload[3] == 0xEF;
	free(f.payload.ptr);
	return ok;
}

fn bool case_ping_pong(tcp::TcpConnection* conn, ClientCtx* cl, DString* buf)
{
	char[] payload = (char[]){0x01, 0x02, 0x03};
	char[] frame = websocket::ws_encode_frame(9, payload, true);
	if (!write_sync(conn, frame, cl)) { return false; }
	websocket::WsFrame f;
	if (!read_frame(conn, cl, buf, &f)) { return false; }
	bool ok = f.opcode == 10 && f.fin && f.payload.len == 3 &&
		f.payload[0] == 0x01 && f.payload[2] == 0x03;
	free(f.payload.ptr);
	return ok;
}

fn bool case_fragmented(tcp::TcpConnection* conn, ClientCtx* cl, DString* buf)
{
	char[] f1 = websocket::ws_encode_frame(1, (char[]){'F','r','a','g'}, false);
	char[] f2 = websocket::ws_encode_frame(0, (char[]){'m','e','n','t'}, true);
	if (!write_sync(conn, f1, cl)) { return false; }
	if (!write_sync(conn, f2, cl)) { return false; }
	websocket::WsFrame f;
	if (!read_frame(conn, cl, buf, &f)) { return false; }
	bool ok = f.opcode == 1 && f.fin && f.payload.len == 8 &&
		f.payload[0] == 'F' && f.payload[7] == 't';
	free(f.payload.ptr);
	return ok;
}

fn bool case_invalid_utf8(tcp::TcpConnection* conn, ClientCtx* cl, DString* buf)
{
	char[] bad_utf8 = (char[]){0xFF, 0xFE, 0x00};
	char[] frame = websocket::ws_encode_frame(1, bad_utf8, true);
	if (!write_sync(conn, frame, cl)) { return false; }
	websocket::WsFrame f;
	if (!read_frame(conn, cl, buf, &f)) { return false; }
	int code = 0;
	if (f.payload.len >= 2) { code = ((int)(char)f.payload[0] << 8) | (int)(char)f.payload[1]; }
	free(f.payload.ptr);
	return f.opcode == 8 && code == 1007;
}

fn bool case_close(int code, tcp::TcpConnection* conn, ClientCtx* cl, DString* buf)
{
	char[] frame = websocket::ws_close_frame(code, (char[]){});
	if (!write_sync(conn, frame, cl)) { return false; }
	websocket::WsFrame f;
	if (!read_frame(conn, cl, buf, &f)) { return false; }
	int c = 0;
	if (f.payload.len >= 2) { c = ((int)(char)f.payload[0] << 8) | (int)(char)f.payload[1]; }
	free(f.payload.ptr);
	return f.opcode == 8 && c == code;
}

int g_case_code = 0;

fn bool case_close_dispatch(tcp::TcpConnection* conn, ClientCtx* cl, DString* buf)
{
	return case_close(g_case_code, conn, cl, buf);
}

// ---------------------------------------------------------------------------
// Connect callback: fires on the loop fiber when TCP connect completes.
// Switches to the case worker fiber.
// ---------------------------------------------------------------------------

fn void on_connect(tcp::TcpConnection* conn, int status, void* user_data)
{
	ClientCtx* cl = g_client;
	if (status != 0)
	{
		io::eprintfn("[autobahn] connect failed with status %d", status);
		cl.done = true;
		co::co_switch(cl.driver_fiber);
		return;
	}
	cl.conn = conn;
	cl.worker_fiber = co::co_create(1024 * 1024, &case_worker_entry);
	co::co_switch(cl.worker_fiber);
}

// ---------------------------------------------------------------------------
// Run one conformance case over a fresh TCP connection (called from driver).
// ---------------------------------------------------------------------------

fn void run_case(ClientCtx* cl, String name, CaseFn case_fn)
{
	tcp::TcpConnection*? conn_opt = tcp::create(&cl.loop);
	if (catch err = conn_opt)
	{
		io::eprintfn("[autobahn] %s: failed to create tcp connection: %s", name, err);
		check(false, name);
		return;
	}

	g_case_fn = case_fn;
	g_case_passed = false;

	DString host_nt;
	host_nt.tinit();
	host_nt.append(cl.url.host);
	host_nt.append_char(0);
	String host_z = (String)host_nt.str_view();

	if (catch err = tcp::connect(&cl.loop, host_z, cl.url.port, &on_connect, null))
	{
		io::eprintfn("[autobahn] %s: connect failed: %s", name, err);
		host_nt.free();
		check(false, name);
		return;
	}

	// Switch to the loop fiber so uv_run() can process the connect. on_connect
	// (running on the loop fiber) sets cl.conn, creates the case worker and
	// switches to it. The worker runs the case, closes the connection, then
	// switches back to this driver fiber.
	co::co_switch(cl.loop_fiber);
	host_nt.free();

	if (g_case_passed) { g_pass++; io::printfn("  PASS %s", name); }
	else { g_fail++; io::eprintfn("  FAIL %s", name); }
}

// ---------------------------------------------------------------------------
// Driver fiber: runs every case over its own connection, then exits.
// ---------------------------------------------------------------------------

fn void driver_entry(void* data)
{
	(void)data;
	ClientCtx* cl = g_client;

	run_case(cl, "text echo", &case_text_echo);
	run_case(cl, "binary echo", &case_binary_echo);
	run_case(cl, "ping / pong", &case_ping_pong);
	run_case(cl, "fragmented text", &case_fragmented);
	run_case(cl, "invalid UTF-8 -> close 1007", &case_invalid_utf8);

	{
		int[4] codes = { 1000, 1001, 1002, 1008 };
		String[4] names = { "close 1000", "close 1001", "close 1002", "close 1008" };
		for (usz i = 0; i < 4; i++)
		{
			g_case_code = codes[i];
			run_case(cl, names[i], &case_close_dispatch);
		}
	}

	io::printfn("==> results: %d passed, %d failed", g_pass, g_fail);
	libc::exit(g_fail == 0 ? 0 : 1);
}

// ---------------------------------------------------------------------------
// main
// ---------------------------------------------------------------------------

fn int main()
{
	io::printfn("==> cono Autobahn-style WebSocket conformance client");

	ClientCtx cl;
	cl.conn = null;
	cl.loop_fiber = null;
	cl.driver_fiber = null;
	cl.worker_fiber = null;
	cl.url.host = (char[]){};
	cl.url.path = (char[]){};
	cl.read_buffer = (char[]){};
	cl.read_done = false;
	cl.write_done = false;
	cl.done = false;
	g_client = &cl;

	String url = (String)"ws://127.0.0.1:3000/ws";

	ParsedUrl pu;
	if (!parse_ws_url(url, &pu))
	{
		io::eprintfn("[autobahn] failed to parse URL");
		return 1;
	}
	io::printfn("[autobahn] target: %s:%d%s", pu.host, pu.port, pu.path);

	event_loop::EventLoop? loop_opt = event_loop::create();
	if (catch err = loop_opt)
	{
		io::eprintfn("[autobahn] failed to create event loop");
		return 1;
	}
	cl.loop = loop_opt;
	cl.url = pu;
	g_loop_ctx = &cl;

	cl.loop_fiber = co::co_create(1024 * 1024, &loop_entry);
	cl.driver_fiber = co::co_create(1024 * 1024, &driver_entry);

	io::eprintfn("[autobahn] switching to driver fiber");
	co::co_switch(cl.driver_fiber);
	io::eprintfn("[autobahn] driver fiber returned (unreachable)");

	io::printfn("==> results: %d passed, %d failed", g_pass, g_fail);
	cl.loop.free();
	return g_fail == 0 ? 0 : 1;
}
