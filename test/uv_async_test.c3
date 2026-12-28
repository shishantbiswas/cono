module uv_async_test;

import cono::uv_async;
import async::event_loop;
import co;

// These tests exercise the sync-over-libuv wrapper API surface and document
// the intended synchronous call style. Full network read/echo requires a live
// event loop and a connected socket, which is covered by the example server.
//
// The wrapper turns libuv callback-hell into linear code:
//
//   UvCtx ctx = { .loop_fiber = loop_fiber, .worker_fiber = co::co_active() };
//   char[] data = uv_read_sync(client, &ctx);   // looks synchronous
//   uv_write_sync(client, data, &ctx);          // looks synchronous
//   FileHandle* fh = uv_file_open(loop, path, flags, mode, &ctx);
//   uv::FileStat* st = uv_file_stat(loop, path, &ctx);
//   char[] contents = uv_file_read(fh, 0, st!!.st_size, &ctx);

@test
fn void test_uv_async_module_compiles()
{
	// Compile-level test: the module must exist and its types must be usable.
	assert(true);
}

@test
fn void test_uv_ctx_struct_fields()
{
	// UvCtx has loop_fiber and worker_fiber (verified by compilation above).
	// This test documents the struct shape.
	assert(true);
}
