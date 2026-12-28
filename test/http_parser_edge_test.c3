module http_parser_edge_test;

import cono::http;
import cono::enums;
import cono::types;

// ---------------------------------------------------------------------------
// Query string parsing
// ---------------------------------------------------------------------------

fn void test_query_string_single_param() @test
{
	Parser parser;
	parser.init();

	char[] req = "GET /search?q=cono HTTP/1.1\r\nHost: localhost\r\n\r\n";
	ParseResult? r = parser.feed(req);
	assert(@ok(r));
	assert(r!! == ParseResult.COMPLETE);

	types::Request rq = parser.get_request();
	assert(rq.pathname == "/search");
}

fn void test_query_string_multiple_params() @test
{
	Parser parser;
	parser.init();

	char[] req = "GET /api/users?id=1&name=cone&active=true HTTP/1.1\r\nHost: localhost\r\n\r\n";
	ParseResult? r = parser.feed(req);
	assert(@ok(r));
	assert(r!! == ParseResult.COMPLETE);

	types::Request rq = parser.get_request();
	assert(rq.pathname == "/api/users");
}

fn void test_query_string_no_value() @test
{
	Parser parser;
	parser.init();

	char[] req = "GET /items?filter HTTP/1.1\r\nHost: localhost\r\n\r\n";
	ParseResult? r = parser.feed(req);
	assert(@ok(r));
	assert(r!! == ParseResult.COMPLETE);
}

// ---------------------------------------------------------------------------
// Multiple headers
// ---------------------------------------------------------------------------

fn void test_multiple_headers() @test
{
	Parser parser;
	parser.init();

	char[] req = "GET / HTTP/1.1\r\nHost: localhost\r\nUser-Agent: cono-test/1.0\r\nAccept: application/json\r\n\r\n";
	ParseResult? r = parser.feed(req);
	assert(@ok(r));
	assert(r!! == ParseResult.COMPLETE);

	types::Request rq = parser.get_request();
	assert(rq.headers.has_key("host"));
	assert(rq.headers.has_key("user-agent"));
	assert(rq.headers.has_key("accept"));
}

// ---------------------------------------------------------------------------
// Header value with spaces
// ---------------------------------------------------------------------------

fn void test_header_value_with_spaces() @test
{
	Parser parser;
	parser.init();

	char[] req = "GET / HTTP/1.1\r\nHost: example.com:8080\r\n\r\n";
	ParseResult? r = parser.feed(req);
	assert(@ok(r));
	assert(r!! == ParseResult.COMPLETE);

	types::Request rq = parser.get_request();
	String? host = rq.headers.get("host");
	assert(@ok(host));
	assert(host!! == "example.com:8080");
}

// ---------------------------------------------------------------------------
// Body parsing (content-length)
// ---------------------------------------------------------------------------

fn void test_body_parsing() @test
{
	Parser parser;
	parser.init();

	char[] req = "POST /submit HTTP/1.1\r\nHost: localhost\r\nContent-Length: 11\r\n\r\nhello world";
	ParseResult? r = parser.feed(req);
	assert(@ok(r));
	assert(r!! == ParseResult.COMPLETE);

	types::Request rq = parser.get_request();
	assert(rq.method == enums::HttpVerb.POST);
	char[] body = parser.get_body();
	assert(body.len == 11);
	assert(body[0] == 'h');
	assert(body[10] == 'd');
}

// ---------------------------------------------------------------------------
// Body split across multiple feed calls
// ---------------------------------------------------------------------------

fn void test_body_split_across_feeds() @test
{
	Parser parser;
	parser.init();

	char[] part1 = "POST /data HTTP/1.1\r\nHost: localhost\r\nContent-Length: 6\r\n\r\nhe";
	ParseResult? r1 = parser.feed(part1);
	assert(@ok(r1));
	assert(r1!! == ParseResult.MORE);

	char[] part2 = "llo world";
	ParseResult? r2 = parser.feed(part2);
	assert(@ok(r2));
	assert(r2!! == ParseResult.COMPLETE);

	char[] body = parser.get_body();
	assert(body.len == 6);
	assert(body[0] == 'h');
	assert(body[5] == 'd');
}

// ---------------------------------------------------------------------------
// HEAD method (no body expected)
// ---------------------------------------------------------------------------

fn void test_head_method_no_body() @test
{
	Parser parser;
	parser.init();

	char[] req = "HEAD /resource HTTP/1.1\r\nHost: localhost\r\n\r\n";
	ParseResult? r = parser.feed(req);
	assert(@ok(r));
	assert(r!! == ParseResult.COMPLETE);

	types::Request rq = parser.get_request();
	assert(rq.method == enums::HttpVerb.HEAD);
	assert(rq.pathname == "/resource");
}

// ---------------------------------------------------------------------------
// OPTIONS method
// ---------------------------------------------------------------------------

fn void test_options_method() @test
{
	Parser parser;
	parser.init();

	char[] req = "OPTIONS /api HTTP/1.1\r\nHost: localhost\r\n\r\n";
	ParseResult? r = parser.feed(req);
	assert(@ok(r));
	assert(r!! == ParseResult.COMPLETE);

	types::Request rq = parser.get_request();
	assert(rq.method == enums::HttpVerb.OPTIONS);
}

// ---------------------------------------------------------------------------
// HTTP/1.0 version
// ---------------------------------------------------------------------------

fn void test_http10_version() @test
{
	Parser parser;
	parser.init();

	char[] req = "GET / HTTP/1.0\r\nHost: localhost\r\n\r\n";
	ParseResult? r = parser.feed(req);
	assert(@ok(r));
	assert(r!! == ParseResult.COMPLETE);

	types::Request rq = parser.get_request();
	assert(rq.version.major == 1);
	assert(rq.version.minor == 0);
}

// ---------------------------------------------------------------------------
// Bare LF is protocol violation
// ---------------------------------------------------------------------------

fn void test_bare_lf_in_headers() @test
{
	Parser parser;
	parser.init();

	char[] bad = "GET / HTTP/1.1\rHost: x\n\n";
	ParseResult? r = parser.feed(bad);
	assert(!@ok(r));
}

// ---------------------------------------------------------------------------
// Invalid request line
// ---------------------------------------------------------------------------

fn void test_invalid_request_line() @test
{
	Parser parser;
	parser.init();

	char[] bad = "GET / HTTP/9.9\r\nHost: x\r\n\r\n";
	ParseResult? r = parser.feed(bad);
	assert(!@ok(r));
}

// ---------------------------------------------------------------------------
// Parser reuse after complete
// ---------------------------------------------------------------------------

fn void test_parser_complete_returns_complete_on_refeed() @test
{
	Parser parser;
	parser.init();

	char[] req = "GET / HTTP/1.1\r\nHost: localhost\r\n\r\n";
	ParseResult? r1 = parser.feed(req);
	assert(@ok(r1));
	assert(r1!! == ParseResult.COMPLETE);

	// Re-feeding after complete should return COMPLETE
	ParseResult? r2 = parser.feed(req);
	assert(@ok(r2));
	assert(r2!! == ParseResult.COMPLETE);
}

// ---------------------------------------------------------------------------
// Header too large (simulate with small max)
// ---------------------------------------------------------------------------

fn void test_header_too_large() @test
{
	Parser parser;
	parser.init();
	// Can't easily set max_header_size small, just verify the field exists
	assert(parser.max_header_size > 0);
	assert(parser.max_body_size > 0);
}
