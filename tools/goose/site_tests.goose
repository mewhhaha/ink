import doom_mesh;


fn present(text: const u8[:], fragment: const u8[:]) {
    if find(text,fragment) < 0 { abort(str("Expected ",fragment)); }
}

fn absent(text: const u8[:], fragment: const u8[:]) {
    if find(text,fragment) >= 0 { abort(str("Unexpected ",fragment)); }
}

fn test_specs() {
    var seen = str("\n");
    for i in 2 {
        let entries = if i == 0 { DEMOS[..] } else { EXAMPLES[..] };
        for e in entries {
            absent(seen,str("\n",e.slug,"\n"));
            seen.append(e.slug);
            seen.push('\n');
            assert(file_exists(str("examples/",e.slug,".sq")));
        }
    }
    assert(file_exists("examples/mini_doom_e1m1.sq"));
}

fn test_index() {
    let index = menu("",true,"abc123");
    absent(index,"<script");
    present(index,"./style.css?v=abc123");
    present(index,"./docs/index.html");
    present(index,"https://github.com/mewhhaha/ink");
    for d in DEMOS { present(index,str("./demos/",d.slug,"/")); }
    for e in EXAMPLES { present(index,str("./examples/",e.slug,"/")); }
    absent(menu("",false,"abc123"),"docs/index.html");
}

fn test_drawer(page: const u8[:], current: const u8[:]) {
    present(page,"id=\"drawer-trigger\"");
    present(page,"aria-controls=\"examples-drawer\"");
    present(page,"aria-expanded=\"false\"");
    present(page,"<dialog class=\"drawer\" id=\"examples-drawer\"");
    present(page,"href=\"../../\"");
    absent(page,"All examples</a>");
    for d in DEMOS {
        present(page,str("href=\"../../demos/",d.slug,"/\""));
        present(page,escaped(d.summary));
    }
    for e in EXAMPLES {
        present(page,str("href=\"../../examples/",e.slug,"/\""));
        present(page,str(e.slug,".sq"));
    }
    assert(split(page,"aria-current=\"page\"").len == 2);
    present(page,str("href=\"",current,"\" aria-current=\"page\""));
    present(page,"../../app.js?v=abc123");
}

fn test_demos() {
    for d in DEMOS {
        let page = detail(d,true,"abc123","rt42","");
        test_drawer(page,str("../../demos/",d.slug,"/"));
        for marker in ["restart-btn","Restart","topbar-context"] { absent(page,marker); }
        for id in ["stage","game","loading","status","fullscreen-btn"] {
            assert(split(page,str("id=\"",id,"\"")).len == 2);
        }
        present(page,"<details class=\"source\" data-src=\"./source.sq\">");
        present(page,"data-copy");
        present(page,"../../demo.js?v=rt42");
        present(page,str("data-pen-host=\"",d.host,"\""));
        present(page,str("rel=\"modulepreload\" href=\"../../demos/pen/",d.host,"/player.js?v=rt42\""));
        present(page,"rel=\"preload\" as=\"fetch\" href=\"./game.tar\" crossorigin");
        present(page,"../../style.css?v=abc123");
        present(page,"../../docs/index.html");
    }
    absent(detail(DEMOS[0],false,"abc123","rt42",""),"docs/index.html");
}

fn test_examples() {
    for e in EXAMPLES {
        let page = detail(e,false,"abc123","","{\"entries\":[{\"name\":\"run\",\"param\":\"F32\",\"result\":\"F32\"}]}");
        test_drawer(page,str("../../examples/",e.slug,"/"));
        absent(page,"docs/index.html");
        absent(page,"fullscreen-btn");
        for id in ["example-spec","runner-form","entry-field","entry-select","arg-field","arg-label","arg-input","run-btn","runner-out"] {
            assert(split(page,str("id=\"",id,"\"")).len == 2);
        }
        present(page,"<details class=\"source\" data-src=\"./source.sq\" open>");
    }
}

fn test_versions() {
    let files = ["tools/site/style.css","tools/site/app.js","tools/site/squid-highlight.js"];
    let tag = version(files);
    assert(tag.len == 8 && tag[..] == version(files)[..]);
    assert(tag[..] != version(["tools/site/demo.js"])[..]);
}

fn test_docs(dir: const u8[:]) {
    let all_files = package_files();
    let readme = load("README.md");
    let workloads = load("tools/native/workloads.json");
    var nodes: json::Node[>..] = [];
    var decoded: u8[>..] = [];
    let list,err = json::parse(workloads,nodes,decoded);
    guard list else { abort(err); return; }
    var measured = str("\n");
    var task = list.first;
    while task {
        let modules = json::member(task,"modules");
        guard modules else { abort("missing workload modules"); return; }
        var item = modules.first;
        while item {
            let name,ok = json::as_string(item);
            assert(ok);
            present(all_files,str("\nlib/",name,".sq\n"));
            measured.append(name);
            measured.push('\n');
            item .= item.next;
        }
        task .= task.next;
    }
    for path in split(all_files,'\n') {
        if !starts_with(path,"lib/") { continue; }
        let name = path[4..path.len-3];
        present(measured,str("\n",name,"\n"));
        present(readme,str("ink/",name));
        let code = load(path);
        for line in split(code,'\n') {
            if starts_with(trim(line),"//") { continue; }
            for keyword in ["from","import"] {
                let pos = find(line,keyword);
                if pos < 0 { continue; }
                let rest = trim(line[pos+keyword.len..]);
                let quoted = if starts_with(rest,"(") { trim(rest[1..]) } else { rest };
                if quoted.len < 2 || (quoted[0] != '"' && quoted[0] != '\'') { continue; }
                let src = split(quoted[1..],quoted[0])[0];
                if !starts_with(src,"std/") && !(starts_with(name,"pen/") && starts_with(src,"pen/")) {
                    assert(starts_with(src,"./") || starts_with(src,"../"));
                    let dep = str(path[..rfind(path,"/")],"/",src,".sq");
                    var clean = str("");
                    for part in split(dep,'/') {
                        if part == ".." {
                            let end = rfind(clean,"/");
                            assert(end > 0);
                            clean.resize(end,0);
                        } else if part != "." {
                            if clean.len > 0 { clean.push('/'); }
                            clean.append(part);
                        }
                    }
                    assert(starts_with(clean,"lib/") && file_exists(clean));
                }
            }
        }
    }
    var count: i64 = 0;
    for doc in ["README.md","docs/architecture.md","docs/squid.md","docs/shaders.md"] {
        let source = load(doc);
        let links = split(source,"](");
        for link in links[1..] {
            let href = split(link,')')[0];
            if !starts_with(href,"http") && !starts_with(href,"#") {
                let file = split(href,'#')[0];
                let base = if doc == "README.md" { "" } else { "docs/" };
                let local = if base.len > 0 && starts_with(file,"../") { str(file[3..]) } else { str(base,file) };
                if !file_exists(local) { abort(str("Missing link ",doc," ",file)); }
            }
        }
        for i in source.len {
            if source[i] != '"' && source[i] != '\'' && source[i] != '`' { continue; }
            if !starts_with(source[i+1..],"ink/") { continue; }
            var end = i+5;
            while end < source.len && (ascii::is_alnum(source[end]) || source[end] == '_' || source[end] == '/') { end += 1; }
            if end == i+5 { continue; }
            let name = source[i+5..end];
            if ends_with(name,"/") { present(all_files,str("\nlib/",name)); }
            else { present(all_files,str("\nlib/",name,".sq\n")); }
        }
        let blocks = split(source,"```squid\n");
        for snippet in blocks[1..] {
            let end = find(snippet,"\n```");
            assert(end >= 0);
            count += 1;
            save(str(dir,"/doc",count,".sq"),snippet[..end+1]);
        }
    }
    assert(count == 9);
}

fn test_pack(dir: const u8[:]) {
    assert(pack(dir,false));
    assert(!pack(dir,false));
    assert(pack(dir,true));
    let examples = str(dir,"/examples");
    for path in split(package_files(),'\n') {
        if starts_with(path,"examples/") {
            save(str(dir,"/",path),replace_all(load(path),"ink/","kit/"));
        }
    }
    assert(is_dir(examples));
}

// Check numeric postconditions on the real compiled consumer's output.
fn check_result(entry: const u8[:], text: const u8[:]) {
    var v: f64[>..] = [];
    for s in split(trim(text),' ') {
        if s.len == 0 { continue; }
        let value,ok = parse_flt(s);
        assert(ok && is_finite_f64(value));
        v.push(value);
    }
    if entry == "orbit" {
        assert(v.len == 3 && abs(v[0]+1.0) <= 1e-6 && abs(v[1]) <= 1e-6 && abs(v[2]) <= 1e-6);
    } else if entry == "fall" { assert(v[0] > 9.9 && v[0] < 10.0); }
    else if entry == "advance" {
        assert(v[0] < 10.0 && v[1] >= v[0] && v[1] <= 10.0);
        assert(v[4] == 0.0 && v[5] == 3.0 && abs(v[5]/60.0+v[3]+v[4]-0.05) <= 1e-6);
    } else if entry == "sample" { assert(v[1] == 20.0); }
    else if entry == "route" { assert(v[0] == 7.0); }
    else if entry == "pendulum" { assert(abs(v[2]-1.0) <= 0.002); }
    else if entry == "move" {
        assert(v.len == 3 && abs(v[0]-2.0) <= 1e-6 && abs(v[1]-4.0) <= 1e-6 && abs(v[2]-6.0) <= 1e-6);
    } else if entry == "edit_and_play" {
        assert(v[0] == 2.0 && v[1] == 1.0 && v[2] > 2.0 && v[2] < 3.0);
        assert(abs(v[3]-5.0) <= 1e-5 && abs(v[4]-1.0) <= 1e-5 && is_finite_f64(v[5]));
    } else if entry == "two_peers" {
        assert(v.len == 5 && v[4] == 1.0);
        for player in 2 {
            var sum: i64 = 0;
            for i in 38 { sum += (i*(player+2))%5; }
            assert(v[player] == sum && v[player+2] == sum);
        }
    } else { abort(str("Unknown witness ",entry)); }
}
