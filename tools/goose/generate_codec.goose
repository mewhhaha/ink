namespace gen;
import generate_shapes;

fn scalar(ty: const u8[:]) -> const u8[:] {
    if ty == "U32" { return "unsigned"; }
    if ty == "F32" { return "float"; }
    if ty == "Bool" { return "boolean"; }
    return "";
}

fn validate(shape: Shape&, plan: json::Node?) -> const u8[:] {
    shape.version = number(plan, "version");
    shape.key = number(plan, "key");
    if json::member(plan, "capacity") { shape.capacity = number(plan, "capacity"); }
    if shape.version < 0 || shape.version > 0xffffff || shape.key <= 0 || shape.key > 0xffffff ||
        shape.capacity < 0 || shape.capacity > 8388606 { return "Invalid Ink schema integer"; }
    let variants = json::member(plan, "variants");
    if size(variants) != shape.variants.len { return "Unknown or missing variant"; }
    for &v, i in shape.variants {
        let vp = json::member(variants, v.name);
        v.tag = number(vp, "tag");
        if v.tag < 0 || v.tag > 0xffffff { return "Invalid variant tag"; }
        for earlier in shape.variants[..i] { if earlier.tag == v.tag { return "Duplicate variant tag"; } }
        let fields = json::member(vp, "fields");
        if size(fields) != v.fields.len { return "Unknown or missing field"; }
        for &f in v.fields {
            f.id = number(fields, f.name);
            if f.id < 0 || f.id > 0xffffff { return "Invalid field ID"; }
            if has_word(f.ty, "Array") || find(f.ty, "#[") >= 0 { return "Owning collections need flat spans and separate payloads"; }
            if find(f.ty, "->") >= 0 { return "Function field has no structural codec"; }
        }
        sort(v.fields) { a, b => a.id < b.id };
        for f, j in v.fields { if j > 0 && f.id == v.fields[j-1].id { return "Duplicate field ID"; } }
    }
    return "";
}

// Keep a separate order for code emission and for the published manifest.
// The former is topological, the latter always alphabetic.
recursive fn visit_type(types: Shape[:], i: i64, order: i64[>..]&) -> bool {
    if types[i].done { return true; }
    if types[i].visiting { return false; }
    types[i].visiting = true;
    for v in types[i].variants {
        for f in v.fields {
            for other, j in types {
                if has_word(f.ty, other.name) && !visit_type(types, j, order) { return false; }
            }
        }
    }
    types[i].done = true;
    types[i].visiting = false;
    order.push(i);
    return true;
}

fn encode(out: u8[>..]&, v: Variant, version: i64, fixed: bool) {
    out.append("  ");
    pattern(out, v, "v");
    out.append(" => do:\n");
    if fixed {
        format(out, "    return #[", version, ", ", v.tag, ", ", v.fields.len);
        for f in v.fields { format(out, ", ", f.id, ", 1, _derive_codec.", scalar(f.ty), "_word v", f.position); }
        out.append("]\n");
        return;
    }
    for f in v.fields {
        format(out, "    let payload", f.position, " = _derive_codec.encode v", f.position, "\n");
    }
    format(out, "    let out = @array.fill (", 3 + v.fields.len * 2);
    for f in v.fields { format(out, " + payload", f.position, ".length"); }
    format(out, ") 0\n    out[0] := ", version, "\n    out[1] := ", v.tag, "\n    out[2] := ", v.fields.len, "\n    let cursor = 3\n");
    for f, pos in v.fields {
        let i = f.position;
        format(out, "    out[cursor] := ", f.id, "\n    out[cursor + 1] := payload", i, ".length\n",
            "    for index in 0 .. payload", i, ".length:\n      out[cursor + 2 + index] := payload", i, "[index]\n");
        if pos + 1 < v.fields.len { format(out, "    cursor := self + 2 + payload", i, ".length\n"); }
    }
    out.append("    return out\n");
}

fn decode(out: u8[>..]&, v: Variant, fixed: bool) {
    format(out, "  if tag == ", v.tag, ":\n    if count != ", v.fields.len, ":\n      return $Nothing\n");
    if fixed { format(out, "    if words.length != ", 3 + v.fields.len * 3, ":\n      return $Nothing\n"); }
    else { out.append("    let cursor = 3\n"); }
    for f, pos in v.fields {
        let i = f.position;
        if fixed {
            let at = 3 + 3 * pos;
            format(out, "    if words[", at, "] != ", f.id, " or words[", at + 1, "] != 1:\n      return $Nothing\n",
                "    let $Just value", i, " = _derive_codec.", scalar(f.ty), "_from_word words[", at + 2, "] else:\n      return $Nothing\n");
        } else {
            format(out, "    if words.length - cursor < 2:\n      return $Nothing\n    if words[cursor] != ", f.id, ":\n      return $Nothing\n",
                "    let width", pos, " = words[cursor + 1]\n    cursor := self + 2\n",
                "    if width", pos, " > words.length - cursor:\n      return $Nothing\n",
                "    let payload", pos, " = @array.slice words cursor width", pos, "\n    cursor := self + width", pos, "\n",
                "    let decoded", i, ": Maybe ");
            argument(out, f.ty);
            format(out, " = _derive_codec.Codec.decode payload", pos, "\n    let $Just value", i, " = decoded", i, " else:\n      return $Nothing\n");
        }
    }
    if !fixed { out.append("    if cursor != words.length:\n      return $Nothing\n"); }
    out.append("    return $Just (");
    pattern(out, v, "value");
    out.append(")\n");
}

fn span(out: u8[>..]&, labels: i64[>..]&, s: const u8[:]) {
    let start = labels.len;
    each_utf8(s) { cp => labels.push(cp); };
    format(out, "$_ink_codec.Span {start: ", start, ", count: ", labels.len - start, "}");
}

fn emit_descriptor(s: Shape, helper: const u8[:], out: u8[>..]&, labels: i64[>..]&) {
    var variants: u8[>..] = [];
    var count = 0;
    format(out, "const ", s.name, "_fields: #[_ink_codec.Field] = #[");
    for v, i in s.variants {
        let start = count;
        comma(variants, i);
        format(variants, "$_ink_codec.Variant {tag: ", v.tag, ", label: ");
        span(variants, labels, v.name);
        for f in v.fields {
            comma(out, count);
            format(out, "$_ink_codec.Field {id: ", f.id, ", label: ");
            span(out, labels, f.name);
            out.append(", type_name: ");
            span(out, labels, f.ty);
            out.append(", kind: $_ink_codec.");
            if f.ty == "U32" { out.append("Unsigned"); }
            else if f.ty == "F32" { out.append("Float"); }
            else if f.ty == "Bool" { out.append("Boolean"); }
            else { out.append("Encoded"); }
            out.push('}');
            count++;
        }
        format(variants, ", fields: $_ink_codec.Span {start: ", start, ", count: ", count - start, "}}");
    }
    format(out, "]\nconst ", s.name, "_variants: #[_ink_codec.Variant] = #[", variants, "]\n",
        "func ", helper, "_descriptor () => $_ink_codec.Descriptor {version: ", s.version,
        ", variants: &", s.name, "_variants[0..", s.name, "_variants.length], fields: &", s.name,
        "_fields[0..", s.name, "_fields.length], text: &_derive_metadata_text[0.._derive_metadata_text.length]}");
}

fn emit_type(s: Shape, specialize: bool, out: u8[>..]&, labels: i64[>..]&) {
    let helper = snake(s.name);
    let stem = str("_derive_", helper);
    var head: u8[>..] = [];
    var req: u8[>..] = [];
    signature(s, head, req);
    format(out, "\nfunc ", stem, "_encode ");
    if s.params.len == 0 { out.append("value"); }
    else { format(out, "(value: ", head, "): #[U32]", req); }
    out.append(" => case value of\n");
    var decoder: u8[>..] = [];
    for v in s.variants {
        var fixed = true;
        for f in v.fields { if !specialize || scalar(f.ty).len == 0 { fixed = false; } }
        encode(out, v, s.version, fixed);
        decode(decoder, v, fixed);
    }
    format(out, "func ", stem, "_decode (words: #[U32]): Maybe ", head, req, " =>\n",
        "  if words.length < 3 or words[0] != ", s.version, ":\n    return $Nothing\n",
        "  let tag = words[1]\n  let count = words[2]\n", decoder, "  return $Nothing\n",
        "const ", s.name, ".Codec: _derive_codec.Codec ", head, req, " = {\n",
        "  encode: func value => ", stem, "_encode value,\n  decode: func words => ", stem, "_decode words,\n}\n\n");
    format(out, "func ", helper, "_codec migration => _ink_codec.bridge ", s.key, " ", s.version, " ", s.capacity, " ", stem, "_encode ", stem, "_decode migration\n\n",
        "func ", helper, "_words migration => _ink_codec.saved ", s.key, " ", s.version, " ", stem, "_encode ", stem, "_decode migration\n\n");
    sort(s.variants) { a, b => a.tag < b.tag };
    emit_descriptor(s, helper, out, labels);
}

fn layout(s: Shape) -> u8[>..] {
    var out = str("{\"capacity\":", s.capacity, ",\"variants\":[");
    for v, i in s.variants {
        if i > 0 { out.push(','); }
        format(out, "{\"tag\":", v.tag, ",\"fields\":[");
        for f, j in v.fields {
            if j > 0 { out.push(','); }
            format(out, "{\"id\":", f.id, ",\"type\":");
            json::format_string(out, f.ty);
            out.push('}');
        }
        out.append("]}");
    }
    out.append("]}");
    return out;
}

recursive fn equal(a: json::Node?, b: json::Node?) -> bool {
    guard a else { return false; }
    guard b else { return false; }
    if a.val != b.val { return false; }
    var x = a.first;
    var y = b.first;
    while x {
        if size(a) >= 0 { y .= json::member(b, x.key); }
        guard y else { return false; }
        if !equal(x, y) { return false; }
        x .= x.next;
        y .= y.next;
    }
    return true;
}

fn codec(source: const u8[:], schema: json::Node?, published: json::Node?, specialize: bool,
         out: u8[>..]&, manifest: u8[>..]&) -> const u8[:] {
    var model = Model {};
    if !shapes(model, source) { return "Invalid data declaration"; }
    let plans = json::member(schema, "types");
    if size(plans) < 0 { return "Invalid schema"; }
    let previous = json::member(published, "types");
    if published && size(previous) < 0 { return "Invalid published schema"; }
    var types: Shape[>..] = [];
    for shape in model.shapes {
        let plan = json::member(plans, shape.name);
        if !plan { continue; }
        let problem = validate(types.push(shape), plan);
        if problem.len > 0 { return problem; }
    }
    if types.len != size(plans) { return "Missing data declaration"; }
    sort(types[..]) { a, b => compare(a.name, b.name) < 0 };
    var order: i64[>..] = [];
    for s, i in types {
        for earlier in types[..i] { if earlier.key == s.key { return "Duplicate section key"; } }
        if !visit_type(types, i, order) { return "Recursive fields require handwritten codecs"; }
    }
    var body: u8[>..] = [];
    var labels: i64[>..] = [];
    for i in order { emit_type(types[i], specialize, body, labels); }
    manifest.append("{\n  \"types\": {");
    for s, i in types {
        let current = layout(s);
        let old = json::member(previous, s.name);
        if old {
            let version = number(old, "version");
            if version < 0 || s.version < version { return "Invalid or decreased codec version"; }
            if s.key != number(old, "key") { return "Published section key changed"; }
            if s.version == version {
                var d = Documents {};
                if !equal(parse(d, string(old, "layout")), parse(d, current)) { return "Layout changed without a codec version change"; }
            }
        }
        if i > 0 { manifest.push(','); }
        format(manifest, "\n    \"", s.name, "\": {\n      \"version\": ", s.version, ",\n      \"key\": ", s.key, ",\n      \"layout\": ");
        json::format_string(manifest, current);
        manifest.append("\n    }");
    }
    if types.len > 0 { manifest.append("\n  "); }
    manifest.append("}\n}\n");
    format(out, "// Generated by Ink; edit the model and schema inputs.\nimport * as _derive_codec from \"ink/codec\"\n",
        "import * as _ink_codec from \"ink/codec\"\n", source, "\nconst _derive_metadata_text: #[U32] = #[");
    for cp, i in labels { comma(out, i); format(out, cp); }
    out.push(']');
    out.append(body);
    return "";
}
