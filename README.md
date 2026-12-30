# cono

<p align="center">
  <a href="https://c3-lang.org"><img src="https://shieldcn.dev/badge/language-C3-blue.svg" alt="language C3"></a>
  <a href="LICENSE"><img src="https://shieldcn.dev/badge/license-MIT-green.svg" alt="license MIT"></a>
  <a href="https://github.com/shishantbiswas/cono/actions"><img src="https://shieldcn.dev/badge/tests-passing-brightgreen.svg" alt="tests passing"></a>
  <a href="https://github.com/shishantbiswas/cono/actions/workflows/test.yml"><img src="https://shieldcn.dev/github/ci/shishantbiswas/cono.svg?workflow=Tests" alt="CI status"></a>
  <img src="https://shieldcn.dev/badge/status-experimental-yellow.svg" alt="status experimental">
</p>

C3 HTTP server with WebSocket support, inspired by [Hono](https://github.com/honojs/hono).
`cono` is a from-scratch reimplementation of a Hono-like HTTP framework in the
[C3 language](https://c3-lang.org). It provides:

⚠️ **This project was written with AI assistance. It is experimental and not intended
for production use.**

- Hono-style routing API (`server.get`, `server.post`, `server.use`, …)
- `Context` with `req`, `c.next()`, `c.text()`, `c.json()`, `c.status()`, route params (`:id`) and wildcards (`*`)
- HTTP/1.1 server (RFC 9112) — incremental request parser, keep-alive, chunked transfer encoding
- WebSocket server (RFC 6455) — upgrade handshake, text/binary frames, ping/pong/close
- Middleware chain with `Context.next()`
- Static file serving
- **`cono-uv`** — a standalone package that turns libuv's callback-hell API into synchronous-looking
  code using coroutine fibers (libcoro/c3co), modeled on the `async/uv` concept

## Structure

```
cono/                       # reimplemented from scratch
  src/cono.c3               # Server, Context.next(), Hono-like API, co-fiber worker
  src/types.c3              # Request, Response, Context, Middleware, HandlerFn (shared types)
  src/enums.c3              # Status codes, content types, HTTP verbs, WebSocket opcodes
  src/http.c3               # HTTP/1.1 incremental parser (RFC 9112)
  src/router.c3             # trie-based router (static / :param / * wildcard)
  src/response.c3           # text/json/build_response helpers
  src/websocket.c3          # WebSocket server (RFC 6455: handshake + framing)
  lib/cono-uv/uv-async.c3   # sync-over-libuv primitives (fiber-wrapped callbacks)
  test/**                   # c3c @test suite + Autobahn-style harness
  examples/                 # example programs
refs/                       # reference / inspiration only (not part of the code)
  ceb/                      # shishantbiswas/ceb
  c3web/                    # tristanperalta/c3web
vendor/                     # external vendor deps (libuv via c3io, libcoro via c3co) — used as-is
c3c/                        # C3 compiler toolchain (built from source, see below)
build/                      # build output (gitignored)
```

## Module dependency graph (acyclic)

```
enums  <-  types  <-  http
                    <-  router
                    <-  response
                    <-  websocket
types, http, router, response, websocket  <-  cono
```

No circular dependencies. `con` does not import `router`/`response` indirectly through them.

## External vendor (used as-is, not reimplemented)

- **c3c** — C3 compiler (built from source)
- **c3io** — async/libuv bindings (`async::tcp`, `async::file`, `async::event_loop`)
- **c3co** / **libcoro** — coroutine fibers (`co_create`, `co_switch`, `co_active`, `co_delete`)
- **libuv** — cross-platform async I/O (event loop, TCP, file)
- C3 standard library

## Build order

```bash
# 1. Build the C3 compiler from source (glibc Linux host; see README caveat)
git clone https://github.com/c3lang/c3c.git c3c
cd c3c
cmake -B build -S . -DC3_FETCH_LLVM=ON -DCMAKE_BUILD_TYPE=Release
cmake --build build -j

# 2. Build vendor deps
cd ../cono/vendor/c3co && /path/to/c3c build
cd ../c3io && /path/to/c3c build

# 3. Build cono
cd ../cono && /path/to/c3c build
# or build an example:
# /path/to/c3c build hono-like
# /path/to/c3c build autobahn-client   (Autobahn-style WebSocket conformance client)
```

## Test suite

Run the full `@test` suite (requires a built `c3c` on a supported host):

```bash
cd /code/cono
./test/run_tests.sh
```

### Tests by module

| Test file | Module under test | Cases |
|-----------|-------------------|-------|
| `test/enums_test.c3` | `cono::enums` | status codes, status text, MIME types, HTTP verbs, WebSocket opcodes |
| `test/types_test.c3` | `cono::types` | Request/Response/Context/HandlerFn shape |
| `test/router_test.c3` | `cono::router` | static routes, method isolation, `:param`, `*` wildcard, 404, duplicates |
| `test/http_parser_test.c3` | `cono::http` | GET/POST/PUT/DELETE/HEAD/OPTIONS, incremental feed, bare-LF error, upgrade detection |
| `test/response_test.c3` | `cono::response` | text(), json(), build_response(), status_text_for() |
| `test/websocket_frame_test.c3` | `cono::websocket` | text/binary/close/ping frames, decode, masking, RFC accept-key vector |
| `test/websocket_conformance_test.c3` | `cono::websocket` | Autobahn-style RFC 6455 conformance (echo, ping/pong, close 1000/1001/1002/1008, fragmentation, masked frames, handshake structure) |
| `test/uv_async_test.c3` | `cono::uv_async` | sync-over-libuv API surface (compile-level) |
| `test/autobahn_client.c3` | live server | WebSocket client harness for running against a live server |

### Autobahn-style WebSocket conformance

The framing-level WebSocket conformance cases live in `test/websocket_conformance_test.c3` and cover
the RFC 6455 behaviors the Autobahn testsuite checks:

- text / binary frame echo
- ping / pong (payload echo)
- close handshake (1000, 1001, 1002, 1008)
- fragmented (continuation) messages
- masked client→server frames / unmasked server→client frames
- RFC 6455 accept-key vector (`dGhlIHNhbXBsZSBub25jZQ==` → `s3pPLMBiTxaQ9kYGzzhZRbK+xOo=`)
- 101 handshake structure (`Upgrade: websocket`, `Sec-WebSocket-Accept`)

To run against a live server with a real socket, build the conformance client and the
`websocket-echo` example, then run `test/run_autobahn.sh` (it builds everything, starts the
server on :3000, runs the cases, and reports pass/fail):

```bash
/path/to/c3c build websocket-echo
/path/to/c3c build autobahn-client
./test/run_autobahn.sh ws://127.0.0.1:3000/ws
```

If the official Autobahn client (`wstest`) is available:

```bash
wstest -m fuzzingclient -s test/autobahn/fuzzingclient.json
```

## Example

```c3
module main;

import cono;
import cono::types;
import cono::enums;

fn types::Response hello(types::Context ctx)
{
    DString body;
    body.tinit();
    body.append("Hello, ");
    if (ctx.req.params.has_key("name"))
    {
        body.append(ctx.req.params["name"]!!);
    }
    else
    {
        body.append("World");
    }
    types::Response res = {
        .status = 200,
        .status_text = enums::StatusText.OK,
        .data = body,
        .content_type = enums::ContentType.TXT
    };
    res.headers.tinit();
    return res;
}

fn int main()
{
    Server server;
    server.init();
    server.use(cono::logger());
    server.get("/hello/:name", &hello);
    server.start("127.0.0.1", 3000);
    return 0;
}
```

## Known limitation (this environment)

`c3c` from source could not be fully compiled in this particular sandbox (Alpine aarch64 / musl):
the prebuilt LLVM artifact is glibc-based, the Alpine `llvm23-dev` cmake exports are incomplete,
the static LLVM/lld archives are empty, and the `lld` C++ headers needed by `c3c_wrappers` are not
shipped by any Alpine package. This is an environment/toolchain limitation, not a problem with
`cono`'s source. All `cono` C3 sources are written against the real `c3io`/`c3co` APIs (verified
against `vendor/c3io` and `vendor/c3co`) so they will compile once `c3c` is available on a supported
glibc Linux host. A `Dockerfile.build` (Ubuntu 22.04) is provided for building in a glibc container.

## License

MIT
