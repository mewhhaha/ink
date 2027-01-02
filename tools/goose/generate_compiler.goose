namespace gen;

import binary;
import generate_common;

struct File { path: const u8[:], contents: const u8[:] }

struct Project {
    root: const u8[:],
    scratch: const u8[:],
    settings: json::Node?,
    quiet: bool = false,
}

fn path(root: const u8[:], name: const u8[:]) -> u8[>..] {
    var absolute: u8[>..] = [];
    if name.len == 0 { return absolute; }
    var out: u8[>..] = [];
    if name[0] != '/' { format(out, root, "/"); }
    out.append(name);
    var parts: const u8[:][>..<] = [];
    for part in split(out, '/') {
        if part.len == 0 || part == "." { continue; }
        if part == ".." {
            if parts.len > 0 { parts.pop(); }
        } else { parts.push(part); }
    }
    absolute.push('/');
    join(absolute, parts[..], "/");
    return absolute;
}

fn frame(request: u8[>..]&, meta: const u8[:], payload: const u8[:]) {
    binary::write_u32le(request, meta.len as u32);
    binary::write_u32le(request, payload.len as u32);
    request.append(meta);
    request.append(payload);
}

// Open a fresh Squid project per entry. Passing overlays in build order lets
// later jobs import earlier outputs while check mode leaves the tree untouched.
fn compile(project: Project, entry: const u8[:], sources: const File[:], wasm: const u8[:],
           expect_error: const u8[:] = "") -> bool {
    var open = str("{\"kind\":\"open\",\"id\":1,\"version\":1,\"entry\":");
    json::format_string(open, path(project.root, entry));
    open.append(",\"stdRoot\":");
    let std = string(project.settings, "std");
    if std.len == 0 { open.append("null"); }
    else { json::format_string(open, path(project.root, std)); }
    let prelude = string(project.settings, "prelude");
    open.append(",\"prelude\":");
    if prelude.len > 0 { json::format_string(open, path(project.root, prelude)); }
    else if std.len > 0 { json::format_string(open, path(project.root, str(std, "/prelude.sq"))); }
    else { open.append("null"); }
    open.append(",\"imports\":[");
    let imports = json::member(project.settings, "imports");
    if imports {
        var item = imports.first;
        while item {
            let root, ok = json::as_string(item);
            if !ok { return false; }
            open.append("{\"prefix\":");
            json::format_string(open, item.key);
            open.append(",\"root\":");
            json::format_string(open, path(project.root, root));
            open.push('}');
            item .= item.next;
            if item { open.push(','); }
        }
    }
    open.append("]}");
    var build = str("{\"kind\":\"build\",\"id\":2,\"epoch\":\"1\",\"revision\":0,\"sources\":[");
    var payload: u8[>..] = [];
    for file, i in sources {
        comma(build, i);
        build.append("{\"path\":");
        json::format_string(build, path(project.root, file.path));
        format(build, ",\"start\":", payload.len, ",\"length\":", file.contents.len, ",\"deleted\":false}");
        payload.append(file.contents);
    }
    build.append("]}");
    var request: u8[>..] = [];
    frame(request, open, "");
    frame(request, build, payload);
    if !write_file(str(project.scratch, "/request"), request) { return false; }
    write_stdout("build\n");
    flush_stdout();
    var status: u8[>..] = [];
    var reply: u8[>..] = [];
    if !read_line(status) || trim(status) != "ok" || !read_file(str(project.scratch, "/reply"), reply) { return false; }
    var d = Documents {};
    var start = 0;
    for kind in ["hello", "open", "build"] {
        if start + 8 > reply.len { return false; }
        let offset = start + 8 + binary::u32le(reply, start);
        let end = offset + binary::u32le(reply, start + 4);
        if end > reply.len { return false; }
        let meta = reply[start + 8..offset];
        let message = parse(d, meta);
        if string(message, "kind") != kind { write_stderr(str(meta, "\n")); return false; }
        if kind == "build" {
            let success, ok = json::as_bool(json::member(message, "success"));
            if !ok || !success {
                if ok && expect_error.len > 0 && find(meta, expect_error) >= 0 { return true; }
                if !project.quiet { write_stderr(str(entry, ": ", meta, "\n")); }
                return false;
            }
            if expect_error.len > 0 || !starts_with(reply[offset..end], "\0asm") { return false; }
            return wasm.len == 0 || write_file(wasm, reply[offset..end]);
        }
        start = end;
    }
    return false;
}
