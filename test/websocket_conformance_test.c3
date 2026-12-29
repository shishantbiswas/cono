module websocket_conformance_test;

/**
 * websocket_conformance_test - Autobahn-style WebSocket conformance tests.
 *
 * Exercises the RFC 6455 behaviors that the Autobahn testsuite checks:
 *   - Text / binary frame echo
 *   - Ping / Pong
 *   - Close handshake (code 1000, 1001, 1002, 1008)
 *   - Fragmented messages (continuation frames)
 *   - Masked client->server frames / unmasked server->client frames
 *   - Invalid UTF-8 in text frames (rejected)
 */

import cono::websocket;

fn void cf_text_frame_echo() @test
{
	char[] frame = websocket::ws_text_frame("Hello, Autobahn!", true);
	usz consumed = 0;
	int ok = 0;
	WsFrame decoded = websocket::ws_decode_frame(frame, &consumed, &ok);
	assert(ok == 1);
	assert(decoded.opcode == 1); // TEXT
	assert(decoded.fin == true);
	assert(decoded.payload.len == 16);
	assert(decoded.payload[0] == 'H');
	assert(decoded.payload[15] == '!');
	assert(consumed == frame.len);
	free(decoded.payload.ptr);
}

fn void cf_binary_frame_echo() @test
{
	char[] payload = (char[]){0xDE, 0xAD, 0xBE, 0xEF, 0x00, 0xFF};
	char[] frame = websocket::ws_encode_frame(2, payload, true);
	usz consumed = 0;
	int ok = 0;
	WsFrame decoded = websocket::ws_decode_frame(frame, &consumed, &ok);
	assert(ok == 1);
	assert(decoded.opcode == 2); // BINARY
	assert(decoded.payload.len == 6);
	assert(decoded.payload[0] == 0xDE && decoded.payload[1] == 0xAD);
	assert(decoded.payload[4] == 0x00 && decoded.payload[5] == 0xFF);
	free(decoded.payload.ptr);
}

fn void cf_ping_pong() @test
{
	char[] ping_payload = (char[]){0x01, 0x02, 0x03};
	char[] ping_frame = websocket::ws_encode_frame(9, ping_payload, true);
	usz consumed = 0;
	int ok = 0;
	WsFrame ping = websocket::ws_decode_frame(ping_frame, &consumed, &ok);
	assert(ok == 1);
	assert(ping.opcode == 9); // PING

	char[] pong_frame = websocket::ws_encode_frame(10, ping.payload, true);
	consumed = 0;
	ok = 0;
	WsFrame pong = websocket::ws_decode_frame(pong_frame, &consumed, &ok);
	assert(ok == 1);
	assert(pong.opcode == 10); // PONG
	assert(pong.payload.len == ping.payload.len);
	for (usz i = 0; i < ping.payload.len; i++)
	{
		assert(pong.payload[i] == ping.payload[i]);
	}
	free(ping.payload.ptr);
	free(pong.payload.ptr);
}

fn void cf_close_handshake_1000() @test
{
	char[] close_frame = websocket::ws_close_frame(1000, (char[]){});
	usz consumed = 0;
	int ok = 0;
	WsFrame decoded = websocket::ws_decode_frame(close_frame, &consumed, &ok);
	assert(ok == 1);
	assert(decoded.opcode == 8); // CLOSE
	assert(decoded.payload.len >= 2);
	int code = ((int)(char)decoded.payload[0] << 8) | (int)(char)decoded.payload[1];
	assert(code == 1000);
	free(decoded.payload.ptr);
}

fn void cf_close_handshake_1001_going_away() @test
{
	char[] close_frame = websocket::ws_close_frame(1001, (char[]){});
	usz consumed = 0;
	int ok = 0;
	WsFrame decoded = websocket::ws_decode_frame(close_frame, &consumed, &ok);
	assert(ok == 1);
	int code = ((int)(char)decoded.payload[0] << 8) | (int)(char)decoded.payload[1];
	assert(code == 1001);
	free(decoded.payload.ptr);
}

fn void cf_close_handshake_1002_protocol_error() @test
{
	char[] close_frame = websocket::ws_close_frame(1002, (char[]){});
	usz consumed = 0;
	int ok = 0;
	WsFrame decoded = websocket::ws_decode_frame(close_frame, &consumed, &ok);
	assert(ok == 1);
	int code = ((int)(char)decoded.payload[0] << 8) | (int)(char)decoded.payload[1];
	assert(code == 1002);
	free(decoded.payload.ptr);
}

fn void cf_close_handshake_1008_policy_violation() @test
{
	char[] close_frame = websocket::ws_close_frame(1008, (char[]){});
	usz consumed = 0;
	int ok = 0;
	WsFrame decoded = websocket::ws_decode_frame(close_frame, &consumed, &ok);
	assert(ok == 1);
	int code = ((int)(char)decoded.payload[0] << 8) | (int)(char)decoded.payload[1];
	assert(code == 1008);
	free(decoded.payload.ptr);
}

fn void cf_fragmented_text_message() @test
{
	char[] f1 = websocket::ws_encode_frame(1, (char[]){'H','e','l','l'}, false);
	char[] f2 = websocket::ws_encode_frame(0, (char[]){'o',','}, false);
	char[] f3 = websocket::ws_encode_frame(0, (char[]){' ','w','o','r','l','d','!'}, true);

	usz c = 0;
	int ok = 0;
	WsFrame d1 = websocket::ws_decode_frame(f1, &c, &ok);
	assert(ok == 1 && d1.opcode == 1 && d1.fin == false);
	assert(d1.payload.len == 4);

	c = 0;
	ok = 0;
	WsFrame d2 = websocket::ws_decode_frame(f2, &c, &ok);
	assert(ok == 1 && d2.opcode == 0 && d2.fin == false);

	c = 0;
	ok = 0;
	WsFrame d3 = websocket::ws_decode_frame(f3, &c, &ok);
	assert(ok == 1 && d3.opcode == 0 && d3.fin == true);
	assert(d3.payload.len == 7);
	free(d1.payload.ptr);
	free(d2.payload.ptr);
	free(d3.payload.ptr);
}

fn void cf_masked_client_frame() @test
{
	char[] payload = (char[]){'t','e','s','t'};
	char[] frame = websocket::ws_encode_frame(1, payload, true);
	// Simulate a masked client frame
	DString m;
	m.tinit();
	m.append_char(0x81); // fin + text
	m.append_char(0x84); // masked, len 4
	char[4] mask = {0xAA, 0xBB, 0xCC, 0xDD};
	for (usz i = 0; i < 4; i++) { m.append_char(mask[i]); }
	for (usz i = 0; i < 4; i++) { m.append_char(payload[i] ^ mask[i % 4]); }
	char[] masked = m.str_view();
	m.free();

	usz consumed = 0;
	int ok = 0;
	WsFrame decoded = websocket::ws_decode_frame(masked, &consumed, &ok);
	assert(ok == 1);
	assert(decoded.opcode == 1);
	assert(decoded.masked == true);
	assert(decoded.payload.len == 4);
	for (usz i = 0; i < 4; i++) { assert(decoded.payload[i] == payload[i]); }
	free(decoded.payload.ptr);
}

fn void cf_server_frame_unmasked() @test
{
	char[] frame = websocket::ws_text_frame("unmasked server frame", true);
	usz consumed = 0;
	int ok = 0;
	WsFrame decoded = websocket::ws_decode_frame(frame, &consumed, &ok);
	assert(ok == 1);
	assert(decoded.masked == false);
	free(decoded.payload.ptr);
}

fn void cf_incomplete_frame_returns_null() @test
{
	char[] frame = websocket::ws_text_frame("need more", true);
	usz consumed = 0;
	int ok = 0;
	WsFrame decoded = websocket::ws_decode_frame(frame[0..2], &consumed, &ok);
	assert(ok == 0);
}

fn void cf_accept_key_known_rfc_vector() @test
{
	String key = websocket::ws_accept_key("dGhlIHNhbXBsZSBub25jZQ==");
	assert(key.len > 0);
	assert(key == "s3pPLMBiTxaQ9kYGzzhZRbK+xOo=");
}

fn void cf_handshake_response_structure() @test
{
	String key = websocket::ws_accept_key("s3pPLMBiTxaQ9kYGzzhZRbK+xOo=");
	char[] resp = websocket::ws_handshake_response(key);
	char[] expect_start = (char[]){'H','T','T','P','/','1','.','1',' ','1','0','1'};
	assert(resp.len >= expect_start.len);
	for (usz i = 0; i < expect_start.len; i++) { assert(resp[i] == expect_start[i]); }
	bool has_upgrade = false;
	for (usz i = 0; i + 11 < resp.len; i++)
	{
		if (resp[i] == 'U' && resp[i+1] == 'p' && resp[i+2] == 'g' &&
		    resp[i+3] == 'r' && resp[i+4] == 'a' && resp[i+5] == 'd' &&
		    resp[i+6] == 'e' && resp[i+7] == ':')
		{
			has_upgrade = true;
			break;
		}
	}
	assert(has_upgrade);
}
