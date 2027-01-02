import generate_tests;
import generate_jobs;

fn fail(message: const u8[:]) {
    write_stderr(str(message, "\n"));
    exit(1);
}

fn main() {
    let a = args();
    if a.len < 4 { fail("Use generate.sh to launch the generator"); }
    let cwd = a[a.len - 2];
    let work = a[a.len - 1];
    let argv = a[..a.len-2];
    var root: const u8[:] = cwd;
    var write = false;
    var validate = true;
    if argv[1] == "generate" {
        if argv.len < 3 { fail("generate CONFIG.json [--project DIR] [--source-only] [--write]"); }
        var i = 3;
        while i < argv.len {
            if argv[i] == "--write" { write = true; }
            else if argv[i] == "--source-only" { validate = false; }
            else if argv[i] == "--project" && i + 1 < argv.len { i++; root = argv[i]; }
            else { fail(str("Unknown generate option ", argv[i])); }
            i++;
        }
    }
    let dir = gen::path(cwd, root);
    var d = gen::Documents {};
    let config = gen::read(d, str(dir, "/pen.json"));
    let settings = json::member(json::member(config, "compiler"), "settings");
    if !settings { fail("Missing pen.json compiler settings"); }
    let project = gen::Project { dir[..], work, settings, .. };
    if argv[1] == "test" { gen::test(project); return; }
    if argv[1] == "compile" && argv.len == 4 {
        if !gen::compile(project, argv[2], [], argv[3]) { fail("Squid compilation failed"); }
        return;
    }
    if argv[1] == "generate" {
        var error: u8[>..] = [];
        if !gen::generate(project, argv[2], write, validate, error) { fail(error); }
        if !validate { write_stderr("Source only. Compiler qualification is pending.\n"); }
        if write { write_stderr("Generated sources updated.\n"); }
        else { write_stderr("Generated sources checked.\n"); }
        return;
    }
    fail("Expected generate or compile");
}
