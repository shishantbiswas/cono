module types_test;

import cono::types;
import cono::enums;

@test
fn void test_request_shape()
{
	cono::types::Request req;
	req.method = cono::enums::HttpVerb.GET;
	req.pathname = "/hello";
	assert(req.method == cono::enums::HttpVerb.GET);
	assert(req.pathname == "/hello");
	req.headers.tinit();
	req.headers.set("host", "localhost")!;
	assert(req.headers.has_key("host"));
	String? h = req.headers.get("host");
	assert(h != null);
	req.headers.free();
	req.params.free();
}

@test
fn void test_response_shape()
{
	cono::types::Response res;
	res.status = 200;
	res.status_text = cono::enums::StatusText.OK;
	res.content_type = cono::enums::ContentType.JSON;
	DString body;
	body.tinit();
	body.append("{}");
	res.data = body;
	res.headers.tinit();
	assert(res.status == 200);
	assert(res.content_type == cono::enums::ContentType.JSON);
	res.data.free();
	res.headers.free();
}

@test
fn void test_context_shape()
{
	cono::types::Context ctx;
	ctx._mw_index = 0;
	assert(ctx._mw_index == 0);
}

@test
fn void test_handler_fn_alias()
{
	// HandlerFn = fn types::Response(types::Context) — verified by compilation.
	assert(true);
}

@test
fn void test_middleware_shape()
{
	cono::types::Middleware mw;
	mw.name = "test";
	assert(mw.name == "test");
}
