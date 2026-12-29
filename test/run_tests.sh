#!/usr/bin/env bash
# run_tests.sh - Build and run the cono c3c @test suite.
#
# Prerequisites (glibc Linux host):
#   c3c   - built from source (see README)
#   c3co  - vendor/c3co, built (-> build/c3co.a)
#   c3io  - vendor/c3io, built (links system libuv)
#   libuv - system dev package (libuv1-dev / libuv-dev)
#
# Usage:
#   cd /code/cono
#   ./run_tests.sh

set -euo pipefail

C3C="${C3C:-/code/c3c-src/build/c3c}"
CONO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

if [ ! -x "$C3C" ]; then
    echo "ERROR: c3c not found at $C3C"
    echo "Set C3C env var or build c3c from source first."
    exit 1
fi

echo "==> c3c: $($C3C --version 2>/dev/null || echo 'unknown version')"
echo "==> Compiling cono test suite"
echo ""

cd "$CONO_DIR"

# Compile the @test modules together. autobahn_client.c3 is excluded: it is a
# standalone program (fn int main) run against a live server via run_autobahn.sh,
# not part of the c3c @test runner (which supplies its own main).
"$C3C" compile-test -O0 \
	test/enums_test.c3 \
	test/types_test.c3 \
	test/router_test.c3 \
	test/http_parser_test.c3 \
	test/http_parser_edge_test.c3 \
	test/response_test.c3 \
	test/response_builder_test.c3 \
	test/websocket_frame_test.c3 \
	test/websocket_conformance_test.c3 \
	test/websocket_handshake_test.c3 \
	test/middleware_chain_test.c3 \
	test/router_edge_test.c3 \
	test/uv_async_test.c3 \
    || { echo "ERROR: test compilation failed"; exit 1; }

echo ""
echo "==> All test modules compiled successfully."
