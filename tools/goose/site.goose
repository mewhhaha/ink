import engine from "../../../pen/pen-goose/platform/native";
import png from "../../../pen/pen-goose/src";
import site_tests;
fn quote(value: const u8[:]) -> u8[>..] {
    var out: u8[>..] = [];
    json::format_string(out,value);
    return out;
}

fn demo_project(d: Showcase, dir: const u8[:], root_dir: const u8[:], std_dir: const u8[:], compiler: const u8[:]) {
    let source = str(dir,"/src");
    let assets = str(source,"/assets");
    mkdirs(assets);
    save(str(source,"/main.sq"),load(str("examples/",d.slug,".sq")));
    let static_dir = str(TEMPLATES,d.slug);
    if is_dir(static_dir) {
        let entries = ls(static_dir);
        for name in split(entries,'\n') {
            if name.len > 0 { save(str(assets,"/",name),load(str(static_dir,"/",name))); }
        }
        if d.slug == "mini_doom" {
            doom(assets,false);
            save(str(source,"/mini_doom_e1m1.sq"),load("examples/mini_doom_e1m1.sq"));
        }
        if d.slug == "mini_minecraft" { minecraft(assets); }
        if d.slug == "gi_lighting" { sphere(assets); }
    } else { save(str(assets,"/catalog.json"),"{\"meshes\":[],\"materials\":[]}\n"); }
    let lib = quote(str(root_dir,"/lib"));
    let pen = quote(str(root_dir,"/tests/fixtures/pen"));
    let std = quote(std_dir);
    var project = str("{\"game\":{\"name\":",quote(d.slug),",\"title\":",quote(str("Ink — ",d.title)),"},");
    project.append(str("\"plugins\":{\"squid\":{\"read\":[",std,",",lib,",",pen,"],\"run\":{\"squidc\":",quote(compiler),"}}},"));
    project.append(str("\"compiler\":{\"plugin\":\"squid\",\"settings\":{\"std\":",std,",\"runtimeIndexChecks\":true,",
                      "\"inferenceBudget\":4000000,\"imports\":{\"ink/\":",lib,",\"pen/\":",pen,"}}}}"));
    save(str(dir,"/pen.json"),project);
}

fn main() -> i32 {
    let argv = args();
    if argv.len < 2 { return 2; }
    let op = argv[1][..];
    if op == "pack" && argv.len == 3 {
        if !pack(argv[2],false) { write_stderr("Distribution output already exists\n"); return 1; }
        return 0;
    }
    if op == "stage" {
        for d in DEMOS {
            demo_project(d,str(argv[2],"/",d.slug),argv[3],argv[4],argv[5]);
            print(d.slug," ",d.host);
        }
        return 0;
    }
    if op == "examples" { for e in EXAMPLES { print(e.slug); } return 0; }
    if op == "publish" { publish(argv[2],argv[3][..] == "docs"); return 0; }
    if op == "test" {
        let name = argv[2][..];
        if name == "specs" { test_specs(); }
        else if name == "index" { test_index(); }
        else if name == "demos" { test_demos(); }
        else if name == "examples" { test_examples(); }
        else if name == "versions" { test_versions(); }
        else if name == "minecraft" { minecraft(argv[3]); }
        else if name == "doom" { doom(argv[3],argv[4][..] == "1"); }
        else if name == "docs" { test_docs(argv[3]); }
        else if name == "pack" { test_pack(argv[3]); }
        else if name == "result" { check_result(argv[3],argv[4]); }
        else { return 2; }
        return 0;
    }
    return 2;
}
