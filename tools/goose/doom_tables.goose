import doom_assets;

fn thing_name(kind: i64) -> const u8[:] {
    if kind == 3004 { return "POSSA1"; }
    if kind == 9 { return "SPOSA1"; }
    if kind == 3001 { return "TROOA1"; }
    if kind == 3002 || kind == 58 { return "SARGA1"; }
    if kind == 2001 { return "SHOTA0"; }
    if kind == 2002 { return "MGUNA0"; }
    if kind == 2003 { return "LAUNA0"; }
    if kind == 2004 { return "PLASA0"; }
    if kind == 2005 { return "CSAWA0"; }
    if kind == 2006 { return "BFUGA0"; }
    if kind == 2007 { return "CLIPA0"; }
    if kind == 2008 { return "SHELA0"; }
    if kind == 2010 { return "ROCKA0"; }
    if kind == 2046 { return "BROKA0"; }
    if kind == 2047 { return "CELLA0"; }
    if kind == 2048 { return "AMMOA0"; }
    if kind == 2049 { return "SBOXA0"; }
    if kind == 17 { return "CELPA0"; }
    if kind == 8 { return "BPAKA0"; }
    if kind == 2011 { return "STIMA0"; }
    if kind == 2012 { return "MEDIA0"; }
    if kind == 2013 { return "SOULA0"; }
    if kind == 2014 { return "BON1A0"; }
    if kind == 2015 { return "BON2A0"; }
    if kind == 2018 { return "ARM1A0"; }
    if kind == 2019 { return "ARM2A0"; }
    if kind == 2023 { return "PSTRA0"; }
    if kind == 5 { return "BKEYA0"; }
    if kind == 2035 { return "BAR1A0"; }
    if kind == 2028 { return "COLUA0"; }
    if kind == 43 { return "TRE1A0"; }
    if kind == 54 { return "TRE2A0"; }
    if kind == 47 { return "SMITA0"; }
    if kind == 48 { return "ELECA0"; }
    if kind == 10 || kind == 12 { return "PLAYW0"; }
    if kind == 15 { return "PLAYN0"; }
    if kind == 18 { return "POSSL0"; }
    if kind == 19 { return "SPOSL0"; }
    if kind == 20 { return "TROOM0"; }
    if kind == 21 { return "SARGN0"; }
    if kind == 24 { return "POL5A0"; }
    if kind == 26 { return "POL6A0"; }
    if kind == 60 { return "GOR4A0"; }
    return "";
}

fn intern_pic(w: Wad&, name: const u8[:]) -> i64 {
    let id = picture(w,name,0);
    for i in w.compact.len { if w.compact[i] == id { return i; } }
    w.compact.push(id);
    return w.compact.len-1;
}

fn sprite(w: Wad&, prefix: const u8[:], frame: i64) -> i64 {
    var name = str(prefix);
    name.push(('A'+frame) as u8);
    name.push('0');
    if lookup(w,name,0) < 0 { name[name.len-1] = '1'; }
    return intern_pic(w,name);
}

fn packed(x: i64,y: i64) -> i64 { x | (y << 16) }
fn biased(x: i64,y: i64) -> i64 { packed(x+32768,y+32768) }
fn point_word(bytes: const u8[:],i: i64) -> i64 { biased(signed_word(bytes,i),signed_word(bytes,i+2)) }

fn table(out: u8[>..]&, name: const u8[:], entries: i64[>..]&, width: i64) {
    out.append(str("const ",name,": #[U32] = #[\n"));
    for i in entries.len {
        if i%width == 0 { out.append("  "); } else { out.push(' '); }
        format_int(out,entries[i]);
        out.push(',');
        if (i+1)%width == 0 || i+1 == entries.len { out.push('\n'); }
    }
    out.append("]\n\n");
    entries.clear();
}

fn scalar(out: u8[>..]&, name: const u8[:], n: i64) {
    out.append(str("const ",name,": U32 = ",n,"\n"));
}

fn sub_sector(w: const Wad&, i: i64) -> i64 {
    let first = word(w.subs,i*4+2);
    let count = word(w.subs,i*4);
    assert(count > 0 && first+count <= w.segs.len/12);
    let line = word(w.segs,first*12+6);
    let face = word(w.segs,first*12+8);
    assert(face <= 1);
    let side = word(w.lines,line*14+10+face*2);
    return word(w.sides,side*30+28);
}

fn squid_tables(w: Wad&) -> u8[>..] {
    var arrays: u8[>..] = [];
    var values: i64[>..] = [];
    var ids: u8[>..] = [];
    scalar(ids,"pic_white",intern_pic(w,"WHITE"));
    for c in 33..96 { values.push(intern_pic(w,glyph(c))); }
    table(arrays,"font_pics",values,12);
    for name in FACES { values.push(intern_pic(w,name)); }
    table(arrays,"face_pics",values,12);
    scalar(ids,"pic_bkey",intern_pic(w,"BKEYA0"));
    scalar(ids,"pic_clip",intern_pic(w,"CLIPA0"));
    scalar(ids,"pic_shot",intern_pic(w,"SHOTA0"));
    let prefixes = ["PUNG","PISG","SHTG","CHGG","BAL1","BAR1","BEXP","POSS","SPOS","TROO","SARG"];
    let labels = ["weap_pung","weap_pisg","weap_shtg","weap_chgg","bal1_pics","bar1_pics","bexp_pics","poss_pics","spos_pics","troo_pics","sarg_pics"];
    let counts = [2,2,4,2,2,2,5,12,12,13,14];
    for i in prefixes.len {
        if i == 4 {
            scalar(ids,"flash_pisf",sprite(w,"PISF",0));
            scalar(ids,"flash_shtf",sprite(w,"SHTF",0));
            scalar(ids,"flash_chgf",sprite(w,"CHGF",0));
        }
        for f in counts[i] { values.push(sprite(w,prefixes[i],f)); }
        table(arrays,labels[i],values,12);
    }
    let things = records(w,"THINGS",10);
    var objects: i64[>..] = [];
    var start: i64 = -1;
    for i in things.len/10 {
        let at = i*10;
        let kind = word(things,at+6);
        if kind == 1 { start = at; }
        if (word(things,at+8)&18) != 2 { continue; }
        let name = thing_name(kind);
        if name.len == 0 { continue; }
        let id = intern_pic(w,name);
        assert(id <= 65535);
        objects.push(point_word(things,at));
        objects.push(packed(kind,id));
    }
    assert(start >= 0);
    for id in w.compact {
        let p = w.pics[id];
        values.append([packed(p.x,p.y),packed(p.w,p.h),biased(p.left,p.top)]);
    }
    table(arrays,"pic_words",values,9);
    for i in w.verts.len/4 { values.push(point_word(w.verts,i*4)); }
    table(arrays,"vert_words",values,8);
    for i in w.sectors.len/26 {
        let at = i*26;
        let light = clamp(signed_word(w.sectors,at+20),0,255);
        let special = word(w.sectors,at+22);
        let tag = signed_word(w.sectors,at+24);
        assert(special <= 255 && tag >= 0);
        values.push(point_word(w.sectors,at));
        values.push(packed(light | (special << 8),tag));
    }
    table(arrays,"sector_words",values,8);
    for i in w.lines.len/14 {
        let at = i*14;
        let front = word(w.lines,at+10);
        let back = signed_word(w.lines,at+12);
        let a = word(w.sides,front*30+28);
        let b = if back < 0 { 0 } else { word(w.sides,back*30+28)+1 };
        let special = word(w.lines,at+6);
        let tag = word(w.lines,at+8);
        assert(special <= 255 && tag <= 4095);
        values.push(long_word(w.lines,at));
        values.push(packed(a,b));
        values.push((word(w.lines,at+4)&255) | (special << 8) | (tag << 16) | (w.line_slots[i] << 28));
    }
    table(arrays,"line_words",values,9);
    for i in (w.subs.len/4+1)/2 {
        let hi = if i*2+1 < w.subs.len/4 { sub_sector(w,i*2+1) } else { 0 };
        values.push(packed(sub_sector(w,i*2),hi));
    }
    table(arrays,"subsector_words",values,8);
    for i in w.nodes.len/28 {
        values.append([point_word(w.nodes,28*i),point_word(w.nodes,28*i+4),long_word(w.nodes,28*i+24)]);
    }
    table(arrays,"node_words",values,9);
    var out = str("//! Generated Freedoom E1M1 map, BSP, thing, and sprite metric tables.\n",
                  "//! Regenerated deterministically from `tools/assets/freedoom1-e1m1.wad`.\n\n");
    scalar(out,"vertex_count",w.verts.len/4);
    scalar(out,"sector_count",w.sectors.len/26);
    scalar(out,"line_count",w.lines.len/14);
    scalar(out,"subsector_count",w.subs.len/4);
    scalar(out,"node_count",w.nodes.len/28);
    scalar(out,"thing_count",objects.len/2);
    scalar(out,"switch_count",w.switches.len);
    scalar(out,"pic_count",w.compact.len);
    out.append(str("const player_start_x: F32 = ",signed_word(things,start),".0\n"));
    out.append(str("const player_start_y: F32 = ",signed_word(things,start+2),".0\n"));
    out.append("const player_start_yaw: F32 = ");
    let yaw: f32 = (signed_word(things,start+4) as f32)*3.14159265/180.0;
    format_flt(out,yaw,7);
    out.append("\n\n");
    out.append(ids);
    out.push('\n');
    out.append(arrays);
    table(out,"thing_words",objects,8);
    return out;
}
