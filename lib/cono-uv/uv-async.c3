module cono::uv_async;

/**
 * cono::uv_async - sync-over-libuv primitives.
 *
 * Turns libuv's callback-hell API into synchronous-looking code using
 * coroutine fibers (libcoro / c3co), the same concept used in ceb's
 * src/ceb.c3 (read_async/write_async) and src/utils/utils.c3 (read_file).
 *
 * Pattern:
 *   1. Call the libuv/c3io async function, passing a callback.
 *   2. co::co_switch(loop_fiber)  -- suspend the worker fiber, run the loop.
 *   3. The libuv callback runs on the loop fiber, stores the result,
 *      then co::co_switch(worker_fiber) to resume the worker.
 *   4. The worker continues linearly with the result.
 *
 * This is the "callback hell -> normal synchronous code" idea, packaged
 * as a reusable module (analogous to async/uv).
 */

import async::tcp;
import async::file;
import async::event_loop;
import uv;
import co;

struct UvCtx {
	co::CoThread* loop_fiber;   // the event-loop fiber
	co::CoThread* worker_fiber; // the fiber running user code (suspended/resumed)
}

// ---------------------------------------------------------------------------
// TCP read
// ---------------------------------------------------------------------------

struct ReadState {
	tcp::TcpConnection* client;
	char** result;
	int* status;
	co::CoThread* worker_fiber;
}

fn char[] uv_on_alloc(tcp::TcpConnection* conn, usz suggested_size, void* user_data)
{
	return (char[])mem::new_array(char, (long)suggested_size);
}

fn void uv_on_read_async(tcp::TcpConnection* client, char[] data, void* user_data)
{
	ReadState* st = (ReadState*)user_data;
	client.stop_read()!!;
	*st.result = data;
	*st.status = data.len >= 0 ? 0 : -1;
	co::co_switch(st.worker_fiber);
}

fn char[] uv_read_sync(tcp::TcpConnection* client, UvCtx* ctx)
{
	char[] result = (char[]){};
	int status = 0;
	ReadState st = { .client = client, .result = (char**)&result, .status = &status, .worker_fiber = ctx.worker_fiber };
	client.start_read(&uv_on_alloc, &uv_on_read_async, &st)!!;
	co::co_switch(ctx.loop_fiber);
	return result;
}

// ---------------------------------------------------------------------------
// TCP write
// ---------------------------------------------------------------------------

struct WriteState {
	tcp::TcpConnection* client;
	int* status;
	co::CoThread* worker_fiber;
}

fn void uv_on_write_async(tcp::TcpConnection* client, int status, void* user_data)
{
	WriteState* st = (WriteState*)user_data;
	*st.status = status;
	co::co_switch(st.worker_fiber);
}

fn void uv_write_sync(tcp::TcpConnection* client, char[] data, UvCtx* ctx)
{
	int status = 0;
	WriteState st = { .client = client, .status = &status, .worker_fiber = ctx.worker_fiber };
	client.write(data, &uv_on_write_async, &st)!!;
	co::co_switch(ctx.loop_fiber);
}

// ---------------------------------------------------------------------------
// File operations (async::file)
// ---------------------------------------------------------------------------

struct FileOpenState {
	FileHandle** result;
	int* status;
	co::CoThread* worker_fiber;
}

fn void uv_on_file_open(FileHandle* file, int status, void* user_data)
{
	FileOpenState* st = (FileOpenState*)user_data;
	*st.result = file;
	*st.status = status;
	co::co_switch(st.worker_fiber);
}

fn FileHandle* uv_file_open(event_loop::EventLoop* loop, char[] path, int flags, int mode, UvCtx* ctx)
{
	FileHandle* result = null;
	int status = 0;
	FileOpenState st = { .result = &result, .status = &status, .worker_fiber = ctx.worker_fiber };
	async::file::open(loop, (String)path, flags, mode, &uv_on_file_open, &st);
	co::co_switch(ctx.loop_fiber);
	return result;
}

struct FileStatState {
	uv::FileStat** result;
	int* status;
	co::CoThread* worker_fiber;
}

fn void uv_on_file_stat(uv::FileStat* stat, int status, void* user_data)
{
	FileStatState* st = (FileStatState*)user_data;
	*st.result = stat;
	*st.status = status;
	co::co_switch(st.worker_fiber);
}

fn uv::FileStat* uv_file_stat(event_loop::EventLoop* loop, char[] path, UvCtx* ctx)
{
	uv::FileStat* result = null;
	int status = 0;
	FileStatState st = { .result = &result, .status = &status, .worker_fiber = ctx.worker_fiber };
	async::file::stat(loop, (String)path, &uv_on_file_stat, &st);
	co::co_switch(ctx.loop_fiber);
	return result;
}

struct FileReadState {
	FileHandle* file;
	char** result;
	int* status;
	long offset;
	long length;
	co::CoThread* worker_fiber;
}

fn void uv_on_file_read(char[] data, int status, void* user_data)
{
	FileReadState* st = (FileReadState*)user_data;
	*st.result = data;
	*st.status = status;
	co::co_switch(st.worker_fiber);
}

fn char[] uv_file_read(FileHandle* file, long offset, long length, UvCtx* ctx)
{
	char[] result = (char[]){};
	int status = 0;
	FileReadState st = { .file = file, .result = (char**)&result, .status = &status, .offset = offset, .length = length, .worker_fiber = ctx.worker_fiber };
	file.read(offset, (usz)length, &uv_on_file_read, &st);
	co::co_switch(ctx.loop_fiber);
	return result;
}
