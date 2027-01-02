namespace gen;

import generate_jobs;

fn require(ok: bool, message: const u8[:]) {
    if !ok {
        write_stderr(str("Generator test failed: ", message, "\n"));
        exit(1);
    }
}

fn replaced(text: const u8[:], old: const u8[:], replacement: const u8[:]) -> u8[>..] {
    var out: u8[>..] = [];
    format_replaced(out, text, old, replacement);
    require(text != out[..], str("Could not replace ", old));
    return out;
}

fn load(name: const u8[:]) -> u8[>..] {
    var out: u8[>..] = [];
    require(read_file(name, out), name);
    return out;
}

fn check_jobs(project: Project) {
    var error: u8[>..] = [];
    let config = str(project.scratch, "/jobs.json");
    let model = str(project.scratch, "/model.sq");
    let output = str(project.scratch, "/derived.sq");
    let schema = str(project.scratch, "/schema.json");
    var job = str("{\"jobs\":[{\"kind\":\"codec\",\"source\":");
    json::format_string(job, model);
    job.append(",\"output\":");
    json::format_string(job, output);
    job.append(",\"schema\":");
    json::format_string(job, schema);
    job.append("}]}");
    require(write_file(config, job), config);
    let declaration = "type Flag is data = $Flag { enabled: Bool, count: U32 }\n";
    require(write_file(model, declaration), model);
    require(write_file(schema, "{\"types\":{\"Flag\":{\"key\":1,\"version\":1,\"variants\":{\"Flag\":{\"tag\":1,\"fields\":{\"enabled\":1,\"count\":2}}}}}}"), schema);
    require(write_file(output, "sentinel"), output);
    require(!generate(project, config, false, true, error) && starts_with(error, "Stale generated file"), "stale output");
    require(load(output)[..] == "sentinel", "check mode wrote output");
    error.clear();
    require(generate(project, config, true, true, error), error);
    let generated = load(output);
    require(generate(project, config, false, true, error), error);
    require(write_file(model, replaced(declaration, "Bool", "DoesNotExist")), model);
    var negative = project;
    negative.quiet = true;
    require(!generate(negative, config, true, true, error) && ends_with(error, "Invalid model"), "invalid input");
    require(load(output)[..] == generated[..], "invalid model replaced output");
}

fn check_shapes() {
    var m = Model {};
    let text = str("// type Wrong is data = #Wrong\n/* type AlsoWrong is data = $Wrong /* nested */ */\n",
        "const text = \"type Fake is data = #Fake { field: U32 }\"\n",
        "type Box T is data = $Box { payload: T, }\n",
        "type Pair is data = $Pair (F32, U32) | $Nothing\n",
        "type Nested is data = $Nested { items: Array (Array U32), size: U32 }\n");
    require(shapes(m, text) && m.shapes.len == 3, "comments and strings");
    require(m.shapes[0].params.len == 1 && m.shapes[0].params[0] == "T", "type parameters");
    let pair = m.shapes[1].variants[0];
    require(pair.payload == Payload.Product && pair.fields[1].ty == "U32", "product payload");
    require(m.shapes[2].variants[0].fields[0].ty == "Array (Array U32)", "nested type");
    for bad in ["/* unterminated", "type X is data = $X { x: U32", "type X is data = $X }", "type X is data = func x => return x"] {
        var invalid = Model {};
        require(!shapes(invalid, bad), bad);
    }
}

fn check_helpers() {
    let source = "type ActorObservation is data = $ActorObservation { id: U32 }\ntype HTTPState is data = $HTTPState { ready: Bool }";
    let schema = "{\"types\":{\"ActorObservation\":{\"version\":1,\"key\":1,\"variants\":{\"ActorObservation\":{\"tag\":0,\"fields\":{\"id\":0}}}},\"HTTPState\":{\"version\":1,\"key\":2,\"variants\":{\"HTTPState\":{\"tag\":0,\"fields\":{\"ready\":0}}}}}}";
    var d = Documents {};
    var code: u8[>..] = [];
    var manifest: u8[>..] = [];
    let problem = codec(source, parse(d, schema), null, true, code, manifest);
    require(problem.len == 0, problem);
    for name in ["actor_observation", "http_state"] {
        for suffix in ["codec", "words", "descriptor"] {
            require(find(code, str("func ", name, "_", suffix, " ")) >= 0, suffix);
        }
        for suffix in ["encode", "decode"] {
            for prefix in ["func ", "=> "] {
                require(find(code, str(prefix, "_derive_", name, "_", suffix, " ")) >= 0, suffix);
            }
        }
    }
    for line in split(code, '\n') {
        if starts_with(line, "func ") {
            require(line[5] == '_' || (line[5] >= 'a' && line[5] <= 'z'), line);
        }
    }
}

fn reject_behavior(text: const u8[:], selector: bool) {
    var d = Documents {};
    var code: u8[>..] = [];
    require(behavior(parse(d, text), selector, code).len > 0, text);
}

fn check_behavior(project: Project) {
    var error: u8[>..] = [];
    require(generate(project, "tools/generate.json", false, true, error), error);
    let json = load("tests/fixtures/behavior/graph.json");
    reject_behavior(replaced(json, "\"entry\": 10", "\"entry\": 999"), false);
    reject_behavior(replaced(json, "\"version\": 7", "\"version\": -1"), false);
    reject_behavior(replaced(json, "\"id\": 20", "\"id\": 10"), false);
    reject_behavior(replaced(json, "\"seconds\": 0.25", "\"seconds\": 1e100"), false);
    reject_behavior(replaced(json, "\"owner\": 45", "\"owner\": 10"), false);
    reject_behavior(replaced(json, "\"nodes\": [", "\"nodes\": [0,"), false);
}

let decision = "{\"name\":\"decision\",\"version\":1,\"entry\":0,\"local\":\"U32\",\"action\":\"U32\",\"condition\":\"U32\",\"act\":\"act\",\"ready\":\"ready\",\"cleanup\":\"cleanup\",\"nodes\":[";
fn reject_selectors() {
    for node in ["{\"id\":0,\"kind\":\"stop\"}", "{\"id\":0,\"kind\":\"choose\",\"condition\":\"0\",\"yes\":0,\"no\":0}",
        "{\"id\":0,\"kind\":\"delay\",\"seconds\":0.1,\"next\":0}", "{\"id\":0,\"kind\":\"act\",\"action\":\"7\",\"next\":0}"] {
        reject_behavior(str(decision, node, "]}"), true);
    }
    var deep = str(decision);
    for i in 65 {
        format(deep, "{\"id\":", i, ",\"kind\":\"choose\",\"condition\":\"0\",\"yes\":", i+1, ",\"no\":65},");
    }
    deep.append("{\"id\":65,\"kind\":\"act\",\"action\":\"7\",\"next\":66},{\"id\":66,\"kind\":\"stop\"}]}");
    reject_behavior(deep, true);
}

fn reject_flow(text: const u8[:]) {
    var d = Documents {};
    var out: u8[>..] = [];
    var manifest: u8[>..] = [];
    require(dataflow(parse(d, text), out, manifest).len > 0, text);
}

fn check_flow(project: Project) -> u8[>..] {
    let graph = "{\"name\":\"prepared\",\"input\":{\"name\":\"snapshot\",\"type\":\"U32\"},\"result\":\"U32\",\"steps\":[{\"id\":\"joined\",\"call\":\"sum\",\"args\":[\"a\",\"b\"]},{\"id\":\"a\",\"call\":\"twice\",\"args\":[\"snapshot\"]},{\"id\":\"b\",\"call\":\"next\",\"args\":[\"snapshot\"]}],\"finish\":{\"call\":\"identity\",\"args\":[\"joined\"]}}";
    reject_flow(replaced(graph, "\"steps\":[", "\"steps\":[{\"id\":\"joined\",\"call\":\"sum\",\"args\":[\"a\",\"b\"]},"));
    reject_flow(replaced(graph, "\"steps\":[", "\"steps\":[{\"id\":\"extra\",\"call\":\"twice\",\"args\":[\"snapshot\"]},"));
    reject_flow(replaced(graph, "[\"joined\"]", "[\"unknown\"]"));
    reject_flow(replaced(graph, "[\"snapshot\"]", "[\"joined\"]"));
    reject_flow(replaced(graph, "[\"joined\"]", "[\"(panic)\"]"));
    var code: u8[>..] = [];
    var manifest: u8[>..] = [];
    var d = Documents {};
    let problem = dataflow(parse(d, graph), code, manifest);
    require(problem.len == 0, problem);
    require(equal(parse(d, manifest), parse(d, "{\"dependencies\":[[1,2],[],[]],\"waves\":[[1,2],[0]]}")), "dataflow dependencies");
    let helpers = "func next (x: U32) => return x + 1\nfunc sum (a: U32) -> (b: U32) => return a + b\n";
    let effect = str("type Observed is effect = U32 -> U32\nfunc twice (x: U32) => return use Observed x\n", helpers, code,
        "\nio run (x: U32) => return do (@effect.provider Observed (func n => return n)):\n  return prepared x\n");
    let path = "tests/native_effectful.sq";
    require(compile(project, path, [File { path, effect[..] }], "", "let_effect"), "effectful dataflow");
    return str("func twice (x: U32) => return x * 2\n", helpers, code, "\nio const run = prepared\n");
}

fn fixture(project: Project, source: const u8[:]) {
    let name = "tests/native_generated.sq";
    require(compile(project, name, [File { name, source }], str(project.scratch, "/module.wasm")), "fixture");
}

fn batch(project: Project, signature: const u8[:], arguments: const u8[:]) -> u8[>..] {
    require(write_file(str(project.scratch, "/args"), arguments), "write arguments");
    write_stdout(str("batch ", signature, "\n"));
    flush_stdout();
    var status: u8[>..] = [];
    require(read_line(status) && trim(status) == "ok", signature);
    return load(str(project.scratch, "/result"));
}

fn check_selector(project: Project) {
    reject_selectors();
    let graph = str(decision,
        "{\"id\":0,\"kind\":\"choose\",\"condition\":\"0\",\"yes\":1,\"no\":2},",
        "{\"id\":1,\"kind\":\"choose\",\"condition\":\"0\",\"yes\":3,\"no\":99},",
        "{\"id\":2,\"kind\":\"choose\",\"condition\":\"1\",\"yes\":4,\"no\":5},",
        "{\"id\":99,\"kind\":\"choose\",\"condition\":\"99\",\"yes\":3,\"no\":4},",
        "{\"id\":3,\"kind\":\"act\",\"action\":\"7\",\"next\":10},",
        "{\"id\":4,\"kind\":\"act\",\"action\":\"11\",\"next\":10},",
        "{\"id\":5,\"kind\":\"act\",\"action\":\"13\",\"next\":10},",
        "{\"id\":10,\"kind\":\"stop\"}]}");
    var d = Documents {};
    var code = str("import * as _behavior from \"ink/behavior\"\n",
        "func ready (condition: U32) -> (local: U32) => if condition == 99 then @panic \"unreachable condition was evaluated\" else (local >> condition) & 1 != 0\n",
        "func act (action: U32) -> (tick: _behavior.Tick) -> (_: U32) => $_behavior.Done { local: action, remaining: tick.seconds }\n",
        "func cleanup (_: U32) -> (local: U32) => local\n");
    let problem = behavior(parse(d, graph), true, code);
    require(problem.len == 0, problem);
    code.append("io const selected = decision_select\nio resumable (local: U32) =>\n  let frames: #[_behavior.Frame] = #[]\n  let visited: #[U32] = #[]\n  let (found, _) = decision_advance (_behavior.start decision_program local) frames visited 0.0 16 0\n  let $Just result = found else:\n    return @panic \"graph failed\"\n  return result.state.local\n");
    fixture(project, code);
    var inputs: u8[>..] = [];
    var expected: u8[>..] = [];
    for i in 1024 {
        format(inputs, i, "\n");
        if i & 1 != 0 { expected.append("7\n"); }
        else if i & 2 != 0 { expected.append("11\n"); }
        else { expected.append("13\n"); }
    }
    for signature in ["selected u32 u32", "resumable u32 u32"] {
        require(batch(project, signature, inputs)[..] == expected[..], signature);
    }
}

fn flow_results(project: Project) {
    let flow = check_flow(project);
    fixture(project, flow);
    var inputs: u8[>..] = [];
    var expected: u8[>..] = [];
    for i in 1024 {
        format(inputs, i, "\n");
        format(expected, i*3 + 1, "\n");
    }
    require(batch(project, "run u32 u32", inputs)[..] == expected[..], "dataflow results");
}

fn check_primitives(project: Project) {
    let source = "type Primitives is data = $Primitives { flag: Bool, value: F32, id: U32 }\n";
    let schema = "{\"types\":{\"Primitives\":{\"version\":1,\"key\":7,\"variants\":{\"Primitives\":{\"tag\":1,\"fields\":{\"flag\":30,\"value\":10,\"id\":20}}}}}}";
    var d = Documents {};
    var code: u8[>..] = [];
    var manifest: u8[>..] = [];
    let problem = codec(source, parse(d, schema), null, true, code, manifest);
    require(problem.len == 0, problem);
    code.append("\nio encode (flag: U32) => _derive_codec.encode ($Primitives {flag: flag != 0, value: -0.0, id: 4294967295})\nio decode (words: #[U32]) =>\n  let result: Maybe Primitives = _derive_codec.Codec.decode words\n  let $Just value = result else:\n    return #[]\n  return _derive_codec.encode value\n");
    fixture(project, code);
    let valid = "1 1 3 10 1 2147483648 20 1 4294967295 30 1 0\n1 1 3 10 1 2147483648 20 1 4294967295 30 1 1\n";
    require(batch(project, "encode u32 words", "0\n1\n")[..] == valid, "primitive encoding");
    var inputs = str(valid);
    var expected = str(valid);
    for flag in 2 {
        let lanes = [1, 1, 3, 10, 1, 0x80000000, 20, 1, 0xffffffff, 30, 1, flag];
        for pair in [[11,2], [11,0xffffffff], [5,0x7fc00001], [5,0x7f800000], [4,2], [9,20]] {
            var broken = lanes;
            broken[pair[0]] = pair[1];
            for v in broken { format(inputs, v, " "); }
            inputs.push('\n');
            expected.push('\n');
        }
    }
    require(batch(project, "decode words words", inputs)[..] == expected[..], "primitive decoding");
}

let model_path = "tests/fixtures/derived/model.sq";
let schema_path = "tests/fixtures/derived/schema.json";
let previous_path = "tests/fixtures/derived/published.json";
let derived_path = "tests/fixtures/derived/model_derived.sq";

fn derived(project: Project, model: const u8[:], specialized: bool, exact: bool) {
    var d = Documents {};
    let schema = read(d, schema_path);
    let previous = read(d, previous_path);
    var code: u8[>..] = [];
    var manifest: u8[>..] = [];
    let problem = codec(model, schema, previous, specialized, code, manifest);
    require(problem.len == 0, problem);
    require(load(previous_path)[..] == manifest[..], "layout drift");
    if exact { require(load(derived_path)[..] == code[..], "generated codec drift"); }
    require(compile(project, "tests/codec.sq", [File { derived_path, code[..] }], str(project.scratch, "/module.wasm")), "generated codec");
}

fn check_reorder(project: Project) {
    let model = load(model_path);
    let reordered = replaced(model,
        "  ring: U32,\n  sector: U32,\n  kind: U32,\n  age: F32,\n  work: U32,\n  impact: F32,\n  delivered: U32,",
        "  delivered: U32,\n  impact: F32,\n  work: U32,\n  age: F32,\n  kind: U32,\n  sector: U32,\n  ring: U32,");
    derived(project, model, true, true);
    let expected = batch(project, "encoded u32 words", "4294967295\n");
    derived(project, reordered, true, false);
    require(batch(project, "encoded u32 words", "4294967295\n")[..] == expected[..], "field reordering changed encoded data");
    let changed = replaced(load(schema_path), "\"kind\": 30", "\"kind\": 31");
    var d = Documents {};
    var code: u8[>..] = [];
    var manifest: u8[>..] = [];
    let problem = codec(model, parse(d, changed), read(d, previous_path), true, code, manifest);
    require(problem == "Layout changed without a codec version change", "layout version guard");
}

fn check_corrupt(project: Project) {
    let model = load(model_path);
    let choices = "0\n1\n2\n3\n4\n";
    derived(project, model, true, true);
    let saved = batch(project, "sample_words u32 words", choices);
    let rows = split(trim(saved), '\n');
    require(rows.len == 5, "codec samples");
    var packets: u8[>..] = [];
    for sample, choice in rows {
        let fields = split(sample, ' ');
        format(packets, choice, " ", sample, "\n", choice, " ", sample, " 0\n");
        for i in fields.len {
            format(packets, choice);
            for f in fields[..i] { format(packets, " ", f); }
            packets.push('\n');
            for value in [0, 1, 0x7f800000, 0xffffffff] {
                format(packets, choice);
                for f, j in fields {
                    if i == j { format(packets, " ", value); }
                    else { format(packets, " ", f); }
                }
                packets.push('\n');
            }
        }
    }
    let expected = batch(project, "read_sample words words", packets);
    require(count(expected[..]) { it == '\n' } == count(packets[..]) { it == '\n' }, "missing sample results");
    derived(project, model, false, false);
    require(batch(project, "sample_words u32 words", choices)[..] == saved[..], "generic encoding");
    require(batch(project, "read_sample words words", packets)[..] == expected[..], "generic decoding");
}

fn test(project: Project) {
    var filter: u8[>..] = [];
    let _ = env("PEN_TEST_FILTER", filter);
    let names = [
        "generate::shapes::tests::structural_extraction_ignores_comments_strings_and_nested_type_punctuation",
        "generate::codec::tests::generated_helpers_use_lowercase_snake_case",
        "generation_tests::selectors_preserve_lazy_branches_and_reject_nonselectors",
        "generation_tests::behavior_generation_matches_checked_fixture_and_validates_graphs",
        "generation_tests::dataflow_dependency_order_results_and_effect_rejection",
        "generation_tests::codec_generation_reproducible_layout_stable_and_reordering_preserves_words",
        "generation_tests::specialized_codecs_agree_with_generic_framing_for_corrupt_inputs",
        "generation_tests::primitive_codec_booleans_full_ids_negative_zero_and_invalid_words",
        "cli::tests::generation_checks_without_writing_and_rejects_invalid_models",
    ];
    for name, i in names {
        if filter.len > 0 && find(name, filter) < 0 { continue; }
        match i {
            0 => check_shapes(),
            1 => check_helpers(),
            2 => check_selector(project),
            3 => check_behavior(project),
            4 => flow_results(project),
            5 => check_reorder(project),
            6 => check_corrupt(project),
            7 => check_primitives(project),
            _ => check_jobs(project),
        }
        write_stderr(str("ok ", name, "\n"));
    }
}
