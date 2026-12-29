#!/usr/bin/env bash
# run_autobahn.sh - Build a cono server + the Autobahn-style client, then run
# the client against the live server to check RFC 6455 / Autobahn conformance.
#
# Prerequisites (glibc Linux host where c3c builds):
#   1. c3c built from source (see README "Build order")
#   2. c3co + c3io vendor deps built (vendor/c3co, vendor/c3io)
#
# Usage:
#   cd /code/cono
#   ./test/run_autobahn.sh [ws://127.0.0.1:3000/ws]
#
# Exit code is the number of failed conformance cases (0 = all pass).

set -euo pipefail

C3C="${C3C:-/home/sb/opt/c3c/build/c3c}"
CONO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SERVER_URL="${1:-ws://127.0.0.1:3000/ws}"

if [ ! -x "$C3C" ]; then
    echo "ERROR: c3c not found at $C3C"
    echo "Set C3C env var or build c3c from source first."
    exit 1
fi

cd "$CONO_DIR"

echo "==> c3c: $($C3C --version 2>/dev/null | head -1)"
echo "==> Building cono library + autobahn client + echo server"
"$C3C" build                          || { echo "ERROR: lib build failed"; exit 1; }
"$C3C" build autobahn-client          || { echo "ERROR: autobahn-client build failed"; exit 1; }
"$C3C" build websocket-echo           || { echo "ERROR: websocket-echo build failed"; exit 1; }

# Start a cono WebSocket echo server on :3000 in the background.
./build/websocket-echo > /tmp/cono-ws-server.log 2>&1 &
SERVER_PID=$!

cleanup() {
    kill "$SERVER_PID" 2>/dev/null || true
    wait "$SERVER_PID" 2>/dev/null || true
}
trap cleanup EXIT

# Wait for the server to accept connections.
for i in $(seq 1 30); do
    if curl -s -o /dev/null -m 1 --connect-timeout 1 \
        -H "Upgrade: websocket" -H "Connection: Upgrade" \
        -H "Sec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==" \
        -H "Sec-WebSocket-Version: 13" \
        "$SERVER_URL" >/dev/null 2>&1; then
        break
    fi
    sleep 0.2
done

echo ""
echo "==> Running Autobahn-style conformance client against $SERVER_URL"
echo ""
set +e
./build/autobahn-client "$SERVER_URL"
CLIENT_EXIT=$?
set -e

echo ""
if [ "$CLIENT_EXIT" -eq 0 ]; then
    echo "==> Autobahn-style conformance: ALL CASES PASSED"
else
    echo "==> Autobahn-style conformance: FAILED (exit $CLIENT_EXIT)"
fi
echo ""
echo "=== server log ==="
cat /tmp/cono-ws-server.log 2>/dev/null || true

exit "$CLIENT_EXIT"
