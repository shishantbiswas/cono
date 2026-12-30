module cono;

/**
 * cono - Hono-like HTTP server for C3.
 *
 * Clean-room reimplementation. Routing, request/response handling and the
 * Hono-style API are written from scratch. Async I/O is provided by libuv
 * via c3io-style bindings (async::*), and coroutine fibers (libcoro/c3co)
 * turn libuv's callback-hell into synchronous-looking code (see lib/cono-uv).
 *
 * Module dependency graph (acyclic):
 *   enums <- types <- http, router, response, websocket <- cono
 */

import std::collections::list;
import std::core::string;
import std::io;
import std::time;
import libc;

import cono::types;
import cono::router;
import cono::http;
import cono::websocket;
import cono::response;

import async::event_loop;
import async::tcp;

import co;

struct Server
{
	router::Router router;
	list::List{types::Middleware} middleware;
	String host;
	event_loop::EventLoop loop;
	uint port;
	uint backlog;
	co::CoThread* loop_fiber;
}

// Request-local tracking (current connection context while a fiber runs)
void* active_ctx;

// The event loop whose fiber runs libuv's uv_run. co::create doesn't pass a
// user argument to the entry fiber, so we use a module-level global (same
// pattern as active_ctx). Narrower than a whole Server* back-reference.
event_loop::EventLoop g_loop;

// Fiber entry point that runs the libuv event loop.
// Runs on a real co_create'd stack so that connection workers can
// co::co_switch back into it (co_active() yields only a 64-byte dummy
// sentinel on the main thread, which is not a switchable stack).
fn void loop_entry(void* data)
{
	(void)data;
	g_loop.run()!!;
}

// Connection cleanup fiber. A connection worker that is finished switches
// to this fiber; it deletes the worker fiber (from a different context, so
// libco is happy) and frees the ServerConnectionCtx, then returns to the
// loop fiber. This avoids self-deleting a fiber from its own stack, which
// libco rejects.
co::CoThread* cleanup_fiber;
ServerConnectionCtx* g_cleanup_ctx;
co::CoThread* g_loop_fiber;

fn void cleanup_entry(void* data)
{
	(void)data;
	while (true)
	{
		if (g_cleanup_ctx)
		{
			co::co_delete(g_cleanup_ctx.fiber);
			free(g_cleanup_ctx);
			g_cleanup_ctx = null;
		}
		co::co_switch(g_loop_fiber);
	}
}

fn Server* Server.init(&self)
{
	self.middleware.init(mem);
	self.router.init();
	return self;
}

fn void* Server.use(&this, types::Middleware mw)
{
	this.middleware.push(mw);
	return null;
}

fn Server* Server.get(&self, String path, types::HandlerFn handler)
{
	self.router.add_route(path, cono::enums::HttpVerb.GET, handler);
	return self;
}

fn Server* Server.post(&self, String path, types::HandlerFn handler)
{
	self.router.add_route(path, cono::enums::HttpVerb.POST, handler);
	return self;
}

fn Server* Server.put(&self, String path, types::HandlerFn handler)
{
	self.router.add_route(path, cono::enums::HttpVerb.PUT, handler);
	return self;
}

fn Server* Server.patch(&self, String path, types::HandlerFn handler)
{
	self.router.add_route(path, cono::enums::HttpVerb.PATCH, handler);
	return self;
}

fn Server* Server.delete(&self, String path, types::HandlerFn handler)
{
	self.router.add_route(path, cono::enums::HttpVerb.DELETE, handler);
	return self;
}

fn Server* Server.head(&self, String path, types::HandlerFn handler)
{
	self.router.add_route(path, cono::enums::HttpVerb.HEAD, handler);
	return self;
}

fn Server* Server.options(&self, String path, types::HandlerFn handler)
{
	self.router.add_route(path, cono::enums::HttpVerb.OPTIONS, handler);
	return self;
}

fn Server* Server.connect(&self, String path, types::HandlerFn handler)
{
	self.router.add_route(path, cono::enums::HttpVerb.CONNECT, handler);
	return self;
}

fn Server* Server.trace(&self, String path, types::HandlerFn handler)
{
	self.router.add_route(path, cono::enums::HttpVerb.TRACE, handler);
	return self;
}

// ---------------------------------------------------------------------------
// Context.next() - continue the middleware chain, then route
// ---------------------------------------------------------------------------

fn types::Response types::Context.next(&self)
{
	Server* server = (Server*)self._server;
	self._mw_index++;
	if (self._mw_index <= (usz)server.middleware.len())
	{
		types::Context c = *self;
		return server.middleware[(long)(self._mw_index - 1)].procedure(c);
	}
	else
	{
		types::Context c = *self;
		return server.router.handle_request(self.req, c);
	}
}

fn void Server.start(&this, String host = "127.0.0.1", int port = 8080, uint backlog = 10000)
{
	this.host = host;
	this.port = (uint)port;
	this.backlog = backlog;

	libc::signal(libc::SIGINT, &ctrl_c_handler);

	event_loop::EventLoop? loop_opt = event_loop::create();
	if (catch err = loop_opt)
	{
		io::eprintfn("Failed to create event loop");
		return;
	}
	this.loop = loop_opt;

	tcp::TcpConnection*? server_opt = tcp::create(&this.loop);
	if (catch err = server_opt)
	{
		io::eprintfn("Failed to create server socket");
		return;
	}
	tcp::TcpConnection* server = server_opt;
	defer server.close();

	server.bind(this.host, (ushort)this.port)!!;

	if (catch err = server.listen((int)this.backlog, &on_connection, this))
	{
		io::printf("[ERROR] %s\nFailed to start server\n", err);
		return;
	}

	io::printfn("Server listening on http://%s:%d", this.host, this.port);

	g_loop = this.loop;
	this.loop_fiber = co::co_create(128 * 1024, &loop_entry);
	g_loop_fiber = this.loop_fiber;
	cleanup_fiber = co::co_create(64 * 1024, &cleanup_entry);
	co::co_switch(this.loop_fiber);
	defer this.loop.free();
}

fn void ctrl_c_handler(int sig)
{
	io::printfn("\nShutting down server...\nExiting gracefully.");
	libc::exit(libc::EXIT_SUCCESS);
}

// ---------------------------------------------------------------------------
// Connection handling (coroutine fiber over libuv callbacks)
// ---------------------------------------------------------------------------

struct ServerConnectionCtx
{
	Server* server;
	http::Parser parser;
	tcp::TcpConnection* client;
	co::CoThread* fiber;
	bool has_error;
	char[] read_buffer;
	bool write_done;
	bool done;
}

// Async TCP primitives for fibers (libuv callback -> fiber resume)
fn char[] read_async(tcp::TcpConnection* client, ServerConnectionCtx* ctx)
{
	client.start_read(&on_alloc, &on_read_async, ctx)!!;
	co::co_switch(ctx.server.loop_fiber);
	return ctx.read_buffer;
}

fn void write_async(tcp::TcpConnection* client, char[] data, ServerConnectionCtx* ctx)
{
	ctx.write_done = false;
	client.write(data, &on_write_async, ctx)!!;
	co::co_switch(ctx.server.loop_fiber);
}

fn void on_read_async(tcp::TcpConnection* client, char[] data, void* user_data)
{
	ServerConnectionCtx* ctx = (ServerConnectionCtx*)user_data;
	client.stop_read()!!;
	ctx.read_buffer = data;
	co::co_switch(ctx.fiber);
}

fn void on_write_async(tcp::TcpConnection* client, int status, void* user_data)
{
	ServerConnectionCtx* ctx = (ServerConnectionCtx*)user_data;
	ctx.write_done = true;
	co::co_switch(ctx.fiber);
}

fn char[] on_alloc(
	tcp::TcpConnection* conn,
	usz suggested_size,
	void* user_data
)
{
	return (char[])mem::new_array(char, (long)suggested_size);
}

fn void connection_worker(void* data)
{
	(void)data;
	@pool()
	{
		ServerConnectionCtx* conn_ctx = (ServerConnectionCtx*)active_ctx;

		while (true)
		{
			char[] read_data = read_async(conn_ctx.client, conn_ctx);
			if (read_data.len == 0)
			{
				break; // EOF
			}

			http::ParseResult? parse_opt = conn_ctx.parser.feed(read_data);
			if (catch err = parse_opt)
			{
				io::eprintfn("Parse error: %s", err);
				break;
			}

			if (parse_opt == http::ParseResult.COMPLETE)
			{
				types::Context ctx = {
					.req = &conn_ctx.parser.request,
					._server = conn_ctx.server,
					._mw_index = 0
				};

				types::Response res = ctx.next();
				// WebSocket upgrade handling
				if (websocket::is_upgrade_request(&conn_ctx.parser.request))
				{
					websocket::ws_do_handshake(conn_ctx.client, &conn_ctx.parser.request);
					ws_run(conn_ctx.client, conn_ctx);
					break; // shared cleanup below closes the fiber
				}

				send_response(res, conn_ctx);
				break; // one request per connection for simplicity (keep-alive TBD)
			}
		}

		conn_ctx.parser.free();
		if (catch err = conn_ctx.client.stop_read()) {} // ignore if already closing
		conn_ctx.client.close();
		conn_ctx.done = true;
		g_cleanup_ctx = conn_ctx; // cleanup fiber deletes this fiber + ctx
		co::co_switch(cleanup_fiber);
		// never returns
	};
}

fn void send_response(types::Response response, ServerConnectionCtx* conn_ctx)
{
	char[] raw = response::build_response(response);
	write_async(conn_ctx.client, raw, conn_ctx);
	response.data.free();
}

// ---------------------------------------------------------------------------
// WebSocket message loop (RFC 6455)
// Runs on the connection worker fiber after the 101 upgrade handshake.
// ---------------------------------------------------------------------------

// Validate UTF-8 payload of a text frame. RFC 6455 requires the server to
// close with code 1007 if a text frame contains invalid UTF-8.
fn bool ws_is_valid_utf8(char[] data)
{
	usz i = 0;
	while (i < data.len)
	{
		char c = data[i];
		usz len;
		if ((c & 0x80) == 0x00) { len = 1; }
		else if ((c & 0xE0) == 0xC0) { len = 2; }
		else if ((c & 0xF0) == 0xE0) { len = 3; }
		else if ((c & 0xF8) == 0xF0) { len = 4; }
		else { return false; }
		if (i + len > data.len) { return false; }
		for (usz j = 1; j < len; j++)
		{
			if ((data[i + j] & 0xC0) != 0x80) { return false; }
		}
		i += len;
	}
	return true;
}

fn void ws_run(tcp::TcpConnection* client, ServerConnectionCtx* ctx)
{
	DString buf;
	buf.tinit();
	DString msg;
	msg.tinit();
	int msg_opcode = 0;
	bool in_message = false;

	while (true)
	{
		char[] chunk = read_async(client, ctx);
		if (chunk.len == 0)
		{
			break; // EOF - client disconnected
		}
		buf.append(chunk);

		usz processed = 0;
		while (processed < (usz)buf.len())
		{
			char[] view = buf.str_view();
			view = view[processed ..];
			usz consumed = 0;
			int ok = 0;
			websocket::WsFrame f = websocket::ws_decode_frame(view, &consumed, &ok);
			if (!ok) { break; } // need more data
			processed += consumed;

			if (f.opcode == 8) // close
			{
				char[] close_echo = websocket::ws_encode_frame(8, f.payload, true);
				write_async(client, close_echo, ctx);
				free(f.payload);
				buf.delete(0, (sz)processed);
				buf.free();
				msg.free();
				return; // close the TCP connection after echoing the close frame
			}
			else if (f.opcode == 9) // ping -> pong with same payload
			{
				char[] pong = websocket::ws_encode_frame(10, f.payload, true);
				write_async(client, pong, ctx);
				free(f.payload);
			}
			else if (f.opcode == 10) // pong - ignore
			{
				free(f.payload);
			}
			else if (f.opcode == 1 || f.opcode == 2) // text or binary - start message
			{
				msg_opcode = f.opcode;
				msg.free();
				msg.tinit();
				msg.append(f.payload);
				in_message = true;
				free(f.payload);
				if (f.fin)
				{
					if (msg_opcode == 1 && !ws_is_valid_utf8((char[])msg.str_view()))
					{
						write_async(client, websocket::ws_close_frame(1007, (char[]){}), ctx);
						buf.delete(0, (sz)processed);
						buf.free();
						msg.free();
						return;
					}
					char[] echo = websocket::ws_encode_frame(msg_opcode, (char[])msg.str_view(), true);
					write_async(client, echo, ctx);
					in_message = false;
				}
			}
			else if (f.opcode == 0) // continuation
			{
				if (in_message)
				{
					msg.append(f.payload);
					free(f.payload);
					if (f.fin)
					{
						if (msg_opcode == 1 && !ws_is_valid_utf8((char[])msg.str_view()))
						{
							write_async(client, websocket::ws_close_frame(1007, (char[]){}), ctx);
							buf.delete(0, (sz)processed);
							buf.free();
							msg.free();
							return;
						}
						char[] echo = websocket::ws_encode_frame(msg_opcode, (char[])msg.str_view(), true);
						write_async(client, echo, ctx);
						in_message = false;
					}
				}
				else
				{
					free(f.payload); // continuation without a message - protocol violation
				}
			}
			else // unknown opcode - ignore
			{
				free(f.payload);
			}
		}
		if (processed > 0) { buf.delete(0, (sz)processed); }
	}

	buf.free();
	msg.free();
}

// ---------------------------------------------------------------------------
// Built-in middleware
// ---------------------------------------------------------------------------

fn types::Response logger_procedure(types::Context ctx)
{
	TzDateTime ldt = datetime::now().to_local();
	String date = datetime::tformat(DateTimeFormat.RFC3339, ldt);
	io::printfn("[LOGGER %s]: %s %s at path '%s'",
		date, "<--", ctx.req.method.str_val, ctx.req.pathname);

	types::Response res = ctx.next();

	io::printfn("[LOGGER %s]: %s %s at path '%s' %d",
		date, "-->", ctx.req.method.str_val, ctx.req.pathname, res.status);
	return res;
}

fn types::Middleware logger() => (types::Middleware){ .name = "LOGGER", .procedure = &logger_procedure };

fn void on_connection(tcp::TcpConnection* server, tcp::TcpConnection* client, void* user_data)
{
	ServerConnectionCtx* ctx = mem::new(ServerConnectionCtx);
	ctx.server = (Server*)user_data;
	ctx.parser.init();
	ctx.client = client;
	ctx.done = false;

	ctx.fiber = co::co_create(128 * 1024, &connection_worker);
	active_ctx = ctx;
	co::co_switch(ctx.fiber);
	if (ctx.done)
	{
		co::co_delete(ctx.fiber);
		free(ctx);
	}
}
