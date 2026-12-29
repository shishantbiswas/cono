module websocket_handshake_test;

import cono::websocket;
import cono::types;
import cono::enums;

// ---------------------------------------------------------------------------
// ws_accept_key RFC 6455 vector
// ---------------------------------------------------------------------------

fn void test_accept_key_rfc_vector() @test
{
	// RFC 6455 example: dGhlIHNhbXBsZSBub25jZQ== -> s3pPLMBiTxaQ9kYGzzhZRbK+xOo=
	String key = websocket::ws_accept_key("dGhlIHNhbXBsZSBub25jZQ==");
	assert(key.len > 0);
	assert(key == "s3pPLMBiTxaQ9kYGzzhZRbK+xOo=");
}

fn void test_accept_key_different_input() @test
{
	String key1 = websocket::ws_accept_key("abc123");
	String key2 = websocket::ws_accept_key("def456");
	assert(key1.len > 0);
	assert(key2.len > 0);
	assert(key1 != key2);
}

// ---------------------------------------------------------------------------
// ws_handshake_response structure
// ---------------------------------------------------------------------------

fn void test_handshake_response_101() @test
{
	String key = websocket::ws_accept_key("s3pPLMBiTxaQ9kYGzzhZRbK+xOo=");
	char[] resp = websocket::ws_handshake_response(key);
	char[] expect_start = (char[]){'H','T','T','P','/','1','.','1',' ','1','0','1'};
	assert(resp.len >= expect_start.len);
	for (usz i = 0; i < expect_start.len; i++)
	{
		assert(resp[i] == expect_start[i]);
	}
}

fn void test_handshake_response_has_upgrade() @test
{
	String key = websocket::ws_accept_key("test-key");
	char[] resp = websocket::ws_handshake_response(key);
	bool found = false;
	for (usz i = 0; i + 7 < resp.len; i++)
	{
		if (resp[i] == 'U' && resp[i+1] == 'p' && resp[i+2] == 'g' &&
		    resp[i+3] == 'r' && resp[i+4] == 'a' && resp[i+5] == 'd' &&
		    resp[i+6] == 'e')
		{
			found = true;
			break;
		}
	}
	assert(found);
}

fn void test_handshake_response_has_sec_accept() @test
{
	String key = websocket::ws_accept_key("test-key");
	char[] resp = websocket::ws_handshake_response(key);
	bool found = false;
	for (usz i = 0; i + 19 < resp.len; i++)
	{
		if (resp[i] == 'S' && resp[i+1] == 'e' && resp[i+2] == 'c' &&
		    resp[i+3] == '-' && resp[i+4] == 'W' && resp[i+5] == 'e' &&
		    resp[i+6] == 'b' && resp[i+7] == 'S' && resp[i+8] == 'o' &&
		    resp[i+9] == 'c' && resp[i+10] == 'k' && resp[i+11] == 'e' &&
		    resp[i+12] == 't' && resp[i+13] == '-' && resp[i+14] == 'A' &&
		    resp[i+15] == 'c' && resp[i+16] == 'c' && resp[i+17] == 'e' &&
		    resp[i+18] == 'p' && resp[i+19] == 't')
		{
			found = true;
			break;
		}
	}
	assert(found);
}

// ---------------------------------------------------------------------------
// ws_do_handshake with missing key returns empty
// ---------------------------------------------------------------------------

fn void test_do_handshake_missing_key() @test
{
	// Create a request without sec-websocket-key
	types::Request req;
	req.headers.tinit();
	req.headers.set("upgrade", "websocket");
	String result = websocket::ws_do_handshake(null, &req);
	assert(result.len == 0);
	req.headers.free();
}

// ---------------------------------------------------------------------------
// ws_close_frame structure
// ---------------------------------------------------------------------------

fn void test_close_frame_has_code() @test
{
	char[] frame = websocket::ws_close_frame(1000, (char[]){});
	assert(frame.len >= 2);
	// Close frame starts with 0x88 (fin + close opcode)
	assert(frame[0] == 0x88);
	// Second byte is mask bit + length: server frames are not masked, so
	// mask bit is clear and length is 2 → 0x02.
	assert(frame[1] == 0x02); // not masked, length 2
	// Code 1000 = 0x03E8
	assert(frame[2] == 0x03);
	assert(frame[3] == 0xE8);
}

// ---------------------------------------------------------------------------
// ws_text_frame structure
// ---------------------------------------------------------------------------

fn void test_text_frame_structure() @test
{
	char[] frame = websocket::ws_text_frame("hi", true);
	assert(frame[0] == 0x81); // fin + text opcode
	assert(frame[1] == 0x02); // not masked, length 2
	assert(frame[2] == 'h');
	assert(frame[3] == 'i');
}
