// Retained prepared-kernel sessions. Only copied packets move through the
// job queues and each worker has exclusive use of its own wtime instance.
import worker_abi;
import sha256 from "../../../pen/pen-goose/src";

struct Chunk { offset: i64, data: u32[..64] }
struct Serial { job: Chunk }
struct Session {
    handle: u64[4] = [0; 4],
    thread: i64[4] = [0; 4],
    count: i64,
    revision: i64 = -1,
    context: u32[>..] = [],
}

thread_fn retained(h: u64, solo: bool) {
    loop {
        let job = if solo { qget<Serial>().job } else { qget<Chunk>() };
        if job.data.len == 0 { return; }
        let result = call(h, "nearest_points", job.data[..]);
        ensure(result.len*2 == job.data.len, "nearest output size");
        var reply = Reply { job.offset, [] };
        reply.results.append(result);
        qput(reply);
    }
}

fn submit(s: const Session&, job: Chunk) {
    if s.count == 1 { qput(Serial { job }); }
    else { qput(job); }
}

fn clear_context(s: Session&) {
    if s.revision < 0 { return; }
    for _ in s.count { submit(s, Chunk { 0, [] }); }
    for i in s.count {
        thread_wait(s.thread[i]);
        let h = s.handle[i];
        let _ = invoke(h, "squid:reset");
        let _ = invoke(h, "squid:kernel_clear:nearest_points");
        let _ = invoke(h, "squid:finish_invocation");
        wtime_aot_drop(h);
    }
    s.revision = -1;
    s.context.clear();
}

fn prepare(s: Session&, state: Observation&, revision: i64, data: const u32[:]) -> bool {
    if revision == s.revision { return s.context[..] == data; }
    clear_context(s);
    for i in s.count {
        let h = open(state, 0);
        s.handle[i] = h;
        let _ = invoke(h, "squid:reset");
        let entry = "squid:kernel_ctx:nearest_points";
        var trap: u8 = 0;
        var result: u64 = 0;
        let status = wtime_aot_call_export(h, entry[0], entry.len, send(h, data), result, trap);
        let _ = invoke(h, "squid:finish_invocation");
        if status != 0 {
            for j in i+1 { wtime_aot_drop(s.handle[j]); }
            ensure(status == 1 && trap == 1, "unexpected failed preparation");
            return false;
        }
    }
    s.revision = revision;
    s.context.append(data);
    for i in s.count { s.thread[i] = thread_spawn(retained, s.handle[i], s.count == 1); }
    return true;
}

fn query(s: const Session&, input: const u32[:], out: u32[>..]&) -> bool {
    if s.revision < 0 || input.len%2 != 0 { return false; }
    let count = (input.len+63)/64;
    for i in count {
        var job = Chunk { i*32, [] };
        job.data.append(input[i*64..min(input.len, (i+1)*64)]);
        submit(s, job);
    }
    out.resize(input.len/2, 0);
    for _ in count {
        let reply = qget<Reply>();
        for x, j in reply.results { out[reply.index+j] = x; }
    }
    return true;
}

fn nearest(points: const f32[:], queries: const f32[:]) -> u32[>..] {
    var output: u32[>..] = [];
    for i in queries.len/2 {
        var best: f32 = 3.4e38;
        var index: f32 = 0.0;
        for j in points.len/2 {
            let dx = points[2*j] - queries[2*i];
            let dz = points[2*j+1] - queries[2*i+1];
            let distance = dx*dx + dz*dz;
            if distance < best { best = distance; index = j; }
        }
        output.push(binary::bits_of_f32(index));
    }
    return output;
}

fn check_restart(state: Observation&) {
    var s = Session { count: 4, .. };
    let context: f32[8] = [0.0,0.0,10.0,0.0,0.0,10.0,10.0,10.0];
    let queries: f32[8] = [1.0,1.0,9.0,1.0,1.0,9.0,9.0,9.0];
    let expected = nearest(context, queries);
    let input = words(queries);
    var out: u32[>..] = [];
    ensure(prepare(s, state, 1, words(context)), "initial context");
    for _ in 20 {
        ensure(query(s, input, out) && out[..] == expected[..], "stable ordered result");
    }
    var changed = context;
    changed[0] = 1.0;
    ensure(!prepare(s, state, 1, words(changed)), "same revision changed must reject");
    clear_context(s);
    ensure(!query(s, input, out), "cleared context must reject run");
    ensure(!prepare(s, state, 2, words([1.0])), "failed context must reject");
    ensure(prepare(s, state, 3, words(context)) && query(s, input, out) && out[..] == expected[..], "restart after failed prepare");
    clear_context(s);
}

fn measure(state: Observation&, points: i64, jobs: i64, rows: u8[>..]&) {
    var context: f32[>..] = [];
    var queries: f32[>..] = [];
    for i in points {
        context.push((i%64)*0.5);
        context.push((i/64)*0.5);
    }
    for job in jobs {
        for i in 32 {
            queries.push(((i*37 + job*11)%300)*0.125);
            queries.push(((i*13 + job*23)%120)*0.125);
        }
    }
    let expected = nearest(context, queries);
    let input = words(queries);
    let data = words(context);
    var one = Session { count: 1, .. };
    var four = Session { count: 4, .. };
    ensure(prepare(one, state, 0, data) && prepare(four, state, 0, data), "benchmark context");
    let direct = open(state, 0);
    var samples: f64[21][3] = [[0.0; 21]; 3];
    for pair in -8..21 {
        for slot in 3 {
            var mode = slot;
            if pair >= 0 && pair%2 == 1 { mode = 2-slot; }
            var out: u32[>..] = [];
            let start = clock_ns();
            if mode == 0 { ensure(query(one, input, out), "one worker"); }
            else if mode == 1 { ensure(query(four, input, out), "four workers"); }
            else {
                var packet: u32[>..] = [];
                packet.push(binary::bits_of_f32(context.len as f32));
                packet.append(data);
                packet.append(input);
                out = call(direct, "fresh", packet);
            }
            let elapsed = clock_ns()-start;
            if pair >= 0 { samples[mode][pair] = elapsed/1000000.0; }
            ensure(out[..] == expected[..], "nearest result mismatch");
        }
    }
    clear_context(one);
    clear_context(four);
    wtime_aot_drop(direct);
    var bytes: u8[>..] = [];
    for v in expected { binary::write_u32le(bytes, v); }
    if rows.len > 0 { rows.append(",\n"); }
    format(rows, "    {\"points\": ", points, ", \"jobs\": ", jobs, ", \"queriesPerJob\": 32, \"medianMs\": [");
    for &times, i in samples {
        sort(times[..]);
        if i > 0 { rows.append(", "); }
        format_flt(rows, times[10], 6);
    }
    rows.append("], \"outputSha256\": \"");
    let digest = sha256_bytes(bytes);
    append_sha256_hex(rows, digest);
    rows.append("\"}");
}

fn main() {
    var state = Observation {};
    check_restart(state);
    var rows: u8[>..] = [];
    for points in [256, 2048] { for jobs in [1, 8, 32] { measure(state, points, jobs, rows); } }
    print("{\n  \"modes\": [\"one warm KernelPool worker, retained prepared context\", \"four warm KernelPool workers, retained prepared context\", \"direct serial, rebuild context once per batch\"],\n  \"rows\": [\n", rows, "\n  ]\n}");
}
