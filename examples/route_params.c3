module main;

// Example 4: Route parameters server
//
// Demonstrates dynamic route parameters (:param) and wildcard routes (*).
//
// Build:
//   c3c build examples/route_params.c3
// Run:
//   ./route_params
// Test:
//   curl http://127.0.0.1:3000/user/cone
//   curl http://127.0.0.1:3000/user/cone/post/42
//   curl http://127.0.0.1:3000/assets/css/style.css

import std::io;
import std::core::string;
import cono;
import cono::types;
import cono::enums;

fn types::Response user_handler(types::Context ctx)
{
	DString body;
	body.tinit();
	body.append("{\"user\":\"");
	if (ctx.req.params.has_key("id"))
	{
		body.append(ctx.req.params["id"]!!);
	}
	else
	{
		body.append("unknown");
	}
	body.append("\"}");
	types::Response res = cono::response::json(body.str_view(), 200);
	body.free();
	res.headers.tinit();
	return res;
}

fn types::Response post_handler(types::Context ctx)
{
	DString body;
	body.tinit();
	body.append("{\"user\":\"");
	if (ctx.req.params.has_key("id"))
	{
		body.append(ctx.req.params["id"]!!);
	}
	body.append("\",\"post\":\"");
	if (ctx.req.params.has_key("pid"))
	{
		body.append(ctx.req.params["pid"]!!);
	}
	else
	{
		body.append("unknown");
	}
	body.append("\"}");
	types::Response res = cono::response::json(body.str_view(), 200);
	body.free();
	res.headers.tinit();
	return res;
}

fn types::Response static_handler(types::Context ctx)
{
	DString body;
	body.tinit();
	body.append("Static file: ");
	body.append(ctx.req.pathname);
	types::Response res = cono::response::text(body.str_view(), 200);
	res.headers.tinit();
	body.free();
	return res;
}

fn int main()
{
	Server server;
	server.init();
	server.use(cono::logger());

	// Single parameter
	server.get("/user/:id", &user_handler);

	// Multiple parameters
	server.get("/user/:id/post/:pid", &post_handler);

	// Wildcard for static assets
	server.get("/assets/*", &static_handler);

	io::printfn("Route params server starting on http://127.0.0.1:3000");
	server.start("127.0.0.1", 3000);
	return 0;
}
