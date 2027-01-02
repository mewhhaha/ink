import worker_abi;
import math;

extern "libc.so.6" {
    fn dlopen(name: const u8&, mode: i32) -> u64;
    fn dlsym(lib: u64, name: const u8&) -> u64;
    fn dlclose(lib: u64) -> i32;
}
extern "libworker.so" {
    fn init_callback(argc: i32, argv: u64) = "goose_init";
    fn exit_callback() = "goose_exit";
}

fn prepare(state: Observation&, callback: u64, name: const u8[:], context: const f32[:]) {
    let entry = str("squid:kernel_ctx:", name);
    let data = words(context);
    for &w in state.pool.guests {
        w.handle = open(state, callback);
        let _ = invoke(w.handle, "squid:reset");
        let _ = invoke(w.handle, entry, send(w.handle, data));
        let _ = invoke(w.handle, "squid:finish_invocation");
    }
}

fn release(state: Observation&, name: const u8[:]) {
    let entry = str("squid:kernel_clear:", name);
    for &w in state.pool.guests {
        let _ = invoke(w.handle, "squid:reset");
        let _ = invoke(w.handle, entry);
        let _ = invoke(w.handle, "squid:finish_invocation");
        wtime_aot_drop(w.handle);
        w.handle = 0;
    }
}

fn compare_kernel(h: u64, state: Observation&, name: const u8[:], scalar: const u8[:], context: const f32[:], items: const f32[:], width: i64) {
    prepare(state, 0, name, context);
    let parallel = dispatch(state.pool, name, words(items), width);
    release(state, name);
    var reference: f32[>..] = [];
    reference.push(context.len as f32);
    reference.append(context);
    reference.append(items);
    let expected = call(h, scalar, words(reference));
    ensure(parallel.len == expected.len && parallel.len == items.len / width * 4, name);
    for bits, i in parallel {
        let a = binary::f32_of_bits(bits);
        let b = binary::f32_of_bits(expected[i]);
        if !(abs(a-b) <= 0.000001) { ensure(false, str(name, "[", i, "] ", a, " != ", b)); }
    }
}

fn kits(h: u64, state: Observation&) {
    var context: f32[>..] = [];
    var items: f32[>..] = [];
    context.append([42.0, 0.0, -16.0, 8.0, 2.0, 0.04, 3.0, 0.4, 0.25, 14.0]);
    for z in 8 { for x in 8 { items.push(x); items.push(z); } }
    compare_kernel(h, state, "bake_terrain", "scalar_terrain_eval", context, items, 2);
    context.clear();
    items.clear();
    context.append([8.0, 32.0]);
    for i in 32 {
        context.push((i%8) * 1.75 - 6.0);
        context.push(0.0);
        context.push((i/8) * 2.25 - 3.0);
    }
    for i in 48 {
        items.push((i%12) * 0.9 - 5.0);
        items.push(0.0);
        items.push((i/12) * 1.4 - 2.5);
        items.push(3.5);
    }
    compare_kernel(h, state, "steer_crowd", "scalar_crowd_eval", context, items, 4);
    context.clear();
    items.clear();
    context.append([8.0, 8.0, 2.0, -4.0, -4.0]);
    for z in 8 {
        for x in 8 {
            let fx: f32 = x * 0.4;
            let fz: f32 = z * 0.35;
            context.push(sin(fx) * 2.5 + cos(fz) * 1.5);
        }
    }
    for i in 64 {
        items.push(-3.5 + (i%8) as f32 * 1.85);
        items.push(-3.25 + (i/8) as f32 * 1.75);
    }
    compare_kernel(h, state, "sample_heightfield", "scalar_heightfield_eval", context, items, 2);
}

// The callback capability only exists during this synchronous call. The
// active guest may have trapped, so cleanup must run before the next reset.
fn observed(h: u64, state: Observation&, entry: const u8[:], stop: bool, cap: u64) -> u32[>..] {
    let _ = invoke(h, "squid:reset");
    state.events.clear();
    state.stop = stop;
    state.failed = false;
    state.capability = cap;
    let result = invoke(h, entry, cap, stop);
    state.capability = 0;
    ensure(state.failed == stop, "callback failure did not propagate");
    var out: u32[>..] = [];
    if !stop {
        if entry == "invalid_plan" { ensure(result == 0, entry); }
        else { out.append(receive(h, result)); }
    }
    let reclaimed = invoke(h, "squid:finish_invocation");
    if !state.hooks { ensure((reclaimed > 0) == stop, "temporary owner cleanup"); }
    return out;
}

fn hooks(h: u64, state: Observation&) {
    state.hooks = true;
    let trace: u32[20] = [4,5,100,101,206,207,308,309,410,411,414,415,410,411,414,415,512,513,602,603];
    let actual = observed(h, state, "observed_calls", false, 1);
    ensure(actual[..] == words([11.0,1.0,2.0,3.0,4.0,4.0,5.0,6.0])[..], "observed frame");
    ensure(state.events[..] == trace[..], "observation trace");
    let _ = observed(h, state, "observed_calls", true, 2);
    ensure(state.events[..] == trace[..11], "disabled update observation failed");
}

fn client(h: u64, state: Observation&, callback: u64) {
    prepare(state, callback, "nearest_points", [0.0,0.0,2.0,2.0]);
    for i in 8 {
        let reply = observed(h, state, "client", false, 1 + (i as u64));
        ensure(reply[..] == words([0.0,0.0,1.0])[..], "prepared results");
        ensure(state.events.len == 2 && state.events[0] == 2 && state.events[1] == 1, "wave order");
    }
    let _ = observed(h, state, "invalid_plan", false, 9);
    ensure(state.events.len == 0, "invalid plan reached host");
    for entry in ["wrong_result_count", "prepared_wrong_result_count"] {
        let _ = invoke(h, "squid:reset");
        ensure(invoke(h, entry, 0, true) == 1, "expected unreachable");
        ensure(invoke(h, "squid:finish_invocation") > 0, "owners after trap");
    }
    let _ = observed(h, state, "client", true, 10);
    ensure(state.events.len == 1 && state.events[0] == 2, "dispatcher stopped at first wave");
    release(state, "nearest_points");
}

fn main() {
    ensure(arg_count() == 2 && wtime_aot_abi_version() == 1, "expected wtime library API 1");
    let a = args();
    var state = Observation {};
    init_callback(0, 0);
    let lib = dlopen("libworker.so\0"[0], 2);
    ensure(lib != 0, "opening callback library");
    let callback = dlsym(lib, "observe\0"[0]);
    ensure(callback != 0, "loading callback");
    let h = open(state, callback);
    if a[1] == "app-hooks" { hooks(h, state); }
    else if a[1] == "simd_workers" { client(h, state, callback); }
    else if a[1] == "concurrency_kits" { kits(h, state); }
    else { ensure(false, "unknown worker fixture"); }
    wtime_aot_drop(h);
    exit_callback();
    let _ = dlclose(lib);
}
