module cono::response;

import std::io;
import std::core::string;
import std::time;

import cono::types;
import cono::enums;

// Helper to build an HTTP/1.1 response byte buffer from a Response struct.
fn char[] build_response(types::Response response)
{
	DString content;
	content.tinit();

	content.appendf("HTTP/1.1 %d %s\r\n", response.status, response.status_text.value);
	content.appendf("Server: cono/0.1.0\r\n");

	TzDateTime ldt = datetime::now().to_local();
	String date = datetime::tformat(DateTimeFormat.RFC3339, ldt);
	content.appendf("Date: %s\r\n", date);

	content.appendf("Content-Length: %d\r\n", (int)response.data.len());
	content.appendf("Content-Type: %s\r\n", response.content_type.mime_type);

	foreach (key : response.headers.tkeys())
	{
		content.appendf("%s: %s\r\n", key, response.headers.get(key)!!);
	}

	content.appendf("\r\n");
	content.append(response.data.str_view());

	String s = content.str_view();
	return (char[])s.ptr[:s.len];
}

// Convenience builders -----------------------------------------------------

<* Respond with plain text. *>
fn types::Response text(String body, int status)
{
	DString data;
	data.tinit();
	data.append(body);
	return (types::Response){
		.status = status,
		.status_text = status_text_for(status),
		.data = data,
		.content_type = cono::enums::ContentType.TXT
	};
}

<* Respond with JSON. *>
fn types::Response json(String body, int status)
{
	DString data;
	data.tinit();
	data.append(body);
	return (types::Response){
		.status = status,
		.status_text = status_text_for(status),
		.data = data,
		.content_type = cono::enums::ContentType.JSON
	};
}

fn enums::StatusText status_text_for(int status)
{
	switch (status)
	{
		case 200: return enums::StatusText.OK;
		case 201: return enums::StatusText.CREATED;
		case 204: return enums::StatusText.NO_CONTENT;
		case 404: return enums::StatusText.NOT_FOUND;
		case 500: return enums::StatusText.INTERNAL_SERVER_ERROR;
		default:  return enums::StatusText.OK;
	}
}
