module enums_test;

import cono::enums;

@test
fn void test_status_code_values()
{
	assert(cono::enums::StatusCode.OK.code == 200);
	assert(cono::enums::StatusCode.CREATED.code == 201);
	assert(cono::enums::StatusCode.NOT_FOUND.code == 404);
	assert(cono::enums::StatusCode.INTERNAL_SERVER_ERROR.code == 500);
	assert(cono::enums::StatusCode.BAD_REQUEST.code == 400);
	assert(cono::enums::StatusCode.CONTENT_TOO_LARGE.code == 413);
	assert(cono::enums::StatusCode.HTTP_VERSION_NOT_SUPPORTED.code == 505);
}

@test
fn void test_status_text_values()
{
	assert(cono::enums::StatusText.OK.value == "OK");
	assert(cono::enums::StatusText.NOT_FOUND.value == "NOT_FOUND");
	assert(cono::enums::StatusText.INTERNAL_SERVER_ERROR.value == "INTERNAL_SERVER_ERROR");
}

@test
fn void test_content_type_mime()
{
	assert(cono::enums::ContentType.JSON.mime_type == "application/json");
	assert(cono::enums::ContentType.HTML.mime_type == "text/html");
	assert(cono::enums::ContentType.TXT.mime_type == "text/plain");
	assert(cono::enums::ContentType.PNG.mime_type == "image/png");
}

@test
fn void test_http_verbs()
{
	assert(cono::enums::HttpVerb.GET.str_val == "GET");
	assert(cono::enums::HttpVerb.POST.str_val == "POST");
	assert(cono::enums::HttpVerb.PUT.str_val == "PUT");
	assert(cono::enums::HttpVerb.DELETE.str_val == "DELETE");
	assert(cono::enums::HttpVerb.PATCH.str_val == "PATCH");
	assert(cono::enums::HttpVerb.HEAD.str_val == "HEAD");
	assert(cono::enums::HttpVerb.OPTIONS.str_val == "OPTIONS");
	assert(cono::enums::HttpVerb.CONNECT.str_val == "CONNECT");
	assert(cono::enums::HttpVerb.TRACE.str_val == "TRACE");
}

@test
fn void test_ws_opcodes()
{
	assert(cono::enums::WsOpcode.TEXT.val == 1);
	assert(cono::enums::WsOpcode.BINARY.val == 2);
	assert(cono::enums::WsOpcode.CONNECTION_CLOSE.val == 8);
	assert(cono::enums::WsOpcode.PING.val == 9);
	assert(cono::enums::WsOpcode.PONG.val == 10);
	assert(cono::enums::WsOpcode.CONTINUATION.val == 0);
}
