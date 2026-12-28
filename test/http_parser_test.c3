module http_parser_test;

import cono::http;
import cono::enums;
import cono::types;

fn void test_parse_simple_get() @test
{
	Parser parser;
	parser.init();

	char[] req = "GET /hello?name=world HTTP/1.1\r\nHost: localhost\r\n\r\n";
	ParseResult? r = parser.feed(req);
	assert(@ok(r));
	assert(r!! == ParseResult.COMPLETE);

	types::Request rq = parser.get_request();
	assert(rq.method == enums::HttpVerb.GET);
	assert(rq.pathname == "/hello");
	assert(rq.version.major == 1);
	assert(rq.version.minor == 1);
}

fn void test_parse_needs_more_data() @test
{
	Parser parser;
	parser.init();

	char[] part1 = "GET /hello HTTP/1.1\r\n";
	ParseResult? r1 = parser.feed(part1);
	assert(@ok(r1));
	assert(r1!! == ParseResult.MORE);

	char[] part2 = "Host: x\r\n\r\n";
	ParseResult? r2 = parser.feed(part2);
	assert(@ok(r2));
	assert(r2!! == ParseResult.COMPLETE);
}

fn void test_bare_lf_is_error() @test
{
	Parser parser;
	parser.init();

	char[] bad = "GET /hello HTTP/1.1\nHost: x\n\n";
	ParseResult? r = parser.feed(bad);
	assert(!@ok(r));
}

fn void test_is_upgrade_websocket() @test
{
	types::Request req;
	req.headers.tinit();
	req.headers.set("upgrade", "websocket");
	req.headers.set("connection", "Upgrade");
	assert(http::is_upgrade(&req.headers));
	req.headers.free();
}

fn void test_is_upgrade_not_websocket() @test
{
	types::Request req;
	req.headers.tinit();
	req.headers.set("upgrade", "http");
	assert(!http::is_upgrade(&req.headers));
	req.headers.free();
}

fn void test_parse_post_with_body() @test
{
	Parser parser;
	parser.init();

	char[] req = "POST /submit HTTP/1.1\r\nHost: localhost\r\nContent-Length: 5\r\n\r\nhello";
	ParseResult? r = parser.feed(req);
	assert(@ok(r));
	assert(r!! == ParseResult.COMPLETE);

	types::Request rq = parser.get_request();
	assert(rq.method == enums::HttpVerb.POST);
	assert(rq.pathname == "/submit");
}

fn void test_parse_put_delete_head_options() @test
{
	Parser parser;
	parser.init();

	char[] req = "PUT /resource HTTP/1.1\r\nHost: localhost\r\n\r\n";
	ParseResult? r = parser.feed(req);
	assert(@ok(r));
	assert(r!! == ParseResult.COMPLETE);
	assert(parser.get_request().method == enums::HttpVerb.PUT);

	parser.init();
	char[] req2 = "DELETE /item/1 HTTP/1.1\r\nHost: localhost\r\n\r\n";
	r = parser.feed(req2);
	assert(@ok(r));
	assert(r!! == ParseResult.COMPLETE);
	assert(parser.get_request().method == enums::HttpVerb.DELETE);

	parser.init();
	char[] req3 = "HEAD / HTTP/1.1\r\nHost: localhost\r\n\r\n";
	r = parser.feed(req3);
	assert(@ok(r));
	assert(r!! == ParseResult.COMPLETE);
	assert(parser.get_request().method == enums::HttpVerb.HEAD);

	parser.init();
	char[] req4 = "OPTIONS / HTTP/1.1\r\nHost: localhost\r\n\r\n";
	r = parser.feed(req4);
	assert(@ok(r));
	assert(r!! == ParseResult.COMPLETE);
	assert(parser.get_request().method == enums::HttpVerb.OPTIONS);
}

fn void test_invalid_method_is_error() @test
{
	Parser parser;
	parser.init();

	char[] bad = "INVALID / HTTP/1.1\r\nHost: x\r\n\r\n";
	ParseResult? r = parser.feed(bad);
	assert(!@ok(r));
}
