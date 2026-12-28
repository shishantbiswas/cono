module websocket_frame_test;

import cono::websocket;

@test
fn void test_text_frame_roundtrip()
{
	char[] frame = websocket::ws_text_frame("hello", true);
	usz consumed = 0;
	WsFrame? decoded = websocket::ws_decode_frame(frame, &consumed);
	assert(decoded != null);
	assert(decoded!!.opcode == websocket::WsFrameOpcode.TEXT);
	assert(decoded!!.fin == true);
	assert(consumed == frame.len);

	char[] payload = decoded!!.payload;
	assert(payload.len == 5);
	assert(payload[0] == 'h' && payload[1] == 'e' && payload[2] == 'l' && payload[3] == 'l' && payload[4] == 'o');
}

@test
fn void test_decode_needs_more_data()
{
	char[] frame = websocket::ws_text_frame("hi", true);
	usz consumed = 0;
	WsFrame? decoded = websocket::ws_decode_frame(frame[0..1], &consumed);
	assert(decoded == null);
}

@test
fn void test_close_frame()
{
	char[] frame = websocket::ws_close_frame(1000, (char[]){});
	usz consumed = 0;
	WsFrame? decoded = websocket::ws_decode_frame(frame, &consumed);
	assert(decoded != null);
	assert(decoded!!.opcode == websocket::WsFrameOpcode.CLOSE);
	assert(consumed == frame.len);
}

@test
fn void test_ping_frame()
{
	char[] frame = websocket::ws_encode_frame(websocket::WsFrameOpcode.PING, (char[]){'A','B'}, true);
	usz consumed = 0;
	WsFrame? decoded = websocket::ws_decode_frame(frame, &consumed);
	assert(decoded != null);
	assert(decoded!!.opcode == websocket::WsFrameOpcode.PING);
	assert(decoded!!.payload.len == 2);
	assert(decoded!!.payload[0] == 'A' && decoded!!.payload[1] == 'B');
}

@test
fn void test_binary_frame()
{
	char[] payload = (char[]){0x00, 0x01, 0x02, 0xFF};
	char[] frame = websocket::ws_encode_frame(websocket::WsFrameOpcode.BINARY, payload, true);
	usz consumed = 0;
	WsFrame? decoded = websocket::ws_decode_frame(frame, &consumed);
	assert(decoded != null);
	assert(decoded!!.opcode == websocket::WsFrameOpcode.BINARY);
	assert(decoded!!.payload.len == 4);
}

@test
fn void test_accept_key_is_non_empty()
{
	String key = websocket::ws_accept_key("dGhlIHNhbXBsZSBub25jZQ==");
	assert(key.len > 0);
	// Known RFC 6455 example: dGhlIHNhbXBsZSBub25jZQ== -> s3pPLMBiTxaQ9kYGzzhZRbK+xOo=
	assert(key == "s3pPLMBiTxaQ9kYGzzhZRbK+xOo=");
}

@test
fn void test_handshake_response_contains_101()
{
	String key = websocket::ws_accept_key("s3pPLMBiTxaQ9kYGzzhZRbK+xOo=");
	char[] resp = websocket::ws_handshake_response(key);
	char[] start = (char[]){'H','T','T','P','/','1','.','1',' ','1','0','1'};
	assert(resp.len >= start.len);
	for (usz i = 0; i < start.len; i++)
	{
		assert(resp[i] == start[i]);
	}
}
