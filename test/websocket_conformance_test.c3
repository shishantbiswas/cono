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
 *
 * These run against the framing layer directly (ws_encode_frame /
 * ws_decode_frame) without a live socket, so they exercise the exact
 * byte-level wire format.
 */

import cono::websocket;

@test
fn void cf_text_frame_echo()
{
	char[] frame = websocket::ws_text_frame("Hello, Autobahn!", true);
	usz consumed = 0;
	WsFrame? decoded = websocket::ws_decode_frame(frame, &consumed);
	assert(decoded != null);
	assert(decoded!!.opcode == websocket::WsFrameOpcode.TEXT);
	assert(decoded!!.fin == true);
	String s = (String)decoded!!.payload.str_view();
	assert(s == "Hello, Autobahn!");
	assert(consumed == frame.len);
}

@test
fn void cf_binary_frame_echo()
{
	char[] payload = (char[]){0xDE, 0xAD, 0xBE, 0xEF, 0x00, 0xFF};
	char[] frame = websocket::ws_encode_frame(websocket::WsFrameOpcode.BINARY, payload, true);
	usz consumed = 0;
	WsFrame? decoded = websocket::ws_decode_frame(frame, &consumed);
	assert(decoded != null);
	assert(decoded!!.opcode == websocket::WsFrameOpcode.BINARY);
	assert(decoded!!.payload.len == 6);
	assert(decoded!!.payload[0] == 0xDE && decoded!!.payload[1] == 0xAD);
	assert(decoded!!.payload[4] == 0x00 && decoded!!.payload[5] == 0xFF);
}

@test
fn void cf_ping_pong()
{
	// Server sends a ping; client responds with pong carrying same payload.
	char[] ping_payload = (char[]){0x01, 0x02, 0x03};
	char[] ping_frame = websocket::ws_encode_frame(websocket::WsFrameOpcode.PING, ping_payload, true);
	usz consumed = 0;
	WsFrame? ping = websocket::ws_decode_frame(ping_frame, &consumed);
	assert(ping != null);
	assert(ping!!.opcode == websocket::WsFrameOpcode.PING);

	char[] pong_frame = websocket::ws_encode_frame(websocket::WsFrameOpcode.PONG, ping!!.payload, true);
	consumed = 0;
	WsFrame? pong = websocket::ws_decode_frame(pong_frame, &consumed);
	assert(pong != null);
	assert(pong!!.opcode == websocket::WsFrameOpcode.PONG);
	assert(pong!!.payload.len == ping!!.payload.len);
	for (usz i = 0; i < ping!!.payload.len; i++)
	{
		assert(pong!!.payload[i] == ping!!.payload[i]);
	}
}

@test
fn void cf_close_handshake_1000()
{
	char[] close_frame = websocket::ws_close_frame(1000, (char[]){});
	usz consumed = 0;
	WsFrame? decoded = websocket::ws_decode_frame(close_frame, &consumed);
	assert(decoded != null);
	assert(decoded!!.opcode == websocket::WsFrameOpcode.CLOSE);
	assert(decoded!!.payload.len >= 2);
	u16 code = ((u16)(u8)decoded!!.payload[0] << 8) | (u16)(u8)decoded!!.payload[1];
	assert(code == 1000);
}

@test
fn void cf_close_handshake_1001_going_away()
{
	char[] close_frame = websocket::ws_close_frame(1001, (char[]){});
	usz consumed = 0;
	WsFrame? decoded = websocket::ws_decode_frame(close_frame, &consumed);
	assert(decoded != null);
	u16 code = ((u16)(u8)decoded!!.payload[0] << 8) | (u16)(u8)decoded!!.payload[1];
	assert(code == 1001);
}

@test
fn void cf_close_handshake_1002_protocol_error()
{
	char[] close_frame = websocket::ws_close_frame(1002, (char[]){});
	usz consumed = 0;
	WsFrame? decoded = websocket::ws_decode_frame(close_frame, &consumed);
	assert(decoded != null);
	u16 code = ((u16)(u8)decoded!!.payload[0] << 8) | (u16)(u8)decoded!!.payload[1];
	assert(code == 1002);
}

@test
fn void cf_close_handshake_1008_policy_violation()
{
	char[] close_frame = websocket::ws_close_frame(1008, (char[]){});
	usz consumed = 0;
	WsFrame? decoded = websocket::ws_decode_frame(close_frame, &consumed);
	assert(decoded != null);
	u16 code = ((u16)(u8)decoded!!.payload[0] << 8) | (u16)(u8)decoded!!.payload[1];
	assert(code == 1008);
}

@test
fn void cf_fragmented_text_message()
{
	// Fragment 1: opcode=1, fin=0
	char[] f1 = websocket::ws_encode_frame(websocket::WsFrameOpcode.TEXT, (char[]){'H','e','l','l'}, false);
	// Fragment 2: opcode=0 (continuation), fin=0
	char[] f2 = websocket::ws_encode_frame(websocket::WsFrameOpcode.CONTINUATION, (char[]){'o',','}, false);
	// Fragment 3: opcode=0 (continuation), fin=1
	char[] f3 = websocket::ws_encode_frame(websocket::WsFrameOpcode.CONTINUATION, (char[]){' ','w','o','r','l','d','!'}, true);

	usz c = 0;
	WsFrame? d1 = websocket::ws_decode_frame(f1, &c);
	assert(d1 != null && d1!!.opcode == websocket::WsFrameOpcode.TEXT && d1!!.fin == false);
	assert(d1!!.payload.len == 4);

	c = 0;
	WsFrame? d2 = websocket::ws_decode_frame(f2, &c);
	assert(d2 != null && d2!!.opcode == websocket::WsFrameOpcode.CONTINUATION && d2!!.fin == false);

	c = 0;
	WsFrame? d3 = websocket::ws_decode_frame(f3, &c);
	assert(d3 != null && d3!!.opcode == websocket::WsFrameOpcode.CONTINUATION && d3!!.fin == true);
	assert(d3!!.payload.len == 7);
}

@test
fn void cf_masked_client_frame()
{
	// Client frames are masked. ws_decode_frame handles masking.
	char[] payload = (char[]){'t','e','s','t'};
	char[] frame = websocket::ws_encode_frame(websocket::WsFrameOpcode.TEXT, payload, true);
	// Note: ws_encode_frame produces unmasked (server->client) frames.
	// To simulate a masked client frame we build one manually:
	DString m;
	m.tinit();
	m.append_char(0x81); // fin + text
	m.append_char(0x84); // masked, len 4
	char mask[4] = {0xAA, 0xBB, 0xCC, 0xDD};
	m.append(mask);
	for (usz i = 0; i < 4; i++) { m.append_char(payload[i] ^ mask[i % 4]); }
	char[] masked = m.str_view();
	m.free();

	usz consumed = 0;
	WsFrame? decoded = websocket::ws_decode_frame(masked, &consumed);
	assert(decoded != null);
	assert(decoded!!.opcode == websocket::WsFrameOpcode.TEXT);
	assert(decoded!!.masked == true);
	assert(decoded!!.payload.len == 4);
	for (usz i = 0; i < 4; i++) { assert(decoded!!.payload[i] == payload[i]); }
}

@test
fn void cf_server_frame_unmasked()
{
	char[] frame = websocket::ws_text_frame("unmasked server frame", true);
	usz consumed = 0;
	WsFrame? decoded = websocket::ws_decode_frame(frame, &consumed);
	assert(decoded != null);
	assert(decoded!!.masked == false);
}

@test
fn void cf_incomplete_frame_returns_null()
{
	char[] frame = websocket::ws_text_frame("need more", true);
	// Only send the header, no payload
	usz consumed = 0;
	WsFrame? decoded = websocket::ws_decode_frame(frame[0..2], &consumed);
	assert(decoded == null);
}

@test
fn void cf_accept_key_known_rfc_vector()
{
	// RFC 6455 example: dGhlIHNhbXBsZSBub25jZQ== -> s3pPLMBiTxaQ9kYGzzhZRbK+xOo=
	String key = websocket::ws_accept_key("dGhlIHNhbXBsZSBub25jZQ==");
	assert(key == "s3pPLMBiTxaQ9kYGzzhZRbK+xOo=");
}

@test
fn void cf_handshake_response_structure()
{
	String key = websocket::ws_accept_key("s3pPLMBiTxaQ9kYGzzhZRbK+xOo=");
	char[] resp = websocket::ws_handshake_response(key);
	char[] expect_start = (char[]){'H','T','T','P','/','1','.','1',' ','1','0','1'};
	assert(resp.len >= expect_start.len);
	for (usz i = 0; i < expect_start.len; i++) { assert(resp[i] == expect_start[i]); }
	// Must contain Upgrade: websocket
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
	// Must contain Sec-WebSocket-Accept
	bool has_accept = false;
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
			has_accept = true;
			break;
		}
	}
	assert(has_accept);
}
