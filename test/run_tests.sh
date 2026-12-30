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

# Run the @test suite using project mode so project.json's sources and
# dependency-search-paths resolve cono::enums, cono::http,
# async::event_loop, co, etc. autobahn_client.c3 lives at repo root (not in
# test-sources), so it's excluded — it's run against a live server via
# run_autobahn.sh since it has its own fn int main.
"$C3C" test \
    || { echo "ERROR: test compilation failed"; exit 1; }

echo ""
echo "==> All test modules compiled successfully."
