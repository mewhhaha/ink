namespace gen;
import generate_common;

// The Squid compiler checks the complete source. This scanner only extracts
// structure for codec declarations and preserves the spelling of field types.
struct Token { start: i64, end: i64, text: const u8[:] }
struct Field {
    name: const u8[:],
    ty: const u8[:],
    id: i64 = -1,
    position: i64 = -1,
}
enum Payload { Empty, Scalar, Product, Record }
struct Variant {
    name: const u8[:],
    payload: Payload,
    fields: Field[:],
    tag: i64 = -1,
}
struct Shape {
    name: const u8[:],
    params: const u8[:][:],
    variants: Variant[:],
    version: i64 = -1,
    key: i64 = -1,
    capacity: i64 = 0,
    visiting: bool = false,
    done: bool = false,
}
root struct Model {
    shapes: Shape[>..] = [],
    params: const u8[:][>..] = [],
    variants: Variant[>..] = [],
    fields: Field[>..] = [],
    numbers: u8[>..] = [],
}

fn word(c: u8) -> bool { c == '_' || ascii::is_alnum(c) }

fn has_word(text: const u8[:], name: const u8[:]) -> bool {
    var i = 0;
    while i < text.len {
        if !word(text[i]) { i++; continue; }
        let start = i;
        while i < text.len && word(text[i]) { i++; }
        if text[start..i] == name { return true; }
    }
    return false;
}

fn tokens(source: const u8[:], out: Token[>..]&) -> bool {
    var i = 0;
    while i < source.len {
        let start = i;
        let ch = source[i];
        i++;
        if is_space(ch) { continue; }
        if ch == '/' && i < source.len && source[i] == '/' {
            while i < source.len && source[i] != '\n' { i++; }
            continue;
        }
        if ch == '/' && i < source.len && source[i] == '*' {
            i++;
            var depth = 1;
            while depth > 0 {
                if i + 1 >= source.len { return false; }
                let pair = source[i..i+2];
                if pair == "/*" { depth++; i += 2; }
                else if pair == "*/" { depth--; i += 2; }
                else { i++; }
            }
            continue;
        }
        if ch == '"' {
            while i < source.len && source[i] != '"' {
                if source[i] == '\\' { i++; }
                i++;
            }
            if i >= source.len { return false; }
            i++;
        } else if word(ch) {
            while i < source.len && word(source[i]) { i++; }
        }
        out.push(Token { start, i, source[start..i] });
    }
    return true;
}

fn nest(token: const u8[:]) -> i64 {
    if token == "(" || token == "[" || token == "{" { return 1; }
    if token == ")" || token == "]" || token == "}" { return -1; }
    return 0;
}

fn declaration(t: const Token[:], i: i64) -> bool {
    let v = t[i].text;
    if v == "#" && i + 1 < t.len && t[i].end == t[i+1].start {
        let d = t[i+1].text;
        return d == "entry" || d == "kernel" || d == "process";
    }
    return v == "type" || v == "const" || v == "func" || v == "io" || v == "impl" || v == "import" || v == "export";
}

fn boundary(t: const Token[:], start: i64, delimiter: const u8[:]) -> i64 {
    var depth = 0;
    for i in start..t.len {
        if depth == 0 && (t[i].text == delimiter || declaration(t, i)) { return i; }
        depth += nest(t[i].text);
        if depth < 0 { return -1; }
    }
    if depth != 0 { return -1; }
    return t.len;
}

fn constructor(model: Model&, source: const u8[:], t: const Token[:]) -> bool {
    if t.len < 2 || t[0].text != "$" || !local(t[1].text) { return false; }
    let body = t[2..];
    let start = model.fields.len;
    var payload = Payload.Empty;
    if body.len != 0 {
        payload = Payload.Scalar;
        if body[0].text == "{" {
            if body[body.len-1].text != "}" { return false; }
            payload = Payload.Record;
        } else if body[0].text == "(" && body[body.len-1].text == ")" &&
            boundary(body[1..body.len-1], 0, ",") < body.len-2 {
            payload = Payload.Product;
        }
        var i = 0;
        var end = body.len;
        if payload != Payload.Scalar { i++; end--; }
        while i < end {
            var next = end;
            if payload != Payload.Scalar { next = boundary(body[..end], i, ","); }
            if next <= i { return false; }
            let pos = model.fields.len - start;
            let name: const u8[:] = if payload == Payload.Record {
                if next - i < 3 || !local(body[i].text) || body[i+1].text != ":" { return false; }
                i += 2;
                body[i-2].text
            } else {
                let offset = model.numbers.len;
                format(model.numbers, pos);
                model.numbers[offset..]
            };
            let ty = source[body[i].start..body[next-1].end];
            model.fields.push(Field { name: name, ty: ty, position: pos, .. });
            i = next + 1;
        }
    }
    model.variants.push(Variant { t[1].text, payload, model.fields[start..], .. });
    return true;
}

fn shapes(model: Model&, source: const u8[:]) -> bool {
    var t: Token[>..] = [];
    if !tokens(source, t) { return false; }
    var i = 0;
    var depth = 0;
    while i < t.len {
        let text = t[i].text;
        i++;
        if depth != 0 || text != "type" { depth += nest(text); continue; }
        if i >= t.len { return false; }
        let name = t[i].text;
        var p = i+1;
        while p < t.len && t[p].text != "is" { p++; }
        if p+2 >= t.len || t[p+1].text != "data" || t[p+2].text != "=" { continue; }
        for previous in model.shapes { if previous.name == name { return false; } }
        let params = model.params.len;
        for param in t[i+1..p] { if local(param.text) { model.params.push(param.text); } }
        let start = model.variants.len;
        i = p + 3;
        if i < t.len && t[i].text == "|" { i++; }
        loop {
            let end = boundary(t, i, "|");
            if end < i || !constructor(model, source, t[i..end]) { return false; }
            i = end;
            if i >= t.len || t[i].text != "|" { break; }
            i++;
        }
        model.shapes.push(Shape { name, model.params[params..], model.variants[start..], .. });
    }
    return depth == 0;
}

fn snake(name: const u8[:]) -> u8[>..] {
    var out: u8[>..] = [];
    for c, i in name {
        if i > 0 && c >= 'A' && c <= 'Z' {
            let prev = name[i-1];
            let acronym = i+1 < name.len && name[i+1] >= 'a' && name[i+1] <= 'z' && prev >= 'A' && prev <= 'Z';
            if acronym || ascii::is_digit(prev) || (prev >= 'a' && prev <= 'z') { out.push('_'); }
        }
        if c >= 'A' && c <= 'Z' { out.push(c + 32); } else { out.push(c); }
    }
    return out;
}

fn argument(out: u8[>..]&, ty: const u8[:]) {
    if local(ty) { out.append(ty); }
    else { format(out, "(", ty, ")"); }
}

fn signature(shape: Shape, head: u8[>..]&, req: u8[>..]&) {
    if shape.params.len == 0 { head.append(shape.name); return; }
    format(head, "(", shape.name, " ");
    if shape.params.len > 1 { head.push('['); }
    join(head, shape.params, ", ");
    if shape.params.len > 1 { head.push(']'); }
    head.push(')');
    var required: const u8[:][>..] = [];
    required.append(shape.params);
    for v in shape.variants {
        for f in v.fields {
            for p in shape.params {
                if has_word(f.ty, p) && !contains(required[..], f.ty) { required.push(f.ty); }
            }
        }
    }
    req.append(" where { ");
    for ty, i in required {
        comma(req, i);
        req.append("_derive_codec.Codec ");
        argument(req, ty);
    }
    req.append(" }");
}

fn pattern(out: u8[>..]&, v: Variant, prefix: const u8[:]) {
    format(out, "$", v.name);
    if v.payload == Payload.Empty { return; }
    if v.payload == Payload.Scalar { format(out, " ", prefix, "0"); return; }
    let record = v.payload == Payload.Record;
    if record { out.append(" { "); } else { out.append(" ("); }
    for i in v.fields.len {
        comma(out, i);
        if record {
            for f in v.fields { if f.position == i { format(out, f.name, ": "); break; } }
        }
        format(out, prefix, i);
    }
    if record { out.append(" }"); } else { out.push(')'); }
}
