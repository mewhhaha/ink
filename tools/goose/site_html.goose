import package;
import site_specs;
import png.wasm_dec;

const TEMPLATES: const u8[:] = "tools/goose/site/";

fn html(name: const u8[:]) -> u8[>..] { load(str(TEMPLATES,name,".html")) }

fn fill_in(out: u8[>..]&, key: const u8[:], value: const u8[:]) {
    let next = replace_all(out,str("{",key,"}"),value);
    out.clear();
    out.append(next);
}

fn escaped(text: const u8[:]) -> u8[>..] {
    var out: u8[>..] = [];
    for c in text {
        if c == '&' { out.append("&amp;"); }
        else if c == '<' { out.append("&lt;"); }
        else if c == '>' { out.append("&gt;"); }
        else if c == '"' { out.append("&quot;"); }
        else { out.push(c); }
    }
    return out;
}

fn version(files: const u8[:][:]) -> u8[>..] {
    var h: u64 = 0xcbf29ce484222325;
    for file in files {
        let bytes = load(file);
        for b in bytes { h = (h ^ b) * 0x100000001b3; }
    }
    var out: u8[>..] = [];
    format_uint(out,(h ^ (h >> 32)) & 0xffffffff,16,8,'0');
    return out;
}

fn menu(current: const u8[:], docs: bool, tag: const u8[:]) -> u8[>..] {
    let index = current.len == 0;
    var out = html(if index { "index" } else { "drawer" });
    var link: u8[>..] = [];
    if docs { link.append(html(if index { "docs" } else { "drawer-docs" })); }
    fill_in(out,"docs_link",link);
    fill_in(out,"asset_version",tag);
    fill_in(out,"demo_count",str(DEMOS.len));
    fill_in(out,"example_count",str(EXAMPLES.len));
    for kind in 2 {
        let demo = kind == 0;
        let entries = if demo { DEMOS[..] } else { EXAMPLES[..] };
        let section = if demo { "demos" } else { "examples" };
        var body: u8[>..] = [];
        for e in entries {
            let title = escaped(e.title);
            let summary = escaped(e.summary);
            let file = str(e.slug,".sq");
            if index {
                let cls = if demo { "card" } else { "row-link" };
                let base = if demo { "card" } else { "row" };
                body.append(str("<a class=\"",cls,"\" href=\"./",section,"/",e.slug,"/\"><span class=\"",base,"-title\">",title,"</span>"));
                if demo { body.append(str("<span class=\"card-desc\">",summary,"</span>")); }
                body.append(str("<span class=\"",base,"-file\">",file,"</span></a>\n"));
            } else {
                let cls = if demo { "drawer-item" } else { "drawer-item drawer-item-row" };
                body.append(str("<li><a class=\"",cls,"\" href=\"../../",section,"/",e.slug,"/\""));
                if e.slug == current { body.append(" aria-current=\"page\""); }
                body.append(str("><span class=\"drawer-item-title\">",title,"</span>"));
                if demo { body.append(str("<span class=\"drawer-item-desc\">",summary,"</span>")); }
                else { body.append(str("<span class=\"drawer-item-file\">",file,"</span>")); }
                body.append("</a></li>\n");
            }
        }
        let key = if demo { "pen_cards" } else { "wasm_rows" };
        fill_in(out,if index { key } else { section },body);
    }
    return out;
}

fn detail(e: Showcase, docs: bool, tag: const u8[:], runtime: const u8[:], spec: const u8[:]) -> u8[>..] {
    let demo = e.host.len > 0;
    let file = str("examples/",e.slug,".sq");
    var src = html("source");
    fill_in(src,"open",if demo { "" } else { " open" });
    fill_in(src,"github_url",str("https://github.com/mewhhaha/ink/blob/main/",file));
    fill_in(src,"file",file);
    var body = html(if demo { "demo" } else { "example" });
    fill_in(body,"source",src);
    var out = html("detail");
    fill_in(out,"body_class",if demo { "page-demo" } else { "page-example" });
    fill_in(out,"drawer",menu(e.slug,docs,tag));
    fill_in(out,"main",body);
    fill_in(out,"title",escaped(e.title));
    fill_in(out,"asset_version",tag);
    if demo {
        fill_in(out,"actions",html("actions"));
        fill_in(out,"preloads",html("preloads"));
        fill_in(out,"host",e.host);
        fill_in(out,"runtime_version",runtime);
        fill_in(out,"controls",escaped(e.controls));
        var attr: u8[>..] = [];
        if e.fps.len > 0 { attr.append(str(" data-fps=\"",e.fps,"\"")); }
        fill_in(out,"fps_attr",attr);
        fill_in(out,"scripts",str("  <script type=\"module\" src=\"../../demo.js?v=",runtime,"\"></script>\n"));
    } else {
        fill_in(out,"actions","");
        fill_in(out,"preloads","");
        fill_in(out,"summary",escaped(e.summary));
        fill_in(out,"scripts",str("  <script id=\"example-spec\" type=\"application/json\">",replace_all(spec,"</","<\\/"),"</script>\n"));
    }
    return out;
}

// Derive runnable entry points from the actual published bytes, after wasm-opt.
fn runner(e: Showcase, path: const u8[:]) -> u8[>..] {
    let bytes = load(path);
    var m = WasmModule {};
    if !decode_wasm_module(bytes,m) { abort(str(path,": ",m.err)); }
    assert(m.abi_kind == ABI_SQUID && m.abi_version == 8 && m.imports.len == 0);
    let types: const u8[:][7] = ["Unit","U32","Bool","F32","","ArrayU32","ArrayF32"];
    var out = str("{\"wasm\":\"./module.wasm\",\"entries\":[");
    var count: i64 = 0;
    for f in m.signatures {
        let name = mod_str(m,f.name);
        if starts_with(name,"squid:") || starts_with(name,"test_") { continue; }
        if f.parameter != VTYPE_UNIT && f.parameter != VTYPE_U32 && f.parameter != VTYPE_F32 { continue; }
        if count > 0 { out.push(','); }
        out.append("{\"name\":");
        json::format_string(out,name);
        out.append(str(",\"param\":\"",types[f.parameter],"\",\"result\":\"",types[f.result],"\",\"defaultArg\":",e.default_arg,",\"paramLabel\":"));
        json::format_string(out,e.param);
        if e.maximum > 0 { out.append(str(",\"maxArg\":",e.maximum)); }
        out.push('}');
        count += 1;
    }
    assert(count > 0);
    out.append("]}");
    return out;
}

fn publish(dir: const u8[:], docs: bool) {
    for name in ["style.css","app.js","squid-highlight.js","demo.js","service-worker.js"] {
        save(str(dir,"/",name),load(str("tools/site/",name)));
    }
    save(str(dir,"/.nojekyll"),"");
    save(str(dir,"/demos/service-worker.js"),load("tools/site/demos-sw.js"));
    let tag = version(["tools/site/style.css","tools/site/app.js","tools/site/squid-highlight.js"]);
    save(str(dir,"/index.html"),menu("",docs,tag));
    for d in DEMOS {
        let path = str(dir,"/demos/",d.slug);
        let host = str(dir,"/demos/pen/",d.host,"/player.wasm");
        let player = str(dir,"/demos/pen/",d.host,"/player.js");
        let inputs: const u8[:][3] = [host[..],player[..],"tools/site/demo.js"];
        let rt = version(inputs);
        save(str(path,"/index.html"),detail(d,docs,tag,rt,""));
    }
    for e in EXAMPLES {
        let path = str(dir,"/examples/",e.slug);
        let spec = runner(e,str(path,"/module.wasm"));
        save(str(path,"/index.html"),detail(e,docs,tag,"",spec));
    }
}
