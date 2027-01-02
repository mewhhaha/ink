import std;
import os;
import json;
import png.sha256;

fn load(path: const u8[:]) -> u8[>..] {
    var bytes: u8[>..] = [];
    if !read_file(path,bytes) { abort(str("Cannot read ",path)); }
    return bytes;
}

fn save(path: const u8[:], data: const u8[:]) {
    if !write_file(path,data) { abort(str("Cannot write ",path)); }
}

fn mkdirs(path: const u8[:]) {
    if is_dir(path) { return; }
    for i in path.len {
        if i > 0 && path[i] == '/' && !make_dir(path[..i]) { abort(str("Cannot create ",path[..i])); }
    }
    if !make_dir(path) { abort(str("Cannot create ",path)); }
}

fn ls(dir: const u8[:]) -> u8[>..] {
    var entries: u8[>..] = [];
    if !list_dir(dir,entries) { abort(str("Cannot list ",dir)); }
    return entries;
}

fn replace_all(text: const u8[:], key: const u8[:], value: const u8[:]) -> u8[>..] {
    var out: u8[>..] = [];
    format_replaced(out,text,key,value);
    return out;
}

fn walk(root_dir: const u8[:], suffix: const u8[:], names: u8[>..]&) {
    var dirs = str(root_dir,"\n");
    var cursor: i64 = 0;
    while cursor < dirs.len {
        let end = cursor + find(dirs[cursor..],"\n");
        let dir = dirs[cursor..end];
        cursor = end + 1;
        let entries = ls(dir);
        for name in split(entries,'\n') {
            if name.len == 0 { continue; }
            let path = str(dir,"/",name);
            if is_dir(path) { dirs.append(path); dirs.push('\n'); }
            else if ends_with(path,suffix) { names.append(path); names.push('\n'); }
        }
    }
}

fn package_files() -> u8[>..] {
    var names: u8[>..] = [];
    names.append("LICENSE\nREADME.md\n");
    walk("lib",".sq",names);
    walk("shaders",".wgsl",names);
    walk("examples",".sq",names);
    walk("docs",".md",names);
    return names;
}

fn pack(dir: const u8[:], verify: bool) -> bool {
    if !verify && (file_exists(dir) || is_dir(dir)) { return false; }
    let names = package_files();
    var paths = split(names[..names.len-1],'\n');
    sort(paths) { a,b => compare(a,b) < 0 }
    var out = str("{\n  \"format\": 1,\n  \"library\": \"lib/\",\n  \"sha256\": {");
    var shaders: i64 = 0;
    for i in paths.len {
        let path = paths[i];
        if starts_with(path,"shaders/") { shaders += 1; }
        assert(!starts_with(path,"tools/") && !starts_with(path,"tests/") && !ends_with(path,".js") && !ends_with(path,".ts"));
        let target = str(dir,"/",path);
        let source = load(path);
        if verify { assert(load(target)[..] == source[..]); }
        else {
            mkdirs(target[..rfind(target,"/")]);
            save(target,source);
        }
        let digest = sha256_bytes(source);
        if i != 0 { out.push(','); }
        out.append("\n    ");
        json::format_string(out,path);
        out.append(": \"");
        append_sha256_hex(out,digest);
        out.push('"');
    }
    out.append("\n  }\n}\n");
    let manifest = str(dir,"/ink.json");
    if verify { assert(shaders == 5 && load(manifest)[..] == out[..]); }
    else { save(manifest,out); }
    return true;
}
