namespace gen;

import generate_common;

// Edges are step indices, ordered by declaration regardless of argument order.
struct Call {
    name: const u8[:] = "",
    args: const u8[:][..16] = [],
    edges: i64[..16] = [],
}

fn read_call(n: json::Node?, input: const u8[:], ids: const u8[:][:], call: Call&) -> bool {
    call.name = string(n, "call");
    let list = json::member(n, "args");
    guard list else { return false; }
    if !qualified(call.name) || length(list) < 0 || length(list) > 16 { return false; }
    var arg = list.first;
    while arg {
        let s, ok = json::as_string(arg);
        if !ok || !qualified(s) { return false; }
        call.args.push(s);
        let id, _, _ = split_once(s, '.');
        if id != input {
            let at = position(ids, id);
            if at < 0 { return false; }
            if !contains(call.edges[..], at) { call.edges.push(at); }
        }
        arg .= arg.next;
    }
    sort(call.edges[..]);
    return true;
}

fn emit_call(out: u8[>..]&, id: const u8[:], call: const Call&) {
    format(out, "  let ", id, " = ", call.name, " ");
    if call.args.len == 0 { out.append("()"); }
    else { join(out, call.args[..], " "); }
    out.push('\n');
}

fn row(out: u8[>..]&, cells: const i64[:], index: i64) {
    if index > 0 { out.push(','); }
    out.append("\n    [");
    for x, i in cells {
        if i > 0 { out.push(','); }
        format(out, "\n      ", x);
    }
    if cells.len > 0 { out.append("\n    "); }
    out.push(']');
}

fn dataflow(graph: json::Node?, out: u8[>..]&, manifest: u8[>..]&) -> const u8[:] {
    let result = "_dataflow_result";
    let name = string(graph, "name");
    let input = json::member(graph, "input");
    let arg = string(input, "name");
    let ty = string(input, "type");
    let ret = string(graph, "result");
    let steps = json::member(graph, "steps");
    guard steps else { return "Missing dataflow steps"; }
    let count = length(steps);
    if !local(name) || !local(arg) || arg == result || !qualified(ty) || !qualified(ret) ||
        count < 0 || count > 256 { return "Invalid dataflow declaration"; }
    var ids: const u8[:][>..] = [];
    var step = steps.first;
    while step {
        let id = string(step, "id");
        if !local(id) || id == result || id == arg || contains(ids[..], id) { return "Duplicate or invalid dataflow result"; }
        ids.push(id);
        step .= step.next;
    }
    var calls: Call[>..] = [];
    step .= steps.first;
    while step {
        if !read_call(step, arg, ids, calls.push(Call {})) { return "Invalid dataflow call"; }
        step .= step.next;
    }
    var finish = Call {};
    if !read_call(json::member(graph, "finish"), arg, ids, finish) { return "Invalid dataflow finish"; }
    var needed: bool[256] = [false; 256];
    var pending: i64[>..<] = [];
    pending.append(finish.edges[..]);
    while pending.len > 0 {
        let i = pending.pop();
        if !needed[i] { needed[i] = true; pending.append(calls[i].edges[..]); }
    }
    if contains(needed[..count], false) { return "Unused dataflow step"; }
    manifest.append("{\n  \"dependencies\": [");
    for &call, i in calls { row(manifest, call.edges[..], i); }
    if count > 0 { manifest.append("\n  "); }
    manifest.append("],\n  \"waves\": [");
    out.append("// Generated pure dataflow. Serial execution; waves are eligibility metadata.\n");
    format(out, "func ", name, " (", arg, ": ", ty, "): ", ret, " =>\n");
    var done: bool[256] = [false; 256];
    var remaining = count;
    while remaining > 0 {
        var wave: i64[..256] = [];
        for &call, i in calls {
            if done[i] { continue; }
            var ready = true;
            for j in call.edges { if !done[j] { ready = false; } }
            if ready { wave.push(i); }
        }
        if wave.len == 0 { return "Cyclic dataflow graph"; }
        row(manifest, wave[..], count - remaining);
        remaining -= wave.len;
        for i in wave { done[i] = true; emit_call(out, ids[i], calls[i]); }
    }
    if count > 0 { manifest.append("\n  "); }
    manifest.append("]\n}\n");
    emit_call(out, result, finish);
    format(out, "  return ", result, "\n");
    return "";
}
