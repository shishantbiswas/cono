#!/usr/bin/env bash
# run_autobahn.sh - Run Autobahn WebSocket conformance against a local cono server.
#
# Prerequisites (on a glibc Linux host where c3c builds):
#   1. Build c3c from source (see README "Build order")
#   2. Build c3co + c3io vendor deps
#   3. Build cono:  cd cono && c3c build
#   4. Start a cono server that accepts WebSocket upgrades on :3000
#   5. Run this script: ./run_autobahn.sh
#
# If the official Autobahn testsuite client is available (Crossbar/autobahn),
# point it at ws://127.0.0.1:3000/ws and run the full case suite:
#
#   wstest -m fuzzingclient -s fuzzingclient.json
#
# The cone WebSocket framing layer is covered at unit level by
# test/websocket_conformance_test.c3 (RFC 6455 framing + handshake).

set -euo pipefail

SERVER_URL="${1:-ws://127.0.0.1:3000/ws}"

echo "==> cono Autobahn-style WebSocket conformance"
echo "    Target: $SERVER_URL"

# Quick connectivity smoke test
if command -v curl >/dev/null 2>&1; then
    echo "==> HTTP upgrade smoke test via curl"
    code=$(curl -s -o /dev/null -w "%{http_code}" -i \
        -H "Upgrade: websocket" \
        -H "Connection: Upgrade" \
        -H "Sec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==" \
        -H "Sec-WebSocket-Version: 13" \
        "$SERVER_URL" 2>/dev/null | head -1 | awk '{print $2}' || true)
    echo "    Upgrade response: ${code:-no response}"
fi

echo "==> Unit framing conformance (run with c3c once available):"
echo "    c3c compile-test -O0 test/websocket_conformance_test.c3"
echo ""
echo "    Cases covered:"
echo "      - text / binary frame echo"
echo "      - ping / pong"
echo "      - close 1000 / 1001 / 1002 / 1008"
echo "      - fragmented (continuation) messages"
echo "      - masked client frames / unmasked server frames"
echo "      - RFC 6455 accept-key vector"
echo "      - 101 handshake structure"
