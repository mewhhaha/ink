// Fixed-width copies at the wtime library boundary. Neither the host nor the
// workers retain pointers into a guest across a call or memory growth.
import os;
import binary;

struct Worker { handle: u64 = 0 }
struct Pool { guests: Worker[4] = [Worker {}; 4] }
struct Observation {
    pool: Pool = Pool {},
    events: u32[..32] = [],
    capability: u64 = 0,
    hooks: bool = false,
    stop: bool = false,
    failed: bool = false,
}

extern "./guest.so" {
    fn wtime_aot_abi_version() -> u32;
    fn wtime_aot_new(user: Observation&, host: u64, pages: u64, trap: u8&) -> u64;
    fn wtime_aot_drop(handle: u64);
    fn wtime_aot_call_export(handle: u64, name: const u8&, len: i64, arg: u64, result: u64&, trap: u8&) -> i32;
    fn wtime_aot_mem_data(handle: u64, base: u64&, size: u64&);
    fn wtime_aot_active_mem_data(call: u64, base: u64&, size: u64&);
    fn wtime_aot_active_allocate(call: u64, bytes: u32, result: u32&, trap: u8&) -> i32;
}

extern "libc.so.6" {
    fn copy_in(dst: u32&, src: u64, n: u64) -> u64 = "memcpy";
    fn copy_out(dst: u64, src: const u32&, n: u64) -> u64 = "memcpy";
    fn alarm(seconds: u32) -> u32;
}

fn ensure(ok: bool, label: const u8[:]) {
    if !ok { write_stderr(str("Worker check failed: ", label, "\n")); exit(1); }
}

fn invoke(h: u64, name: const u8[:], arg: u64 = 0, expect_failure: bool = false) -> u64 {
    var result: u64 = 0;
    var trap: u8 = 0;
    let status = wtime_aot_call_export(h, name[0], name.len, arg, result, trap);
    if expect_failure && (status == 1 || status == 2) { return trap; }
    if status != 0 || expect_failure { ensure(false, str(name, " status ", status, " trap ", trap)); }
    return result;
}

fn address(h: u64, ptr: u64, bytes: u64, active: bool) -> u64 {
    var base: u64 = 0;
    var size: u64 = 0;
    if active { wtime_aot_active_mem_data(h, base, size); }
    else { wtime_aot_mem_data(h, base, size); }
    ensure(base != 0 && ptr >= 4 && ptr % 4 == 0 && ptr <= size && bytes <= size-ptr, "invalid guest address");
    return base + ptr;
}

fn send(h: u64, data: const u32[:], active: bool = false) -> u64 {
    let count = data.len as u32;
    let bytes = 4 + 4*(count as u64);
    var ptr: u64 = 0;
    if active {
        var trap: u8 = 0;
        var p: u32 = 0;
        let status = wtime_aot_active_allocate(h, bytes as u32, p, trap);
        if status != 0 { ensure(false, str("callback allocation ", status, " trap ", trap)); }
        ptr = p;
    } else { ptr = invoke(h, "squid:allocate", bytes); }
    let dst = address(h, ptr, bytes, active);
    let _ = copy_out(dst, count, 4);
    if count > 0 { let _ = copy_out(dst+4, data[0], bytes-4); }
    return ptr;
}

fn receive(h: u64, ptr: u64, active: bool = false) -> u32[>..] {
    var count: u32 = 0;
    let _ = copy_in(count, address(h, ptr, 4, active), 4);
    let bytes = 4*(count as u64);
    let src = address(h, ptr, bytes+4, active);
    var data: u32[>..] = [];
    data.resize(count, 0);
    if count > 0 { let _ = copy_in(data[0], src+4, bytes); }
    return data;
}

fn call(h: u64, entry: const u8[:], input: const u32[:]) -> u32[>..] {
    let _ = invoke(h, "squid:reset");
    let output = receive(h, invoke(h, entry, send(h, input)));
    let _ = invoke(h, "squid:finish_invocation");
    return output;
}

// The job and reply own all their lanes. Only the worker handling a given
// shard can enter its library handle while that batch is running.
struct Job { handle: u64, index: i64, name: u8[..32], items: u32[..64] }
struct Reply { index: i64, results: u32[..64] }

thread_fn worker(job: Job) {
    let out = call(job.handle, job.name[..], job.items[..]);
    var reply = Reply { job.index, [] };
    reply.results.append(out);
    qput(reply);
}

fn dispatch(pool: const Pool&, name: const u8[:], input: const u32[:], width: i64) -> u32[>..] {
    ensure(input.len > 0 && input.len % width == 0, "worker item count");
    let count = input.len / width;
    let n = min(count, 4);
    var handles: i64[4] = [0; 4];
    var replies: u32[..64][4] = [[]; 4];
    let _ = alarm(5);
    for i in n {
        var job = Job { pool.guests[i].handle, i, "", [] };
        job.name.append(name);
        job.items.append(input[(count*i/n)*width..(count*(i+1)/n)*width]);
        handles[i] = thread_spawn(worker, job);
    }
    for i in n {
        let reply = qget<Reply>();
        replies[reply.index] = reply.results;
        thread_wait(handles[i]);
    }
    let _ = alarm(0);
    var out: u32[>..] = [];
    for i in n { out.append(replies[i][..]); }
    return out;
}

fn open(state: Observation&, callback: u64) -> u64 {
    var trap: u8 = 0;
    let h = wtime_aot_new(state, callback, 4096, trap);
    ensure(h != 0, "guest instance");
    return h;
}

fn words(values: const f32[:]) -> u32[>..] {
    var out: u32[>..] = [];
    for value in values { out.push(binary::bits_of_f32(value)); }
    return out;
}
