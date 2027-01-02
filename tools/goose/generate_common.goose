namespace gen;

import os;
import json;

root struct Documents {
    bytes: u8[>..] = [],
    decoded: u8[>..] = [],
    nodes: json::Node[>..] = [],
}

fn parse(d: Documents&, text: const u8[:]) -> json::Node? {
    let node, error = json::parse(text, d.nodes, d.decoded);
    if !node { write_stderr(str(error, "\n")); }
    return node;
}

fn read(d: Documents&, path: const u8[:]) -> json::Node? {
    let start = d.bytes.len;
    if !read_file(path, d.bytes) {
        write_stderr(str("Cannot read ", path, "\n"));
        return null;
    }
    return parse(d, d.bytes[start..]);
}

fn string(n: json::Node?, key: const u8[:]) -> const u8[:] {
    let s, ok = json::as_string(json::member(n, key));
    if !ok { return ""; }
    return s;
}

fn number(n: json::Node?, key: const u8[:]) -> i64 {
    let value, ok = json::as_i64(json::member(n, key));
    if !ok || value < 0 || value > 4294967295 { return -1; }
    return value;
}

fn size(n: json::Node?) -> i64 {
    guard n else { return -1; }
    match n.val { Obj x => x.count, _ => -1 }
}

fn length(n: json::Node?) -> i64 {
    guard n else { return -1; }
    match n.val { Arr x => x.count, _ => -1 }
}

fn local(s: const u8[:]) -> bool {
    if s.len == 0 || ascii::is_digit(s[0]) { return false; }
    for c in s { if c != '_' && !ascii::is_alnum(c) { return false; } }
    return true;
}

fn qualified(s: const u8[:]) -> bool {
    for name in split(s, '.') { if !local(name) { return false; } }
    return true;
}

fn comma(out: u8[>..]&, index: i64) {
    if index > 0 { out.append(", "); }
}
