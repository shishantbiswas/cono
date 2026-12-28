module http_parser_test;

import cono::http;
import cono::enums;

@test
fn void test_parse_simple_get()
{
	Parser parser;
	parser.init();

	char[] req = "GET /hello?name=world HTTP/1.1\r\nHost: localhost\r\n\r\n";
	ParseResult? r = parser.feed(req);
	assert(r == ParseResult.COMPLETE);

	cono::Request rq = parser.request();
	assert(rq.method == enums::HttpVerb.GET);
	assert(rq.pathname == "/hello");
	assert(rq.version.major == 1);
	assert(rq.version.minor == 1);
}

@test
fn void test_parse_needs_more_data()
{
	Parser parser;
	parser.init();

	char[] part1 = "GET /hello HTTP/1.1\r\n";
	ParseResult? r1 = parser.feed(part1);
	assert(r1 == ParseResult.MORE);

	char[] part2 = "Host: x\r\n\r\n";
	ParseResult? r2 = parser.feed(part2);
	assert(r2 == ParseResult.COMPLETE);
}

@test
fn void test_bare_lf_is_error()
{
	Parser parser;
	parser.init();

	char[] bad = "GET /hello HTTP/1.1\nHost: x\n\n";
	ParseResult? r = parser.feed(bad);
	assert(r == ParseResult.ERROR);
}

@test
fn void test_is_upgrade_websocket()
{
	cono::Request req;
	req.headers.tinit();
	req.headers.set("upgrade", "websocket")!;
	req.headers.set("connection", "Upgrade")!;
	assert(http::is_upgrade(&req));
	req.headers.free();
}

@test
fn void test_is_upgrade_not_websocket()
{
	cono::Request req;
	req.headers.tinit();
	req.headers.set("upgrade", "http")!;
	assert(!http::is_upgrade(&req));
	req.headers.free();
}

@test
fn void test_parse_post_with_body()
{
	Parser parser;
	parser.init();

	char[] req = "POST /submit HTTP/1.1\r\nHost: localhost\r\nContent-Length: 5\r\n\r\nhello";
	ParseResult? r = parser.feed(req);
	assert(r == ParseResult.COMPLETE);

	cono::Request rq = parser.request();
	assert(rq.method == enums::HttpVerb.POST);
	assert(rq.pathname == "/submit");
}

@test
fn void test_parse_put_delete_head_options()
{
	Parser parser;
	parser.init();

	char[] req = "PUT /resource HTTP/1.1\r\nHost: localhost\r\n\r\n";
	ParseResult? r = parser.feed(req);
	assert(r == ParseResult.COMPLETE);
	assert(parser.request().method == enums::HttpVerb.PUT);

	parser.init();
	char[] req2 = "DELETE /item/1 HTTP/1.1\r\nHost: localhost\r\n\r\n";
	r = parser.feed(req2);
	assert(r == ParseResult.COMPLETE);
	assert(parser.request().method == enums::HttpVerb.DELETE);

	parser.init();
	char[] req3 = "HEAD / HTTP/1.1\r\nHost: localhost\r\n\r\n";
	r = parser.feed(req3);
	assert(r == ParseResult.COMPLETE);
	assert(parser.request().method == enums::HttpVerb.HEAD);

	parser.init();
	char[] req4 = "OPTIONS / HTTP/1.1\r\nHost: localhost\r\n\r\n";
	r = parser.feed(req4);
	assert(r == ParseResult.COMPLETE);
	assert(parser.request().method == enums::HttpVerb.OPTIONS);
}

@test
fn void test_invalid_method_is_error()
{
	Parser parser;
	parser.init();

	char[] bad = "INVALID / HTTP/1.1\r\nHost: x\r\n\r\n";
	ParseResult? r = parser.feed(bad);
	assert(r == ParseResult.ERROR);
}
