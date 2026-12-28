module main;

// Example 6: WebSocket upgrade server
//
// Demonstrates WebSocket upgrade handling. Any request with
// Upgrade: websocket receives the RFC 6455 101 handshake response.
//
// Build:
//   c3c build examples/websocket_echo.c3
// Run:
//   ./websocket_echo
// Test:
//   curl -i -H "Upgrade: websocket" -H "Connection: Upgrade" \
//     -H "Sec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==" \
//     -H "Sec-WebSocket-Version: 13" http://127.0.0.1:3000/ws

import std::io;
import cono;
import cono::types;
import cono::enums;

fn types::Response ws_handler(types::Context ctx)
{
	// WebSocket upgrades are handled automatically by the server
	// when it detects Upgrade: websocket. This handler is a fallback
	// for non-upgrade requests to the /ws path.
	types::Response res = cono::response::text("WebSocket endpoint. Use a WebSocket client to connect.", 200);
	res.headers.tinit();
	return res;
}

fn int main()
{
	Server server;
	server.init();
	server.use(cono::logger());

	server.get("/ws", &ws_handler);

	io::printfn("WebSocket server starting on http://127.0.0.1:3000");
	io::printfn("  - GET  /ws         -> info page");
	io::printfn("  - WS   /ws         -> RFC 6455 upgrade handshake");
	server.start("127.0.0.1", 3000);
	return 0;
}
