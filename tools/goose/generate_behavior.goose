namespace gen;

import generate_common;

struct Node {
    id: i64,
    kind: const u8[:],
    action: const u8[:],
    condition: const u8[:],
    next: i64,
    yes: i64,
    no: i64,
    count: i64,
    body: i64,
    owner: i64,
    seconds: f64,
    height: i64 = -1,
}

fn index(nodes: const Node[:], id: i64) -> i64 {
    var lo = 0;
    var hi = nodes.len;
    while lo < hi {
        let mid = (lo + hi) / 2;
        if nodes[mid].id < id { lo = mid + 1; }
        else { hi = mid; }
    }
    if lo < nodes.len && nodes[lo].id == id { return lo; }
    return -1;
}

fn advance(out: u8[>..]&, indent: const u8[:], next: const u8[:]) {
    format(out, indent, "step := ", next, "\n", indent, "age := 0.0\n", indent, "transitions := self + 1");
}

fn arm(nodes: const Node[:], n: Node, g: json::Node?, authored: u8[>..]&, out: u8[>..]&) -> const u8[:] {
    let k = n.kind;
    if k == "act" || k == "delay" || k == "until" || k == "repeat" {
        if index(nodes, n.next) < 0 { return "Missing graph target"; }
    }
    if (k == "choose" || k == "until") && trim(n.condition).len == 0 { return "Missing condition expression"; }
    let ready = string(g, "ready");
    format(out, "      ", n.id, " => do:\n        visited := @storage.push self ", n.id, "\n");
    authored.append("_behavior.");
    if k == "act" {
        if trim(n.action).len == 0 { return "Missing action expression"; }
        format(authored, "action ", n.id, " (", n.action, ") ", n.next);
        format(out, "        let outcome = ", string(g, "act"), " (", n.action, ") ($_behavior.Tick { seconds: remaining, elapsed: age }) local_value\n",
            "        case outcome of\n          $_behavior.Done { local, remaining: left } => do:\n",
            "            if not (is_finite left) or left < 0.0 or left > remaining:\n              invalid := true\n              waiting := true\n",
            "            else:\n              local_value := local\n              remaining := left\n");
        advance(out, "              ", str(n.next));
        format(out, "\n          $_behavior.Waiting { local, reason } => do:\n            local_value := local\n            age := elapsed\n",
            "            remaining := 0.0\n            status := $_behavior.Action reason\n            waiting := true\n",
            "          $_behavior.Abort { local, reason } => do:\n            local_value := ", string(g, "cleanup"),
            " reason local\n            frames := @storage.truncate self 0\n            status := $_behavior.Interrupted reason");
    } else if k == "delay" {
        if !(n.seconds >= 0.0 && n.seconds <= 3.4028235677973362e38) { return "Invalid delay"; }
        var seconds: u8[>..] = [];
        json::format_number(seconds, n.seconds);
        format(authored, "wait ", n.id, " ", seconds, " ", n.next);
        format(out, "        remaining := max 0.0 (elapsed - ", seconds, ")\n        if elapsed >= ", seconds, ":\n");
        advance(out, "          ", str(n.next));
        out.append("\n        else:\n          age := elapsed\n          status := $_behavior.Time\n          waiting := true");
    } else if k == "until" {
        format(authored, "until ", n.id, " (", n.condition, ") ", n.next);
        format(out, "        if ", ready, " (", n.condition, ") local_value:\n");
        advance(out, "          ", str(n.next));
        out.append("\n        else:\n          age := elapsed\n          remaining := 0.0\n          status := $_behavior.Condition\n          waiting := true");
    } else if k == "choose" {
        if index(nodes, n.yes) < 0 || index(nodes, n.no) < 0 { return "Missing choice target"; }
        format(authored, "branch ", n.id, " (", n.condition, ") ", n.yes, " ", n.no);
        advance(out, "        ", str("if ", ready, " (", n.condition, ") local_value then ", n.yes, " else ", n.no));
    } else if k == "repeat" {
        if index(nodes, n.body) < 0 || n.count < 0 { return "Invalid repeat"; }
        format(authored, "repeat ", n.id, " ", n.count, " ", n.body, " ", n.next);
        if n.count == 0 { advance(out, "        ", str(n.next)); }
        else {
            format(out, "        if frames.length >= max_frames:\n          status := $_behavior.StackFull\n          waiting := true\n",
                "        else:\n          frames := @storage.push self {owner: ", n.id, ", remaining: ", n.count, "}\n");
            advance(out, "          ", str(n.body));
        }
    } else if k == "again" {
        let owner = index(nodes, n.owner);
        if owner < 0 || nodes[owner].kind != "repeat" { return "Again owner must be Repeat"; }
        format(authored, "again ", n.id, " ", n.owner);
        format(out, "        if frames.length == 0:\n          invalid := true\n          waiting := true\n        else:\n",
            "          let at = frames.length - 1\n          let frame = frames[at]\n          if frame.owner != ", n.owner, ":\n",
            "            invalid := true\n            waiting := true\n          else:\n            if frame.remaining > 1:\n",
            "              frame.remaining := self - 1\n              frames[at] := frame\n              step := ", nodes[owner].body, "\n",
            "            else:\n              frames := @storage.truncate self at\n              step := ", nodes[owner].next, "\n",
            "            age := 0.0\n            transitions := self + 1");
    } else if k == "stop" {
        format(authored, "stop ", n.id);
        out.append("        status := $_behavior.Finished\n        frames := @storage.truncate self 0");
    } else { return "Unknown behavior operation"; }
    return "";
}

// Emit each shared subgraph only once. Cache its height to check the longest
// path even when another route reaches this node at a greater depth.
recursive fn visit(nodes: Node[:], id: i64, depth: i64, g: json::Node?, out: u8[>..]&) -> i64 {
    let i = index(nodes, id);
    let n = nodes[i];
    if depth > 64 || n.height == -2 { return -1; }
    if n.height >= 0 { return n.height; }
    nodes[i].height = -2;
    var height = 0;
    if n.kind == "choose" {
        let yes = visit(nodes, n.yes, depth + 1, g, out);
        let no = visit(nodes, n.no, depth + 1, g, out);
        if yes < 0 || no < 0 { return -1; }
        height = 1 + max(yes, no);
        if height > 64 { return -1; }
    } else if n.kind != "act" || nodes[index(nodes, n.next)].kind != "stop" { return -1; }
    let prefix = str(string(g, "name"), "_select_node_");
    format(out, "func ", prefix, id, " (local: ", string(g, "local"), ") : ", string(g, "action"), " => ");
    if n.kind == "act" { out.append(n.action); }
    else {
        format(out, "if ", string(g, "ready"), " (", n.condition, ") local then ", prefix, n.yes, " local else ", prefix, n.no, " local");
    }
    out.push('\n');
    nodes[i].height = height;
    return height;
}

fn behavior(g: json::Node?, selector: bool, out: u8[>..]&) -> const u8[:] {
    let name = string(g, "name");
    let version = number(g, "version");
    let entry = number(g, "entry");
    if !local(name) || version < 0 { return "Invalid graph name or version"; }
    for key in ["local", "action", "condition", "act", "ready", "cleanup"] {
        if !qualified(string(g, key)) { return "Invalid graph identifier"; }
    }
    let list = json::member(g, "nodes");
    guard list else { return "Missing graph nodes"; }
    if length(list) <= 0 || (selector && length(list) > 1024) { return "Invalid graph size"; }
    var nodes: Node[>..] = [];
    var n = list.first;
    while n {
        let id = number(n, "id");
        if id < 0 { return "Invalid node ID"; }
        let seconds, ok = json::as_f64(json::member(n, "seconds"));
        let kind = string(n, "kind");
        if kind == "delay" && !ok { return "Missing delay"; }
        nodes.push(Node { id, kind, string(n, "action"), string(n, "condition"), number(n, "next"),
            number(n, "yes"), number(n, "no"), number(n, "count"), number(n, "body"), number(n, "owner"), seconds, .. });
        n .= n.next;
    }
    sort(nodes[..]) { a, b => a.id < b.id };
    if index(nodes, entry) < 0 { return "Missing graph entry"; }
    var authored: u8[>..] = [];
    var arms: u8[>..] = [];
    for node, i in nodes {
        if i > 0 {
            if nodes[i - 1].id == node.id { return "Duplicate graph node"; }
            authored.append(", ");
            arms.push('\n');
        }
        let problem = arm(nodes, node, g, authored, arms);
        if problem.len > 0 { return problem; }
    }
    let template = embed_file("behavior.sq.template");
    var at = 0;
    while at < template.len {
        let start = at;
        while at < template.len && template[at] != '@' { at++; }
        out.append(template[start..at]);
        if at == template.len { break; }
        at++;
        let mark = at;
        while at < template.len && template[at] >= 'A' && template[at] <= 'Z' { at++; }
        if mark == at || at == template.len || template[at] != '@' { out.append(template[mark - 1..at]); continue; }
        let key = template[mark..at];
        at++;
        if key == "NAME" { out.append(name); }
        else if key == "ACTION" { out.append(string(g, "action")); }
        else if key == "CONDITION" { out.append(string(g, "condition")); }
        else if key == "LOCAL" { out.append(string(g, "local")); }
        else if key == "VERSION" { format(out, version); }
        else if key == "ENTRY" { format(out, entry); }
        else if key == "AUTHORED" { out.append(authored); }
        else if key == "ARMS" { out.append(arms); }
        else { return "Unknown behavior template substitution"; }
    }
    if selector {
        if visit(nodes, entry, 0, g, out) < 0 { return "Selector must be acyclic, choose one action then stop within 64 decisions"; }
        format(out, "const ", name, "_select = ", name, "_select_node_", entry, "\n");
    }
    return "";
}
