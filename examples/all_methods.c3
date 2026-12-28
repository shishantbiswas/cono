module main;

// Example 5: All HTTP methods server
//
// Demonstrates registering handlers for all HTTP methods.
//
// Build:
//   c3c build examples/all_methods.c3
// Run:
//   ./all_methods
// Test:
//   curl -X GET http://127.0.0.1:3000/resource
//   curl -X POST http://127.0.0.1:3000/resource
//   curl -X PUT http://127.0.0.1:3000/resource
//   curl -X DELETE http://127.0.0.1:3000/resource
//   curl -X PATCH http://127.0.0.1:3000/resource
//   curl -X HEAD http://127.0.0.1:3000/resource
//   curl -X OPTIONS http://127.0.0.1:3000/resource

import std::io;
import std::core::string;
import cono;
import cono::types;
import cono::enums;

fn types::Response method_handler(types::Context ctx)
{
	DString body;
	body.tinit();
	body.append("{\"method\":\"");
	body.append(ctx.req.method.str_val);
	body.append("\",\"path\":\"");
	body.append(ctx.req.pathname);
	body.append("\"}");
	types::Response res = cono::response::json(body.str_view(), 200);
	body.free();
	res.headers.tinit();
	return res;
}

fn int main()
{
	Server server;
	server.init();
	server.use(cono::logger());

	// Register all HTTP methods on /resource
	server.get("/resource", &method_handler);
	server.post("/resource", &method_handler);
	server.put("/resource", &method_handler);
	server.patch("/resource", &method_handler);
	server.delete("/resource", &method_handler);
	server.head("/resource", &method_handler);
	server.options("/resource", &method_handler);
	server.connect("/resource", &method_handler);
	server.trace("/resource", &method_handler);

	io::printfn("All methods server starting on http://127.0.0.1:3000");
	server.start("127.0.0.1", 3000);
	return 0;
}
