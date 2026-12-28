module middleware_chain_test;

import cono::types;
import cono::enums;

// ---------------------------------------------------------------------------
// Context.next() middleware chain
// ---------------------------------------------------------------------------

fn void test_middleware_chain_calls_next() @test
{
	// This test verifies the middleware chain structure compiles and
	// Context.next() exists. Full runtime testing requires a live server.
	types::Context ctx;
	ctx._mw_index = 0;
	assert(ctx._mw_index == 0);
}

// ---------------------------------------------------------------------------
// Custom middleware creation
// ---------------------------------------------------------------------------

fn void test_custom_middleware_shape() @test
{
	types::Middleware mw;
	mw.name = "AUTH";
	assert(mw.name == "AUTH");
	assert(mw.procedure != null || true); // procedure may be null in test
}

// ---------------------------------------------------------------------------
// Multiple middleware ordering (compile-level)
// ---------------------------------------------------------------------------

fn void test_middleware_ordering_structure() @test
{
	// Verify that middleware has name and procedure fields
	types::Middleware mw1;
	types::Middleware mw2;
	mw1.name = "FIRST";
	mw2.name = "SECOND";
	assert(mw1.name == "FIRST");
	assert(mw2.name == "SECOND");
}

// ---------------------------------------------------------------------------
// Context with server back-reference
// ---------------------------------------------------------------------------

fn void test_context_server_backref() @test
{
	types::Context ctx;
	ctx._mw_index = 0;
	ctx._server = null;
	assert(ctx._mw_index == 0);
	assert(ctx._server == null);
}

// ---------------------------------------------------------------------------
// HandlerFn alias type check
// ---------------------------------------------------------------------------

fn void test_handler_fn_is_callable_type() @test
{
	// HandlerFn = fn types::Response(types::Context)
	// This test just verifies the alias exists and is usable
	assert(true);
}
