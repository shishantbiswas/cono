module cono::types;

/**
 * cono::types - core HTTP request/response/context types.
 *
 * Central type definitions so that router, response, websocket and cono can
 * all depend on types without importing cono itself (avoiding circular
 * module dependencies). http.c3 depends on types (Parser stores a Request),
 * but types does not depend on http, so there is no cycle.
 */

import std::core::string;
import std::collections::map;

import cono::enums;

struct HttpVersion {
	char major;
	char minor;
}

const HttpVersion HTTP_1_0 = { 1, 0 };
const HttpVersion HTTP_1_1 = { 1, 1 };

struct HeaderField {
	String name;
	String value;
}

struct HeaderMap {
	map::HashMap{String, String} map;
}

fn void HeaderMap.tinit(HeaderMap* self) { self.map.tinit(mem); }
fn void HeaderMap.set(HeaderMap* self, String name, String value) { self.map.set(name, value)!; }
fn bool HeaderMap.has_key(HeaderMap* self, String name) { return self.map.has_key(name); }
fn String? HeaderMap.get(HeaderMap* self, String name) { return self.map.get(name); }
fn String[] HeaderMap.tkeys(HeaderMap* self) { return self.map.tkeys(tmem); }
fn void HeaderMap.free(HeaderMap* self) { self.map.free(); }

struct Request
{
	HttpVersion version;
	HeaderMap headers;
	String pathname;
	String body;
	map::HashMap{String, String} params;
	enums::HttpVerb method;
}

struct Response
{
	int status;
	enums::StatusText status_text;
	DString data;
	map::HashMap{String, String} headers;
	enums::ContentType content_type;
}

struct Context
{
	Request* req;
	void* _server;   // back-reference to cono::Server (opaque here, cast in cono.c3)
	usz _mw_index;
}

alias HandlerFn = fn Response(Context ctx);

struct Middleware
{
	String name;
	HandlerFn procedure;
}
