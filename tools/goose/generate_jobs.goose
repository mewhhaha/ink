namespace gen;
import generate_compiler;
import generate_behavior;
import generate_dataflow;
import generate_codec;

root struct Outputs {
    text: u8[>..] = [],
    files: File[>..] = [],
}

fn insert(outputs: Outputs&, name: const u8[:], contents: const u8[:]) -> bool {
    if name.len == 0 { return false; }
    for file in outputs.files { if file.path == name { return false; } }
    let start = outputs.text.len;
    outputs.text.append(name);
    let mid = outputs.text.len;
    outputs.text.append(contents);
    outputs.files.push(File { outputs.text[start..mid], outputs.text[mid..] });
    return true;
}

fn parent(name: const u8[:]) -> const u8[:] {
    let end = rfind(name, "/");
    if end < 0 { return ""; }
    return name[..end];
}

fn flag(n: json::Node?, key: const u8[:]) -> bool {
    let value, ok = json::as_bool(json::member(n, key));
    return ok && value;
}

fn generate_job(project: Project, job: json::Node?, validate: bool, outputs: Outputs&) -> const u8[:] {
    let output = path(project.root, string(job, "output"));
    let kind = string(job, "kind");
    let source = path(project.root, string(job, "source"));
    let manifest = path(project.root, string(job, "manifest"));
    let entry = path(project.root, string(job, "entry"));
    if output.len == 0 { return "Missing job output"; }
    for key in ["generic", "selector"] {
        let n = json::member(job, key);
        if n {
            let _, valid = json::as_bool(n);
            if !valid { return "Invalid boolean option"; }
        }
    }
    for key in ["source", "manifest", "entry", "published", "prefix", "suffix"] {
        let n = json::member(job, key);
        if n {
            let _, valid = json::as_string(n);
            if !valid { return "Invalid string option"; }
        }
    }
    let probe = "\nio _ink_checked () : #[F32] => #[]\n";
    var d = Documents {};
    var code = str(string(job, "prefix"));
    var metadata: u8[>..] = [];
    var model: u8[>..] = [];
    if kind == "codec" || kind == "behavior" {
        if !read_file(source, model) { return "Cannot read model"; }
        if validate {
            let text = str(model, probe);
            if !compile(project, source, [File { source[..], text[..] }], "") { return "Invalid model"; }
        }
    }
    if kind == "codec" {
        if source == output || parent(source) != parent(output) { return "Codec output must be beside and distinct from its model"; }
        let schema = read(d, path(project.root, string(job, "schema")));
        if !schema { return "Cannot read schema"; }
        let previous = path(project.root, string(job, "published"));
        var published: json::Node? = null;
        if previous.len > 0 {
            published .= read(d, previous);
            if !published { return "Cannot read published layout"; }
        }
        let problem = codec(model, schema, published, !flag(job, "generic"), code, metadata);
        if problem.len > 0 { return problem; }
    } else if kind == "behavior" || kind == "dataflow" {
        let graph = read(d, path(project.root, string(job, "graph")));
        if !graph { return "Cannot read graph"; }
        if kind == "behavior" {
            format(code, model, "\n");
            let problem = behavior(graph, flag(job, "selector"), code);
            if problem.len > 0 { return problem; }
        } else {
            let problem = dataflow(graph, code, metadata);
            if problem.len > 0 { return problem; }
        }
    } else { return "Unknown generator"; }
    code.append(string(job, "suffix"));
    if metadata.len > 0 && manifest.len > 0 && !insert(outputs, manifest, metadata) { return "Duplicate manifest"; }
    if validate {
        let text = str(code, probe);
        var overlays: File[>..] = [];
        for file in outputs.files { if ends_with(file.path, ".sq") { overlays.push(file); } }
        if entry.len > 0 {
            overlays.push(File { output[..], code[..] });
            if !compile(project, entry, overlays, "") { return "Invalid generated entry"; }
        } else {
            overlays.push(File { output[..], text[..] });
            if !compile(project, output, overlays, "") { return "Invalid generated source"; }
        }
    }
    if !insert(outputs, output, code) { return "Duplicate generated output"; }
    return "";
}

fn generate(project: Project, config: const u8[:], write: bool, validate: bool, error: u8[>..]&) -> bool {
    var d = Documents {};
    let request = read(d, config);
    let jobs = json::member(request, "jobs");
    guard jobs else { error.append("Missing generation jobs"); return false; }
    if size(request) != 1 || length(jobs) < 0 { error.append("Invalid generation configuration"); return false; }
    var outputs = Outputs {};
    var job = jobs.first;
    while job {
        let problem = generate_job(project, job, validate, outputs);
        if problem.len > 0 { format(error, string(job, "output"), ": ", problem); return false; }
        job .= job.next;
    }
    for file in outputs.files {
        if write {
            if !write_file_atomic(file.path, file.contents) { format(error, "Cannot write ", file.path); return false; }
        } else {
            var existing: u8[>..] = [];
            if !read_file(file.path, existing) || existing[..] != file.contents {
                format(error, "Stale generated file ", file.path, ". Run generate with --write.");
                return false;
            }
        }
    }
    return true;
}
