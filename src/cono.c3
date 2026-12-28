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
	if (self._mw_index <= server.middleware.len())
	{
		types::Context c = *self;
		return server.middleware[self._mw_index - 1].procedure(c);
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
	this.port = port;
	this.backlog = backlog;
	this.loop_fiber = co::co_active();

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

	if (catch err = server.listen(this.backlog, &on_connection, this))
	{
		io::printf("[ERROR] %s\nFailed to start server\n", err);
		return;
	}

	io::printfn("Server listening on http://%s:%d", this.host, this.port);
	defer this.loop.free();
	this.loop.run()!!;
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
	if (ctx.done)
	{
		co::co_delete(ctx.fiber);
		free(ctx);
	}
}

fn void on_write_async(tcp::TcpConnection* client, int status, void* user_data)
{
	ServerConnectionCtx* ctx = (ServerConnectionCtx*)user_data;
	ctx.write_done = true;
	co::co_switch(ctx.fiber);
	if (ctx.done)
	{
		co::co_delete(ctx.fiber);
		free(ctx);
	}
}

fn char[] on_alloc(
	tcp::TcpConnection* conn,
	usz suggested_size,
	void* user_data
) => mem::new_array(char, suggested_size);

fn void connection_worker(void* data)
{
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
					String? accepted = websocket::ws_do_handshake(conn_ctx.client, &conn_ctx.parser.request);
					if (catch err = accepted)
					{
						// handshake failed; close connection
					}
					conn_ctx.done = true;
					co::co_switch(conn_ctx.server.loop_fiber);
					break;
				}

				send_response(res, conn_ctx);
				break; // one request per connection for simplicity (keep-alive TBD)
			}
		}

		conn_ctx.parser.free();
		conn_ctx.client.close();
		conn_ctx.done = true;
		co::co_switch(conn_ctx.server.loop_fiber);
	};
}

fn void send_response(types::Response response, ServerConnectionCtx* conn_ctx)
{
	char[] raw = response::build_response(response);
	write_async(conn_ctx.client, raw, conn_ctx);
	response.data.free();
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
