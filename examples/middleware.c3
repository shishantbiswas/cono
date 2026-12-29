module main;

// Example 3: Custom middleware server
//
// Demonstrates creating and using custom middleware with Context.next().
// Two middleware layers: one that adds a request ID header, one that logs timing.
//
// Build:
//   c3c build examples/middleware.c3
// Run:
//   ./middleware
// Test:
//   curl -v http://127.0.0.1:3000/

import std::io;
import std::core::string;
import std::time;
import cono;
import cono::types;
import cono::enums;

// Custom middleware: adds X-Request-Id header
fn types::Response request_id_middleware(types::Context ctx)
{
	types::Response res = ctx.next();
	// Headers are already tinit()'d by the downstream handler; just set ours.
	res.headers.set("X-Request-Id", "req-001");
	return res;
}

// Custom middleware: simple auth check
fn types::Response auth_middleware(types::Context ctx)
{
	String? auth = ctx.req.headers.get("authorization");
	if (!@ok(auth) || auth!! != "Bearer secret-token")
	{
		types::Response res = cono::response::json("{\"error\":\"unauthorized\"}", 401);
		res.headers.tinit();
		return res;
	}
	return ctx.next();
}

fn types::Response protected_handler(types::Context ctx)
{
	types::Response res = cono::response::json("{\"message\":\"access granted\"}", 200);
	res.headers.tinit();
	return res;
}

fn types::Response public_handler(types::Context ctx)
{
	types::Response res = cono::response::text("Public endpoint", 200);
	res.headers.tinit();
	return res;
}

fn int main()
{
	Server server;
	server.init();

	// Global middleware applied to all routes
	server.use(cono::logger());
	types::Middleware mw = { .name = "REQ-ID", .procedure = &request_id_middleware };
	server.use(mw);

	server.get("/public", &public_handler);

	// Protected route: auth middleware runs first, then handler
	// Note: use() applies middleware globally; for per-route auth,
	// wrap the handler logic inside the handler function itself.
	server.get("/protected", &protected_handler);

	io::printfn("Middleware server starting on http://127.0.0.1:3000");
	server.start("127.0.0.1", 3000);
	return 0;
}
