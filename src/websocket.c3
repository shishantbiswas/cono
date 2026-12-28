module cono::websocket;

/**
 * cono::websocket - WebSocket server (RFC 6455).
 *
 * Clean-room reimplementation: upgrade handshake (SHA-1 + base64 accept key),
 * frame encoding/decoding, text/binary messages, ping/pong and close.
 *
 * The framing/handshake helpers here are pure functions; the connection-level
 * read/echo loop is orchestrated by cono.c3's connection worker over co fibers.
 * Depends on cono::types (not on cono), avoiding circular deps.
 */

import std::core::string;
import std::io;

import async::tcp;

import cono::types;
import cono::enums;
import cono::http;

// ---------------------------------------------------------------------------
// base64
// ---------------------------------------------------------------------------

const char[] BASE64_CHARS = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";

fn String base64_encode(char[] data)
{
	DString out;
	out.tinit();
	usz i = 0;
	while (i < data.len)
	{
		u32 a = (u32)data[i];
		u32 b = (i + 1 < data.len) ? (u32)data[i + 1] : 0;
		u32 c = (i + 2 < data.len) ? (u32)data[i + 2] : 0;

		u32 triple = (a << 16) | (b << 8) | c;

		out.append_char(BASE64_CHARS[(triple >> 18) & 0x3F]);
		out.append_char(BASE64_CHARS[(triple >> 12) & 0x3F]);
		out.append_char(i + 1 < data.len ? BASE64_CHARS[(triple >> 6) & 0x3F] : '=');
		out.append_char(i + 2 < data.len ? BASE64_CHARS[triple & 0x3F] : '=');
		i += 3;
	}
	String s = out.str_view();
	out.free();
	return s;
}

// ---------------------------------------------------------------------------
// SHA-1 (RFC 3174)
// ---------------------------------------------------------------------------

fn u32 rotl(u32 x, u32 n) { return (x << n) | (x >> (32 - n)); }

fn u32[] sha1(char[] data)
{
	u32 h0 = 0x67452301, h1 = 0xEFCDAB89, h2 = 0x98BADCFE, h3 = 0x10325476, h4 = 0xC3D2E1F0;
	usz bitlen = (usz)data.len * 8;

	DString msg;
	msg.tinit();
	msg.append(data);
	msg.append_char(0x80);
	while ((msg.len() % 64) != 56) { msg.append_char(0); }
	for (usz i = 0; i < 8; i++)
	{
		msg.append_char((char)((bitlen >> (56 - i * 8)) & 0xFF));
	}

	usz num_blocks = msg.len() / 64;
	char[] blocks = msg.str_view();
	msg.free();

	u32 w[80];
	for (usz blk = 0; blk < num_blocks; blk++)
	{
		char[] chunk = blocks[blk * 64 .. (blk + 1) * 64];
		for (usz t = 0; t < 16; t++)
		{
			w[t] = ((u32)(u8)chunk[t * 4] << 24) |
			       ((u32)(u8)chunk[t * 4 + 1] << 16) |
			       ((u32)(u8)chunk[t * 4 + 2] << 8) |
			        (u32)(u8)chunk[t * 4 + 3];
		}
		for (usz t = 16; t < 80; t++)
		{
			w[t] = rotl(w[t - 3] ^ w[t - 8] ^ w[t - 14] ^ w[t - 16], 1);
		}

		u32 a = h0, b = h1, c = h2, d = h3, e = h4;
		for (usz t = 0; t < 80; t++)
		{
			u32 f;
			u32 k;
			if (t < 20) { f = (b & c) | ((~b) & d); k = 0x5A827999; }
			else if (t < 40) { f = b ^ c ^ d; k = 0x6ED9EBA1; }
			else if (t < 60) { f = (b & c) | (b & d) | (c & d); k = 0x8F1BBCDC; }
			else { f = b ^ c ^ d; k = 0xCA62C1D6; }

			u32 temp = rotl(a, 5) + f + e + k + w[t];
			e = d; d = c; c = rotl(b, 30); b = a; a = temp;
		}
		h0 += a; h1 += b; h2 += c; h3 += d; h4 += e;
	}

	u32[] result = { h0, h1, h2, h3, h4 };
	return result;
}

// ---------------------------------------------------------------------------
// Handshake
// ---------------------------------------------------------------------------

const String WS_GUID = "258EAFA5-E914-47DA-95CA-C5AB0DC85B11";

fn String ws_accept_key(String client_key)
{
	DString combined;
	combined.tinit();
	combined.append(client_key);
	combined.append(WS_GUID);
	String s = combined.str_view();
	combined.free();

	u32[] digest = sha1((char[])s.ptr[:s.len]);

	DString db;
	db.tinit();
	for (usz i = 0; i < 5; i++)
	{
		db.append_char((char)((digest[i] >> 24) & 0xFF));
		db.append_char((char)((digest[i] >> 16) & 0xFF));
		db.append_char((char)((digest[i] >> 8) & 0xFF));
		db.append_char((char)(digest[i] & 0xFF));
	}
	char[] dba = db.str_view();
	db.free();
	return base64_encode(dba);
}

// Build the HTTP 101 Switching Protocols response for a WebSocket upgrade.
fn char[] ws_handshake_response(String accept_key)
{
	DString res;
	res.tinit();
	res.appendf("HTTP/1.1 101 Switching Protocols\r\n");
	res.appendf("Upgrade: websocket\r\n");
	res.appendf("Connection: Upgrade\r\n");
	res.appendf("Sec-WebSocket-Accept: %s\r\n", accept_key);
	res.appendf("Server: cono/0.1.0\r\n");
	res.appendf("\r\n");
	String s = res.str_view();
	res.free();
	return (char[])s.ptr[:s.len];
}

// ---------------------------------------------------------------------------
// Framing (RFC 6455 §5)
// ---------------------------------------------------------------------------

enum WsFrameOpcode : u8 {
	CONTINUATION = 0,
	TEXT = 1,
	BINARY = 2,
	CLOSE = 8,
	PING = 9,
	PONG = 10,
}

struct WsFrame {
	WsFrameOpcode opcode;
	bool fin;
	bool masked;
	char[] payload;
}

// Encode a server-to-client frame (server frames are not masked).
fn char[] ws_encode_frame(WsFrameOpcode opcode, char[] payload, bool fin)
{
	DString out;
	out.tinit();

	u8 b1 = (u8)opcode;
	if (fin) { b1 |= 0x80; }
	out.append_char((char)b1);

	usz len = payload.len;
	u8 b2 = 0; // server -> client: not masked
	if (len <= 125)
	{
		b2 |= (u8)len;
		out.append_char((char)b2);
		out.append(payload);
	}
	else if (len <= 0xFFFF)
	{
		b2 |= 126;
		out.append_char((char)b2);
		out.append_char((char)((len >> 8) & 0xFF));
		out.append_char((char)(len & 0xFF));
		out.append(payload);
	}
	else
	{
		b2 |= 127;
		out.append_char((char)b2);
		for (int j = 7; j >= 0; j--)
		{
			out.append_char((char)((len >> (j * 8)) & 0xFF));
		}
		out.append(payload);
	}

	String s = out.str_view();
	out.free();
	return (char[])s.ptr[:s.len];
}

fn char[] ws_text_frame(String text, bool fin)
{
	char[] payload = (char[])text.ptr[:text.len];
	return ws_encode_frame(WsFrameOpcode.TEXT, payload, fin);
}

fn char[] ws_close_frame(u16 code, char[] reason)
{
	DString out;
	out.tinit();
	out.append_char((char)((code >> 8) & 0xFF));
	out.append_char((char)(code & 0xFF));
	out.append(reason);
	char[] payload = out.str_view();
	out.free();
	return ws_encode_frame(WsFrameOpcode.CLOSE, payload, true);
}

// Decode a single client-to-server frame (masked). Returns null if more data needed.
// *consumed is set to the number of input bytes consumed when a frame is returned.
fn WsFrame? ws_decode_frame(char[] data, usz* consumed)
{
	if (data.len < 2) { return null; }

	u8 b1 = (u8)data[0];
	u8 b2 = (u8)data[1];
	bool fin = (b1 & 0x80) != 0;
	WsFrameOpcode opcode = (WsFrameOpcode)(b1 & 0x0F);
	bool masked = (b2 & 0x80) != 0;
	usz len = (usz)(b2 & 0x7F);

	usz offset = 2;
	if (len == 126)
	{
		if (data.len < 8) { return null; }
		len = ((usz)data[2] << 8) | (usz)data[3];
		offset = 4;
	}
	else if (len == 127)
	{
		if (data.len < 14) { return null; }
		len = 0;
		for (usz j = 2; j <= 9; j++) { len = (len << 8) | (usz)data[j]; }
		offset = 10;
	}

	char mask[4] = { 0, 0, 0, 0 };
	if (masked)
	{
		if (data.len < offset + 4) { return null; }
		mask[0] = data[offset]; mask[1] = data[offset + 1];
		mask[2] = data[offset + 2]; mask[3] = data[offset + 3];
		offset += 4;
	}

	if (data.len < offset + len) { return null; }

	char[] payload = mem::new_array(char, len);
	for (usz j = 0; j < len; j++)
	{
		payload[j] = data[offset + j];
		if (masked) { payload[j] ^= mask[j % 4]; }
	}

	*consumed = offset + len;

	return (WsFrame){
		.opcode = opcode,
		.fin = fin,
		.masked = masked,
		.payload = payload
	};
}

// ---------------------------------------------------------------------------
// Upgrade
// ---------------------------------------------------------------------------

fn bool is_upgrade_request(types::Request* req)
{
	return http::is_upgrade(&req->headers);
}

// Perform the WebSocket upgrade handshake: write the 101 response to the client.
// Returns the accept key used (caller may log it) or null on bad handshake.
fn String? ws_do_handshake(tcp::TcpConnection* client, types::Request* req)
{
	String? key = req->headers.get("sec-websocket-key");
	if (catch err = key) { return null; }
	String accept_key = ws_accept_key(key!!);
	char[] resp = ws_handshake_response(accept_key);
	client.write(resp, null, null)!!;
	return accept_key;
}
