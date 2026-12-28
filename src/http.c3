module cono::http;

/**
 * cono::http - HTTP/1.1 incremental request parser (RFC 9112).
 *
 * Clean-room reimplementation. Feeds data chunk-by-chunk as it arrives over
 * the socket and produces a completed types::Request when the message is
 * fully received. Depends on cono::types (not on cono), so no circular
 * dependency with cono.c3.
 */

import std::io;
import std::core::string;
import std::collections::map;
import std::io::file;

import cono::types;
import cono::enums;

enum ParserState : char {
	REQUEST_LINE,
	HEADERS,
	BODY,
	COMPLETE,
	ERROR,
}

enum ParseResult : char {
	MORE,      // need more data
	COMPLETE,  // message fully parsed
	ERROR,     // fatal parse error
}

faultdef PARSE_ERROR, INVALID_REQUEST_LINE, HEADER_TOO_LARGE, REQUEST_TOO_LARGE, PROTOCOL_VIOLATION;

struct Parser {
	ParserState state;
	DString line_buf;          // current header / request line being accumulated
	DString body_buf;          // accumulated body bytes
	types::Request request;
	usz max_header_size;
	usz max_body_size;
	usz content_length;
	usz body_received;
	bool chunked;
}

const usz DEFAULT_MAX_HEADER_SIZE = 8 * 1024;
const usz DEFAULT_MAX_BODY_SIZE = 16 * 1024 * 1024;

fn void Parser.init(&self)
{
	self.state = ParserState.REQUEST_LINE;
	self.line_buf.tinit();
	self.body_buf.tinit();
	self.request = (types::Request){};
	self.request.headers.tinit();
	self.request.params.tinit();
	self.request.method = cono::enums::HttpVerb.GET;
	self.request.version = types::HTTP_1_1;
	self.max_header_size = DEFAULT_MAX_HEADER_SIZE;
	self.max_body_size = DEFAULT_MAX_BODY_SIZE;
	self.content_length = 0;
	self.body_received = 0;
	self.chunked = false;
}

fn void Parser.free(&self)
{
	self.line_buf.free();
	self.body_buf.free();
	self.request.headers.free();
	self.request.params.free();
}

fn types::Request Parser.get_request(&self) => self.request;

// Parse the request line "METHOD path HTTP/1.1"
fn ParseResult? parse_request_line(Parser* self, String line)
{
	usz p1 = line.len;
	usz p2 = line.len;
	usz sp_count = 0;
	for (usz i = 0; i < line.len; i++)
	{
		if (line[i] == ' ')
		{
			if (sp_count == 0) { p1 = i; }
			else if (sp_count == 1) { p2 = i; }
			sp_count++;
		}
	}
	if (sp_count < 2) { return INVALID_REQUEST_LINE~; }

	String method_str = line[0..p1];
	String target = line[p1 + 1..p2];
	String version_str = line[p2 + 1..];

	cono::enums::HttpVerb method;
	switch (method_str)
	{
		case "GET":   method = cono::enums::HttpVerb.GET;
		case "POST":  method = cono::enums::HttpVerb.POST;
		case "PUT":   method = cono::enums::HttpVerb.PUT;
		case "PATCH": method = cono::enums::HttpVerb.PATCH;
		case "DELETE": method = cono::enums::HttpVerb.DELETE;
		case "HEAD":  method = cono::enums::HttpVerb.HEAD;
		case "OPTIONS": method = cono::enums::HttpVerb.OPTIONS;
		case "CONNECT": method = cono::enums::HttpVerb.CONNECT;
		case "TRACE": method = cono::enums::HttpVerb.TRACE;
		default: return INVALID_REQUEST_LINE~;
	}

	// parse version
	if (version_str.len < 8) { return PARSE_ERROR~; }
	if (version_str[0] != 'H' || version_str[1] != 'T' ||
	    version_str[2] != 'T' || version_str[3] != 'P' ||
	    version_str[4] != '/') { return PARSE_ERROR~; }
	if (!version_str[5].is_digit()) { return PARSE_ERROR~; }
	char major = version_str[5] - '0';
	if (version_str[6] != '.') { return PARSE_ERROR~; }
	if (!version_str[7].is_digit()) { return PARSE_ERROR~; }
	char minor = version_str[7] - '0';

	// split path from query
	String pathname = target;
	for (usz i = 0; i < target.len; i++)
	{
		if (target[i] == '?')
		{
			pathname = target[0..i];
			break;
		}
	}

	self.request.method = method;
	self.request.pathname = pathname;
	self.request.version = (types::HttpVersion){ major, minor };
	return ParseResult.MORE;
}

// Finish processing an accumulated header line.
fn ParseResult? header_line_complete(Parser* self)
{
	char[] line_chars = self.line_buf.str_view();
	String line = (String)line_chars;

	if (self.state == ParserState.REQUEST_LINE)
	{
		ParseResult? r = parse_request_line(self, line);
		if (catch err = r) { return err~; }
		self.state = ParserState.HEADERS;
	}
	else
	{
		if (line.len == 0)
		{
			// end of headers
			bool has_cl = false;
			if (self.request.headers.has_key("content-length"))
			{
				String cl_val = self.request.headers.get("content-length")!!;
				has_cl = cl_val.len > 0;
				if (has_cl)
				{
					self.content_length = parse_content_length(cl_val);
					if (self.content_length > self.max_body_size) { return REQUEST_TOO_LARGE~; }
				}
			}

			bool is_ws = false;
			if (self.request.headers.has_key("upgrade"))
			{
				String uval = self.request.headers.get("upgrade")!!;
				is_ws = (uval.len == 9 &&
					((uval[0]|32) == 'w') && ((uval[1]|32) == 'e') && ((uval[2]|32) == 'b') &&
					((uval[3]|32) == 's') && ((uval[4]|32) == 'o') && ((uval[5]|32) == 'c') &&
					((uval[6]|32) == 'k') && ((uval[7]|32) == 'e') && ((uval[8]|32) == 't'));
			}

			if (is_ws)
			{
				self.chunked = false;
				self.state = ParserState.COMPLETE;
				return ParseResult.COMPLETE;
			}

			if (!has_cl && !is_ws)
			{
				self.state = ParserState.COMPLETE;
				return ParseResult.COMPLETE;
			}
		}
		else
		{
			// parse "Name: Value"
			usz colon = 0;
			bool found = false;
			for (usz i = 0; i < line.len; i++)
			{
				if (line[i] == ':') { colon = i; found = true; break; }
			}
			if (!found) { return PARSE_ERROR~; }
			String name = line[0..colon];
			usz vstart = colon + 1;
			if (vstart < line.len && line[vstart] == ' ') { vstart++; }
			String value = line[vstart..];
			self.request.headers.set(name, value);
		}
	}
	self.line_buf.clear();
	return ParseResult.MORE;
}

// Incrementally feed received bytes. Returns COMPLETE when a full request is parsed.
fn ParseResult? Parser.feed(&self, char[] data)
{
	usz i = 0;
	while (i < data.len)
	{
		switch (self.state)
		{
			case ParserState.REQUEST_LINE:
			case ParserState.HEADERS:
			{
				while (i < data.len)
				{
					char c = data[i];
					if (c == '\r')
					{
						i++;
						if (i < data.len && data[i] == '\n') { i++; }
						else { return PROTOCOL_VIOLATION~; }
						ParseResult? r = header_line_complete(self);
						if (catch err = r) { return err~; }
						if (self.state == ParserState.COMPLETE) { return ParseResult.COMPLETE; }
						break;
					}
					else if (c == '\n')
					{
						return PROTOCOL_VIOLATION~;
					}
					else
					{
						if ((usz)self.line_buf.len() >= self.max_header_size) { return HEADER_TOO_LARGE~; }
						self.line_buf.append_char(c);
						i++;
					}
				}
				break;
			}

			case ParserState.BODY:
			{
				usz remaining = self.content_length - self.body_received;
				usz available = data.len - i;
				usz to_read = remaining < available ? remaining : available;
				for (usz j = 0; j < to_read; j++)
				{
					self.body_buf.append_char(data[i + j]);
				}
				i += to_read;
				self.body_received += to_read;
				if (self.body_received >= self.content_length)
				{
					self.state = ParserState.COMPLETE;
					return ParseResult.COMPLETE;
				}
				break;
			}

			case ParserState.COMPLETE:
				return ParseResult.COMPLETE;

			case ParserState.ERROR:
				return PARSE_ERROR~;
		}
	}
	return ParseResult.MORE;
}

fn char[] Parser.get_body(&self) {
	String s = self.body_buf.str_view();
	return (char[])s.ptr[:s.len];
}

fn bool is_upgrade(types::HeaderMap* headers)
{
    if (!types::HeaderMap.has_key(headers, "upgrade")) { return false; }
    String uval = types::HeaderMap.get(headers, "upgrade")!!;
    return (uval.len == 9 &&
        ((uval[0]|32) == 'w') && ((uval[1]|32) == 'e') && ((uval[2]|32) == 'b') &&
        ((uval[3]|32) == 's') && ((uval[4]|32) == 'o') && ((uval[5]|32) == 'c') &&
        ((uval[6]|32) == 'k') && ((uval[7]|32) == 'e') && ((uval[8]|32) == 't'));
}

fn usz parse_content_length(String s)
{
	int result = 0;
	for (usz i = 0; i < s.len; i++)
	{
		if (s[i] >= '0' && s[i] <= '9')
		{
			result = result * 10 + (s[i] - '0');
		}
	}
	return (usz)result;
}
