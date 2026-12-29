module cono::websocket;

/**
 * cono::websocket - WebSocket server (RFC 6455).
 *
 * Clean-room reimplementation: upgrade handshake (SHA-1 + base64 accept key),
 * frame encoding/decoding, text/binary messages, ping/pong and close.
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
		// Mask with 0xFF so signed `char` bytes >= 0x80 map to 0..255.
		int a = (int)(data[i] & 0xFF);
		int b = (i + 1 < data.len) ? (int)(data[i + 1] & 0xFF) : 0;
		int c = (i + 2 < data.len) ? (int)(data[i + 2] & 0xFF) : 0;

		int triple = (a << 16) | (b << 8) | c;

		out.append_char(BASE64_CHARS[(triple >> 18) & 0x3F]);
		out.append_char(BASE64_CHARS[(triple >> 12) & 0x3F]);
		out.append_char(i + 1 < data.len ? BASE64_CHARS[(triple >> 6) & 0x3F] : '=');
		out.append_char(i + 2 < data.len ? BASE64_CHARS[triple & 0x3F] : '=');
		i += 3;
	}
	String s = out.str_view();
	// Deliberately leak out's buffer: the returned String aliases it. tmem is
	// region-based, so nothing needs freeing. Mirrors ws_handshake_response /
	// build_response lifetime model.
	return s;
}

// ---------------------------------------------------------------------------
// SHA-1 (RFC 3174)
// ---------------------------------------------------------------------------

fn int rotl(int x, int n) { if (n == 0) return x; return (x << n) | ((x >> (32 - n)) & ((1 << n) - 1)); }

fn int[] sha1(char[] data)
{
	int h0 = 0x67452301;
	int h1 = (int)0xEFCDAB89;
	int h2 = (int)0x98BADCFE;
	int h3 = (int)0x10325476;
	int h4 = (int)0xC3D2E1F0;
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

	usz num_blocks = (usz)(msg.len() / 64);
	char[] blocks = msg.str_view();
	msg.free();

	int[80] w;
	for (usz blk = 0; blk < num_blocks; blk++)
	{
		char[] chunk = blocks[blk * 64 .. (blk + 1) * 64 - 1];
		for (usz t = 0; t < 16; t++)
		{
			w[t] = ((int)(char)chunk[t * 4] << 24) |
			       ((int)(char)chunk[t * 4 + 1] << 16) |
			       ((int)(char)chunk[t * 4 + 2] << 8) |
			        (int)(char)chunk[t * 4 + 3];
		}
		for (usz t = 16; t < 80; t++)
		{
			w[t] = rotl(w[t - 3] ^ w[t - 8] ^ w[t - 14] ^ w[t - 16], 1);
		}

		int a = h0;
		int b = h1;
		int c = h2;
		int d = h3;
		int e = h4;
		for (usz t = 0; t < 80; t++)
		{
			int f;
			int k;
			if (t < 20) { f = (b & c) | ((~b) & d); k = 0x5A827999; }
			else if (t < 40) { f = b ^ c ^ d; k = 0x6ED9EBA1; }
			else if (t < 60) { f = (b & c) | (b & d) | (c & d); k = (int)0x8F1BBCDC; }
			else { f = b ^ c ^ d; k = (int)0xCA62C1D6; }

			int temp = rotl(a, 5) + f + e + k + w[t];
			e = d; d = c; c = rotl(b, 30); b = a; a = temp;
		}
		h0 += a; h1 += b; h2 += c; h3 += d; h4 += e;
	}

	int[] result = { h0, h1, h2, h3, h4 };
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
	int[] digest = sha1((char[])s.ptr[:s.len]);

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
	return base64_encode(dba);
}

// Build the HTTP 101 Switching Protocols response for a WebSocket upgrade.
// Note: the returned char[] aliases the local DString's buffer, which is not
// freed here (tcp::write copies the data before the buffer can be reclaimed).
// This mirrors the build_response() lifetime model.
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
	return (char[])s.ptr[:s.len];
}

// ---------------------------------------------------------------------------
// Framing (RFC 6455 §5)
// ---------------------------------------------------------------------------

constset WsFrameOpcode : {
	CONTINUATION = 0,
	TEXT = 1,
	BINARY = 2,
	CLOSE = 8,
	PING = 9,
	PONG = 10,
}

struct WsFrame {
	int opcode;
	bool fin;
	bool masked;
	char[] payload;
}

// Encode a server-to-client frame (server frames are not masked).
fn char[] ws_encode_frame(int opcode, char[] payload, bool fin)
{
	DString out;
	out.tinit();

	int b1 = opcode;
	if (fin) { b1 = b1 | 0x80; }
	out.append_char((char)b1);

	usz len = payload.len;
	int b2 = 0; // server -> client: not masked
	if (len <= 125)
	{
		b2 = b2 | (int)len;
		out.append_char((char)b2);
		out.append(payload);
	}
	else if (len <= 0xFFFF)
	{
		b2 = b2 | 126;
		out.append_char((char)b2);
		out.append_char((char)((len >> 8) & 0xFF));
		out.append_char((char)(len & 0xFF));
		out.append(payload);
	}
	else
	{
		b2 = b2 | 127;
		out.append_char((char)b2);
		for (int j = 7; j >= 0; j--)
		{
			out.append_char((char)((len >> (j * 8)) & 0xFF));
		}
		out.append(payload);
	}

	String s = out.str_view();
	return (char[])s.ptr[:s.len];
}

fn char[] ws_text_frame(String text, bool fin)
{
	char[] payload = (char[])text.ptr[:text.len];
	return ws_encode_frame(1, payload, fin);
}

fn char[] ws_close_frame(int code, char[] reason)
{
	DString out;
	out.tinit();
	out.append_char((char)((code >> 8) & 0xFF));
	out.append_char((char)(code & 0xFF));
	out.append(reason);
	char[] payload = out.str_view();
	return ws_encode_frame(8, payload, true);
}

// Decode a single client-to-server frame (masked). Returns null if more data needed.
// *consumed is set to the number of input bytes consumed when a frame is returned.
fn WsFrame ws_decode_frame(char[] data, usz* consumed, int* out_ok)
{
	*out_ok = 0;

	if (data.len < 2) { return (WsFrame){}; }

	int b1 = (int)data[0];
	int b2 = (int)data[1];
	bool fin = (b1 & 0x80) != 0;
	int opcode = b1 & 0x0F;
	bool masked = (b2 & 0x80) != 0;
	usz len = (usz)(b2 & 0x7F);

	usz offset = 2;
	if (len == 126)
	{
		if (data.len < 8) { return (WsFrame){}; }
		len = ((usz)data[2] << 8) | (usz)data[3];
		offset = 4;
	}
	else if (len == 127)
	{
		if (data.len < 14) { return (WsFrame){}; }
		len = 0;
		for (usz j = 2; j <= 9; j++) { len = (len << 8) | (usz)data[j]; }
		offset = 10;
	}

	char[4] mask = { 0, 0, 0, 0 };
	if (masked)
	{
		if (data.len < offset + 4) { return (WsFrame){}; }
		mask[0] = data[offset]; mask[1] = data[offset + 1];
		mask[2] = data[offset + 2]; mask[3] = data[offset + 3];
		offset = offset + 4;
	}

	if (data.len < offset + len) { return (WsFrame){}; }

	char[] payload = mem::new_array(char, (long)len);
	for (usz j = 0; j < len; j++)
	{
		payload[j] = data[offset + j];
		if (masked) { payload[j] = payload[j] ^ mask[j % 4]; }
	}

	*consumed = offset + len;
	*out_ok = 1;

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
	return http::is_upgrade(&((*req).headers));
}

// Perform the WebSocket upgrade handshake: write the 101 response to the client.
// Returns the accept key used (empty string on bad handshake).
fn String ws_do_handshake(tcp::TcpConnection* client, types::Request* req)
{
	if (!types::HeaderMap.has_key(&((*req).headers), "sec-websocket-key")) { return ""; }
	String key = types::HeaderMap.get(&((*req).headers), "sec-websocket-key")!!;
	String accept_key = ws_accept_key(key);
	char[] resp = ws_handshake_response(accept_key);
	client.write(resp, null, null)!!;
	return accept_key;
}
