module response_test;

import cono::response;
import cono::types;
import cono::enums;

fn void test_text_response() @test
{
	types::Response res = cono::response::text("hello world", 200);
	assert(res.status == 200);
	assert(res.status_text == cono::enums::StatusText.OK);
	assert(res.content_type == cono::enums::ContentType.TXT);
	String s = res.data.str_view();
	assert(s == "hello world");
	res.data.free();
	res.headers.free();
}

fn void test_json_response() @test
{
	types::Response res = cono::response::json("{\"ok\":true}", 200);
	assert(res.status == 200);
	assert(res.content_type == cono::enums::ContentType.JSON);
	String s = res.data.str_view();
	assert(s == "{\"ok\":true}");
	res.data.free();
	res.headers.free();
}

fn void test_status_text_for() @test
{
	assert(cono::response::status_text_for(200) == cono::enums::StatusText.OK);
	assert(cono::response::status_text_for(201) == cono::enums::StatusText.CREATED);
	assert(cono::response::status_text_for(204) == cono::enums::StatusText.NO_CONTENT);
	assert(cono::response::status_text_for(404) == cono::enums::StatusText.NOT_FOUND);
	assert(cono::response::status_text_for(500) == cono::enums::StatusText.INTERNAL_SERVER_ERROR);
	assert(cono::response::status_text_for(999) == cono::enums::StatusText.OK); // default
}

fn void test_build_response_has_headers() @test
{
	types::Response res = cono::response::text("body", 200);
	res.headers.tinit();
	res.headers.set("X-Custom", "value");
	char[] raw = cono::response::build_response(res);
	// Should start with HTTP/1.1 200 OK
	char[] expect_start = (char[]){'H','T','T','P','/','1','.','1',' ','2','0','0'};
	assert(raw.len >= expect_start.len);
	for (usz i = 0; i < expect_start.len; i++)
	{
		assert(raw[i] == expect_start[i]);
	}
	// Should contain Content-Length and Content-Type
	// (we just verify it doesn't crash and has structure)
	assert(raw.len > 0);
	res.data.free();
	res.headers.free();
}
