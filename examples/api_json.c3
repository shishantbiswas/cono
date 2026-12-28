module main;

// Example 2: JSON API server
//
// Demonstrates JSON responses, multiple routes, and route parameters.
//
// Build:
//   c3c build examples/api_json.c3
// Run:
//   ./api_json
// Test:
//   curl http://127.0.0.1:3000/api/hello
//   curl http://127.0.0.1:3000/api/user/42

import std::io;
import std::core::string;
import cono;
import cono::types;
import cono::enums;

fn types::Response api_hello(types::Context ctx)
{
	types::Response res = cono::response::json("{\"message\":\"Hello from API\"}", 200);
	res.headers.tinit();
	return res;
}

fn types::Response api_user(types::Context ctx)
{
	DString body;
	body.tinit();
	body.append("{\"user_id\":\"");
	if (ctx.req.params.has_key("id"))
	{
		body.append(ctx.req.params["id"]!!);
	}
	else
	{
		body.append("unknown");
	}
	body.append("\",\"status\":\"ok\"}");
	types::Response res = cono::response::json(body.str_view(), 200);
	body.free();
	res.headers.tinit();
	return res;
}

fn types::Response api_status(types::Context ctx)
{
	types::Response res = cono::response::json("{\"status\":\"running\",\"version\":\"0.1.0\"}", 200);
	res.headers.tinit();
	return res;
}

fn int main()
{
	Server server;
	server.init();
	server.use(cono::logger());

	server.get("/api/hello", &api_hello);
	server.get("/api/user/:id", &api_user);
	server.get("/api/status", &api_status);

	io::printfn("JSON API server starting on http://127.0.0.1:3000");
	server.start("127.0.0.1", 3000);
	return 0;
}
