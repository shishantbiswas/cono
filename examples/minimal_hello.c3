module main;

// Example 1: Minimal Hello World server
//
// The simplest possible cono server. Responds with "Hello, World!" on every route.
//
// Build:
//   c3c build examples/minimal_hello.c3
// Run:
//   ./minimal_hello
// Test:
//   curl http://127.0.0.1:3000/

import std::io;
import cono;
import cono::types;
import cono::enums;

fn types::Response hello(types::Context ctx)
{
	types::Response res = cono::response::text("Hello, World!", 200);
	res.headers.tinit();
	return res;
}

fn int main()
{
	Server server;
	server.init();

	server.get("/", &hello);

	io::printfn("Minimal server starting on http://127.0.0.1:3000");
	server.start("127.0.0.1", 3000);
	return 0;
}
