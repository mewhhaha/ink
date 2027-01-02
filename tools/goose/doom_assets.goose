// Bake the checked-in Freedoom slice. Lump and texture names are views into
// the WAD kept alive for the duration of a single bake.
import minecraft_assets;
import site_html;

struct Lump { name: const u8[:], data: const u8[:] }
struct Picture {
    name: const u8[:], kind: i64,
    x: i64, y: i64, w: i64, h: i64, left: i64 = 0, top: i64 = 0,
}
root struct Wad {
    lumps: Lump[>..] = [],
    pics: Picture[>..] = [],
    pixels: u8[>..] = [],
    palette: const u8[:] = "",
    x: i64 = 0, y: i64 = 0, shelf: i64 = 0,
    switches: i64[>..] = [],
    line_slots: i64[>..] = [],
    compact: i64[>..] = [],
    sectors: const u8[:] = "",
    lines: const u8[:] = "",
    sides: const u8[:] = "",
    verts: const u8[:] = "",
    nodes: const u8[:] = "",
    subs: const u8[:] = "",
    segs: const u8[:] = "",
}

fn word(d: const u8[:], at: i64) -> i64 { binary::u16le(d,at) }
fn signed_word(d: const u8[:], at: i64) -> i64 { binary::u16le(d,at) as! i16 }
fn long_word(d: const u8[:], at: i64) -> i64 { binary::u32le(d,at) }
fn name8(d: const u8[:], at: i64) -> const u8[:] {
    let name,ok = binary::read_name(d,at,8);
    assert(ok);
    return name;
}

fn locate(w: const Wad&, name: const u8[:]) -> i64 {
    for i in w.lumps.len {
        let n = w.lumps.len-1-i;
        if w.lumps[n].name == name { return n; }
    }
    abort(str("Missing lump ",name));
    return -1;
}

fn lump(w: const Wad&, name: const u8[:]) -> const u8[:] { w.lumps[locate(w,name)].data }

fn records(w: const Wad&, name: const u8[:], size: i64) -> const u8[:] {
    let bytes = lump(w,name);
    assert(bytes.len > 0 && bytes.len%size == 0);
    return bytes;
}

fn lookup(w: const Wad&, name: const u8[:], kind: i64) -> i64 {
    for i in w.pics.len {
        let p = w.pics[i];
        if p.kind == kind && p.name == name { return i; }
    }
    return -1;
}

fn picture(w: const Wad&, name: const u8[:], kind: i64) -> i64 {
    let id = lookup(w,name,kind);
    if id < 0 { abort(str("Missing picture ",name)); }
    return id;
}

fn allocate_pic(w: Wad&, name: const u8[:], kind: i64, width: i64, height: i64) -> i64 {
    assert(width > 0 && width <= 2048 && height > 0 && height <= 1024);
    if w.x + width > 2048 { w.x = 0; w.y += w.shelf; w.shelf = 0; }
    assert(w.y + height <= 2048);
    w.pics.push(Picture { name:name, kind:kind, x:w.x, y:w.y, w:width, h:height });
    w.x += width;
    w.shelf = max(height,w.shelf);
    return w.pics.len-1;
}

fn paint(w: Wad&, p: Picture, x: i64, y: i64, color: u8) {
    if x < 0 || y < 0 || x >= p.w || y >= p.h { return; }
    let at = ((p.y+y)*2048+p.x+x)*4;
    for i in 3 { w.pixels[at+i] = w.palette[(color as i64)*3+i]; }
    w.pixels[at+3] = 255;
}

fn paint_patch(w: Wad&, id: i64, bytes: const u8[:], ox: i64, oy: i64) {
    let pic = w.pics[id];
    for x in word(bytes,0) {
        var at = long_word(bytes,8+x*4);
        var previous: i64 = -1;
        while bytes[at] != 255 {
            var top = bytes[at] as i64;
            let count = bytes[at+1] as i64;
            if top <= previous { top += previous; }
            previous = top;
            for y in count { paint(w,pic,ox+x,oy+top+y,bytes[at+3+y]); }
            at += count+4;
        }
    }
}

fn patch(w: Wad&, entry: Lump) {
    if lookup(w,entry.name,0) >= 0 { return; }
    let data = entry.data;
    let id = allocate_pic(w,entry.name,0,word(data,0),word(data,2));
    w.pics[id].left = signed_word(data,4);
    w.pics[id].top = signed_word(data,6);
    paint_patch(w,id,data,0,0);
}

fn flat(w: Wad&, name: const u8[:]) {
    if name == "F_SKY1" || lookup(w,name,2) >= 0 { return; }
    let data = lump(w,name);
    assert(data.len == 4096);
    let id = allocate_pic(w,name,2,64,64);
    let pic = w.pics[id];
    for i in data.len { paint(w,pic,i%64,i/64,data[i]); }
}

fn glyph(c: i64) -> u8[>..] { str("STCFN0",c) }

const FACES: const u8[:][6] = ["STFST00","STFST10","STFST20","STFST30","STFST40","STFDEAD0"];
const WATER: const u8[:][7] = ["NUKAGE1","NUKAGE2","NUKAGE3","FWATER1","FWATER2","FWATER3","FWATER4"];

fn read_wad(w: Wad&, bytes: const u8[:]) {
    assert(bytes[..4] == "IWAD" || bytes[..4] == "PWAD");
    let directory = long_word(bytes,8);
    let count = long_word(bytes,4);
    assert(count <= 100000 && directory+count*16 <= bytes.len);
    for i in count {
        let at = directory+i*16;
        let pos = long_word(bytes,at);
        w.lumps.push(Lump { name8(bytes,at+8),bytes[pos..pos+long_word(bytes,at+4)] });
    }
    assert(locate(w,"E1M1") >= 0);
    w.palette = lump(w,"PLAYPAL")[..768];
    w.sectors = records(w,"SECTORS",26);
    w.sides = records(w,"SIDEDEFS",30);
    w.lines = records(w,"LINEDEFS",14);
    w.segs = records(w,"SEGS",12);
    w.subs = records(w,"SSECTORS",4);
    w.nodes = records(w,"NODES",28);
    w.verts = records(w,"VERTEXES",4);
    push_n(w.pixels,0 as u8,2048*2048*4);
    assert(allocate_pic(w,"WHITE",0,1,1) == 0);
    for i in 4 { w.pixels[i] = 255; }
    let names = lump(w,"PNAMES");
    let textures = lump(w,"TEXTURE1");
    for i in long_word(textures,0) {
        let at = long_word(textures,4+i*4);
        let id = allocate_pic(w,name8(textures,at),1,word(textures,at+12),word(textures,at+14));
        for j in word(textures,at+20) {
            let p = at+22+j*10;
            let n = word(textures,p+4);
            assert(n < long_word(names,0));
            let data = lump(w,name8(names,4+n*8));
            paint_patch(w,id,data,signed_word(textures,p),signed_word(textures,p+2));
        }
    }
    for i in locate(w,"S_START")+1..locate(w,"S_END") {
        let entry = w.lumps[i];
        if entry.data.len > 0 { patch(w,entry); }
    }
    for i in 33..96 { let e = w.lumps[locate(w,glyph(i))]; patch(w,e); }
    let bar = w.lumps[locate(w,"STBAR")];
    patch(w,bar);
    for face in FACES { let e = w.lumps[locate(w,face)]; patch(w,e); }
    for name in WATER { flat(w,name); }
    for i in w.sectors.len/26 {
        for j in 2 { let name = name8(w.sectors,i*26+4+j*8); flat(w,name); }
    }
    for i in w.lines.len/14 {
        var slot: i64 = 0;
        for face in 2 {
            let side = signed_word(w.lines,i*14+10+face*2);
            if side < 0 { assert(face == 1 && side == -1); continue; }
            assert(word(w.sides,side*30+28) < w.sectors.len/26);
            for j in 3 {
                let name = name8(w.sides,side*30+j*8+4);
                if !starts_with(name,"SW1") { continue; }
                let on = lookup(w,str("SW2",name[3..]),1);
                if on < 0 { continue; }
                if slot > 0 { assert(w.switches[slot-1] == on); continue; }
                w.switches.push(on);
                slot = w.switches.len;
            }
        }
        w.line_slots.push(slot);
    }
    assert(w.switches.len < 15);
}

fn rect(p: Picture) -> u8[>..] { str("vec4f(",p.x,".0, ",p.y,".0, ",p.w,".0, ",p.h,".0)") }

fn world_shader(w: const Wad&, dir: const u8[:]) {
    var shader = load(str(TEMPLATES,"doom_world.wgsl.template"));
    fill_in(shader,"sky",rect(w.pics[picture(w,"SKY1",1)]));
    for i in WATER.len {
        let key = if i < 3 { str("n",i) } else { str("f",i-3) };
        fill_in(shader,key,rect(w.pics[picture(w,WATER[i],2)]));
    }
    var entries: u8[>..] = [];
    for i in w.switches.len {
        if i > 0 { entries.append(", "); }
        entries.append(rect(w.pics[w.switches[i]]));
    }
    assert(w.switches.len > 0);
    fill_in(shader,"sw_len",str(w.switches.len));
    fill_in(shader,"sw_max",str(w.switches.len-1));
    fill_in(shader,"sw_entries",entries);
    save(str(dir,"/doom_world.wgsl"),shader);
}

fn sounds(w: const Wad&, dir: const u8[:]) {
    let names = ["DSPISTOL","DSSHOTGN","DSPUNCH","DSPLPAIN","DSITEMUP","DSWPNUP","DSDOROPN","DSPSTART","DSSWTCHN","DSFIRSHT","DSBAREXP","DSPODTH1"];
    assert(names.len == 12);
    for i in names.len {
        let data = lump(w,names[i]);
        let rate = word(data,2);
        let n = long_word(data,4);
        assert(word(data,0) == 3 && rate >= 8000 && n > 32 && n+8 <= data.len);
        let size = ((n-32)*2) as u32;
        var wav = str("RIFF");
        binary::write_u32le(wav,36+size);
        wav.append("WAVEfmt ");
        binary::write_u32le(wav,16);
        binary::write_u16le(wav,1);
        binary::write_u16le(wav,1);
        binary::write_u32le(wav,rate as u32);
        binary::write_u32le(wav,(rate*2) as u32);
        binary::write_u16le(wav,2);
        binary::write_u16le(wav,16);
        wav.append("data");
        binary::write_u32le(wav,size);
        for sample in data[24..n-8] { wav.push(0); wav.push(sample^128); }
        assert(wav[..4] == "RIFF" && wav[8..12] == "WAVE" && wav.len == 44+size);
        var path = str(dir,"/snd_");
        format_int(path,i,10,2,'0');
        path.append(".wav");
        save(path,wav);
    }
}
