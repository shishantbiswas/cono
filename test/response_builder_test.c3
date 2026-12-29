module response_builder_test;

import cono::response;
import cono::types;
import cono::enums;

// ---------------------------------------------------------------------------
// text() builder
// ---------------------------------------------------------------------------

fn void test_text_response_builder() @test
{
	types::Response res = cono::response::text("Hello, World!", 200);
	assert(res.status == 200);
	assert(res.status_text == enums::StatusText.OK);
	assert(res.content_type == enums::ContentType.TXT);
	assert(res.data.len() == 13);
	res.data.free();
	res.headers.free();
}

fn void test_text_response_404() @test
{
	types::Response res = cono::response::text("Not Found", 404);
	assert(res.status == 404);
	assert(res.status_text == enums::StatusText.NOT_FOUND);
	assert(res.content_type == enums::ContentType.TXT);
	res.data.free();
	res.headers.free();
}

fn void test_text_response_500() @test
{
	types::Response res = cono::response::text("Server Error", 500);
	assert(res.status == 500);
	assert(res.status_text == enums::StatusText.INTERNAL_SERVER_ERROR);
	assert(res.content_type == enums::ContentType.TXT);
	res.data.free();
	res.headers.free();
}

// ---------------------------------------------------------------------------
// json() builder
// ---------------------------------------------------------------------------

fn void test_json_response_builder() @test
{
	types::Response res = cono::response::json("{\"ok\": true}", 200);
	assert(res.status == 200);
	assert(res.status_text == enums::StatusText.OK);
	assert(res.content_type == enums::ContentType.JSON);
	assert(res.data.len() > 0);
	res.data.free();
	res.headers.free();
}

fn void test_json_response_201() @test
{
	types::Response res = cono::response::json("{\"id\": 1}", 201);
	assert(res.status == 201);
	assert(res.status_text == enums::StatusText.CREATED);
	assert(res.content_type == enums::ContentType.JSON);
	res.data.free();
	res.headers.free();
}

// ---------------------------------------------------------------------------
// build_response serialization
// ---------------------------------------------------------------------------

fn void test_build_response_has_status_line() @test
{
	types::Response res = cono::response::text("body", 200);
	res.headers.tinit();
	char[] raw = cono::response::build_response(res);
	// Must start with "HTTP/1.1 200 OK"
	char[] expect = (char[]){'H','T','T','P','/','1','.','1',' ','2','0','0',' ','O','K'};
	assert(raw.len >= expect.len);
	for (usz i = 0; i < expect.len; i++)
	{
		assert(raw[i] == expect[i]);
	}
	res.data.free();
	res.headers.free();
}

fn void test_build_response_has_content_length() @test
{
	types::Response res = cono::response::text("hello", 200);
	res.headers.tinit();
	char[] raw = cono::response::build_response(res);
	// Must contain "Content-Length: 5"
	char[] cl = (char[]){'C','o','n','t','e','n','t','-','L','e','n','g','t','h',':',' ','5'};
	assert(raw.len >= cl.len);
	bool found = false;
	for (usz i = 0; i + cl.len <= raw.len; i++)
	{
		bool match = true;
		for (usz j = 0; j < cl.len; j++)
		{
			if (raw[i + j] != cl[j]) { match = false; break; }
		}
		if (match) { found = true; break; }
	}
	assert(found);
	res.data.free();
	res.headers.free();
}

fn void test_build_response_has_content_type() @test
{
	types::Response res = cono::response::json("{}", 200);
	res.headers.tinit();
	char[] raw = cono::response::build_response(res);
	char[] ct = (char[]){'C','o','n','t','e','n','t','-','T','y','p','e',':',' ','a','p','p','l','i','c','a','t','i','o','n','/','j','s','o','n'};
	assert(raw.len >= ct.len);
	bool found = false;
	for (usz i = 0; i + ct.len <= raw.len; i++)
	{
		bool match = true;
		for (usz j = 0; j < ct.len; j++)
		{
			if (raw[i + j] != ct[j]) { match = false; break; }
		}
		if (match) { found = true; break; }
	}
	assert(found);
	res.data.free();
	res.headers.free();
}

fn void test_build_response_ends_with_body() @test
{
	types::Response res = cono::response::text("MYBODY", 200);
	res.headers.tinit();
	char[] raw = cono::response::build_response(res);
	char[] body = (char[]){'M','Y','B','O','D','Y'};
	assert(raw.len >= body.len);
	// Last 6 bytes should be the body
	for (usz i = 0; i < body.len; i++)
	{
		assert(raw[raw.len - body.len + i] == body[i]);
	}
	res.data.free();
	res.headers.free();
}

fn void test_build_response_includes_custom_headers() @test
{
	types::Response res = cono::response::text("x", 200);
	res.headers.tinit();
	res.headers.set("X-Custom-Header", "custom-value");
	char[] raw = cono::response::build_response(res);
	char[] hdr = (char[]){'X','-','C','u','s','t','o','m','-','H','e','a','d','e','r',':',' ','c','u','s','t','o','m','-','v','a','l','u','e'};
	assert(raw.len >= hdr.len);
	bool found = false;
	for (usz i = 0; i + hdr.len <= raw.len; i++)
	{
		bool match = true;
		for (usz j = 0; j < hdr.len; j++)
		{
			if (raw[i + j] != hdr[j]) { match = false; break; }
		}
		if (match) { found = true; break; }
	}
	assert(found);
	res.data.free();
	res.headers.free();
}

// ---------------------------------------------------------------------------
// status_text_for
// ---------------------------------------------------------------------------

fn void test_status_text_for_all() @test
{
	assert(cono::response::status_text_for(200) == enums::StatusText.OK);
	assert(cono::response::status_text_for(201) == enums::StatusText.CREATED);
	assert(cono::response::status_text_for(204) == enums::StatusText.NO_CONTENT);
	assert(cono::response::status_text_for(400) == enums::StatusText.OK); // default fallback
	assert(cono::response::status_text_for(404) == enums::StatusText.NOT_FOUND);
	assert(cono::response::status_text_for(500) == enums::StatusText.INTERNAL_SERVER_ERROR);
	assert(cono::response::status_text_for(999) == enums::StatusText.OK); // default fallback
}
