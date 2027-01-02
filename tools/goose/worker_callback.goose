// Separate Goose runtime for callbacks while the host invocation is paused.
import worker_abi;

export fn observe(state: Observation&, active: u64, index: u32, capability: u64, arg: u64, result: u64&) -> i32 {
    if index != 0 || capability == 0 || capability != state.capability { return 1; }
    if state.hooks {
        state.events.push(arg as u32);
        if state.stop && arg == 414 { state.failed = true; return 1; }
        result = 0;
        return 0;
    }
    let packet = receive(active, arg, true);
    state.events.push((packet.len/2) as u32);
    if state.stop { state.failed = true; return 1; }
    var reply = dispatch(state.pool, "nearest_points", packet, 2);
    for &lane in reply { lane = binary::bits_of_f32(lane as f32); }
    result = send(active, reply, true);
    return 0;
}
