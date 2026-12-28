module main;

// Hono-like HTTP server using cono (clean-room, Hono-inspired API).
//
// Build:
//   c3c compile examples/hono-like.c3
// Run:
//   ./hono-like   # then curl http://127.0.0.1:3000/hello/cone

import std::io;
import std::core::string;

import cono;
import cono::types;
import cono::enums;

fn types::Response hello(types::Context ctx)
{
	DString body;
	body.tinit();
	body.append("Hello, ");
	if (ctx.req.params.has_key("name"))
	{
		body.append(ctx.req.params["name"]!!);
	}
	else
	{
		body.append("World");
	}
	types::Response res = {
		.status = 200,
		.status_text = enums::StatusText.OK,
		.data = body,
		.content_type = enums::ContentType.TXT
	};
	res.headers.tinit();
	return res;
}

fn types::Response json_handler(types::Context ctx)
{
	DString body;
	body.tinit();
	body.append("{\"message\": \"Hello from cono\", \"ok\": true}");
	types::Response res = {
		.status = 200,
		.status_text = enums::StatusText.OK,
		.data = body,
		.content_type = enums::ContentType.JSON
	};
	res.headers.tinit();
	return res;
}

fn types::Response echo(types::Context ctx)
{
	DString body;
	body.tinit();
	body.append("Echo: ");
	body.append(ctx.req.pathname);
	types::Response res = {
		.status = 200,
		.status_text = enums::StatusText.OK,
		.data = body,
		.content_type = enums::ContentType.TXT
	};
	res.headers.tinit();
	return res;
}

fn int main()
{
	Server server;
	server.init();

	server.use(cono::logger());

	server.get("/hello/:name", &hello);
	server.get("/json", &json_handler);
	server.get("/echo/*", &echo);
	server.post("/submit", fn (types::Context ctx) {
		DString body;
		body.tinit();
		body.append("{\"received\": true, \"path\": \"");
		body.append(ctx.req.pathname);
		body.append("\"}");
		types::Response res = {
			.status = 200,
			.status_text = enums::StatusText.OK,
			.data = body,
			.content_type = enums::ContentType.JSON
		};
		res.headers.tinit();
		return res;
	});

	io::printfn("Server starting on http://127.0.0.1:3000");
	server.start("127.0.0.1", 3000);
	return 0;
}
