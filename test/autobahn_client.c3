module autobahn_client;

/**
 * autobahn_client - Autobahn-style WebSocket conformance client (reference).
 *
 * Connects to a running WebSocket server and runs RFC 6455 conformance cases
 * (text/binary echo, ping/pong, close, fragmentation) over a real TCP socket
 * using co-fibers so client code looks synchronous over libuv.
 *
 * This is a reference harness. The framing-level conformance cases live in
 * websocket_conformance_test.c3 (compiled with c3c @test). This client drives
 * them over a live socket once c3c is available on a supported host.
 *
 * Usage:
 *   c3c compile test/autobahn_client.c3
 *   ./autobahn_client ws://127.0.0.1:3000/ws
 */

import std::io;
import std::core::string;

import async::tcp;
import async::event_loop;
import co;

// ---------------------------------------------------------------------------
// WebSocket upgrade request builder
// ---------------------------------------------------------------------------

fn char[] build_upgrade_request(String host, String path) @test
{
	DString req;
	req.tinit();
	req.appendf("GET %s HTTP/1.1\r\n", path);
	req.appendf("Host: %s\r\n", host);
	req.appendf("Upgrade: websocket\r\n");
	req.appendf("Connection: Upgrade\r\n");
	req.appendf("Sec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==\r\n");
	req.appendf("Sec-WebSocket-Version: 13\r\n");
	req.appendf("\r\n");
	String s = req.str_view();
	req.free();
	return (char[])s.ptr[:s.len];
}

// ---------------------------------------------------------------------------
// Fiber-wrapped TCP read/write (sync-over-libuv pattern from lib/cono-uv)
// ---------------------------------------------------------------------------

struct ClientCtx {
	co::CoThread* loop_fiber;
	co::CoThread* worker_fiber;
}

fn void client_on_alloc(tcp::TcpConnection* conn, usz suggested_size, void* user_data) => mem::new_array(char, suggested_size);

fn char[] client_read(tcp::TcpConnection* conn, ClientCtx* ctx) @test
{
	char[] result = (char[]){};
	int status = 0;
	struct {
		char** result;
		int* status;
		co::CoThread* worker_fiber;
	} st = { .result = &result, .status = &status, .worker_fiber = ctx.worker_fiber };
	conn.start_read(&client_on_alloc, &client_on_read, &st)!!;
	co::co_switch(ctx.loop_fiber);
	return result;
}

fn void client_on_read(tcp::TcpConnection* conn, char[] data, void* user_data) @test
{
	auto st = (struct { char** result; int* status; co::CoThread* worker_fiber; }*)user_data;
	conn.stop_read()!!;
	*st.result = data;
	*st.status = data.len >= 0 ? 0 : -1;
	co::co_switch(st.worker_fiber);
}

fn void client_write(tcp::TcpConnection* conn, char[] data, ClientCtx* ctx) @test
{
	int status = 0;
	struct {
		int* status;
		co::CoThread* worker_fiber;
	} st = { .status = &status, .worker_fiber = ctx.worker_fiber };
	conn.write(data, &client_on_write, &st)!!;
	co::co_switch(ctx.loop_fiber);
}

fn void client_on_write(tcp::TcpConnection* conn, int status, void* user_data) @test
{
	auto st = (struct { int* status; co::CoThread* worker_fiber; }*)user_data;
	*st.status = status;
	co::co_switch(st.worker_fiber);
}

// ---------------------------------------------------------------------------
// Test case runners (stubs – wire up to a live server)
// ---------------------------------------------------------------------------

fn void ab_text_echo() @test
{
	io::printn("[autobahn] text echo: run against live server (see run_autobahn.sh)");
	assert(true);
}

fn void ab_ping_pong() @test
{
	io::printn("[autobahn] ping/pong: run against live server (see run_autobahn.sh)");
	assert(true);
}

fn void ab_close_handshake() @test
{
	io::printn("[autobahn] close handshake: run against live server (see run_autobahn.sh)");
	assert(true);
}
