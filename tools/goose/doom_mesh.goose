import doom_tables;

struct Point { x: f32, y: f32 }
struct Polygon { points: Point[128] = [Point {0,0};128], n: i64 = 0 }

fn point_at(bytes: const u8[:], at: i64) -> Point {
    return Point { signed_word(bytes,at) as f32,signed_word(bytes,at+2) as f32 };
}
fn delta(a: Point, b: Point) -> Point { Point { a.x-b.x,a.y-b.y } }
fn cross(a: Point,b: Point) -> f32 { a.x*b.y - a.y*b.x }
fn append_point(poly: Polygon&, p: Point) { poly.points[poly.n] = p; poly.n += 1; }

fn clip_polygon(poly: const Polygon&, origin: Point, axis: Point, out: Polygon&) {
    out.n = 0;
    if poly.n == 0 { return; }
    var a = poly.points[poly.n-1];
    var d0 = cross(axis,delta(a,origin));
    for b in poly.points[..poly.n] {
        let d1 = cross(axis,delta(b,origin));
        if (d0 <= 0.0) != (d1 <= 0.0) {
            let t = d0/(d0-d1);
            append_point(out,Point { a.x+(b.x-a.x)*t,a.y+(b.y-a.y)*t });
        }
        if d1 <= 0.0 { append_point(out,b); }
        a = b;
        d0 = d1;
    }
}

// Pen preserves these channels through packaging. The shader unpacks two
// sector indices and wall flags, plus atlas coordinates and vertical offset.
fn vertex(m: Mesh&, p: Point, height: f32, normal: f32[3], uv: f32[2],
          sectors: i64, meta: i64, pic: Picture, offset: f32) {
    m.positions.append([p.x,height,-p.y]);
    m.normals.append(normal);
    m.uvs.append(uv);
    let attributes: f32[2] = [sectors,meta];
    m.attributes.append(attributes);
    let tangent: f32[4] = [pic.x+pic.y*2048,pic.w+pic.h*2048,offset,1.0];
    m.tangents.append(tangent);
}

fn floor_triangle(w: const Wad&, m: Mesh&, sector: i64, triangle: Point[3]) {
    for face in 2 {
        let at = sector*26;
        let name = name8(w.sectors,at+4+face*8);
        var anim: i64 = 0;
        if starts_with(name,"NUKAGE") { anim = 1; }
        if starts_with(name,"FWATER") { anim = 2; }
        if name == "F_SKY1" { anim = 3; }
        let tex = if anim == 3 { picture(w,"SKY1",1) } else { picture(w,name,2) };
        let h = signed_word(w.sectors,at+2*face) as f32;
        let ny: f32 = if face == 0 { 1.0 } else { -1.0 };
        for i in 3 {
            let p = triangle[if face == 0 { i } else { (3-i)%3 }];
            m.indices.push(m.positions.len/3);
            vertex(m,p,h,[0 as f32,ny,0],[p.x/64.0,p.y/64.0],sector,(anim<<8)|(face<<10),w.pics[tex],0);
        }
    }
}

recursive fn floors(w: const Wad&, m: Mesh&, id: i64, poly: const Polygon&, depth: i64) {
    assert(depth <= w.nodes.len/28);
    if poly.n < 3 { return; }
    var next = Polygon {};
    if id < 32768 {
        let origin = point_at(w.nodes,id*28);
        let axis = point_at(w.nodes,id*28+4);
        clip_polygon(poly,origin,axis,next);
        floors(w,m,word(w.nodes,id*28+24),next,depth+1);
        clip_polygon(poly,origin,Point {-axis.x,-axis.y},next);
        floors(w,m,word(w.nodes,id*28+26),next,depth+1);
        return;
    }
    let leaf = id-32768;
    let sector = sub_sector(w,leaf);
    let first = word(w.subs,leaf*4+2);
    var cur = Polygon {};
    for p in poly.points[..poly.n] { append_point(cur,p); }
    for i in word(w.subs,leaf*4) {
        let at = (first+i)*12;
        let a = point_at(w.verts,word(w.segs,at)*4);
        let b = point_at(w.verts,word(w.segs,at+2)*4);
        clip_polygon(cur,a,delta(b,a),next);
        cur = next;
    }
    if cur.n < 3 { return; }
    for i in 1..cur.n-1 {
        let a = cur.points[0];
        let b = cur.points[i];
        let c = cur.points[i+1];
        let area = cross(delta(b,a),delta(c,a));
        if area > 0.1 { floor_triangle(w,m,sector,[a,b,c]); }
        if area < -0.1 { floor_triangle(w,m,sector,[a,c,b]); }
    }
}

fn walls(w: const Wad&, m: Mesh&) {
    for i in w.lines.len/14 {
        let at = i*14;
        for face in 2 {
            let side = signed_word(w.lines,at+10+face*2);
            if side < 0 { continue; }
            let other = signed_word(w.lines,at+12-face*2);
            let sector = word(w.sides,side*30+28);
            let back = if other < 0 { -1 } else { word(w.sides,other*30+28) };
            let a = point_at(w.verts,word(w.lines,at+face*2)*4);
            let b = point_at(w.verts,word(w.lines,at+2-face*2)*4);
            let d = delta(b,a);
            let dist = sqrt(d.x*d.x+d.y*d.y);
            if dist < 0.0001 { continue; }
            let normal: f32[3] = [d.y/dist,0,d.x/dist];
            for j in 3 {
                if back < 0 && j != 2 { continue; }
                if back >= 0 && j == 0 && name8(w.sectors,sector*26+12) == "F_SKY1" &&
                    name8(w.sectors,back*26+12) == "F_SKY1" { continue; }
                let name = name8(w.sides,side*30+4+j*8);
                if name == "-" { continue; }
                let pic = w.pics[picture(w,name,1)];
                let kind = if back < 0 { 2 } else { 3+j };
                var meta = ((word(w.lines,at+4)>>3)&3) | (kind<<10);
                if abs(d.x) < 0.1 { meta |= 8192; }
                if starts_with(name,"SW1") { meta |= w.line_slots[i]<<2; }
                let ox = signed_word(w.sides,side*30) as f32;
                let oy = signed_word(w.sides,side*30+2) as f32;
                let base = m.positions.len/3;
                for k in 4 {
                    let right = k == 1 || k == 2;
                    let p = if right { b } else { a };
                    let h = signed_word(w.sectors,sector*26+(k/2)*2) as f32;
                    let u = (if right { ox+dist } else { ox })/pic.w;
                    vertex(m,p,h,normal,[u,k/2],sector|((back+1)<<8),meta,pic,oy);
                }
                m.indices.append([base,base+1,base+2,base,base+2,base+3]);
            }
        }
    }
}

fn doom(dir: const u8[:],update: bool) {
    let bytes = load("tools/assets/freedoom1-e1m1.wad");
    var w = Wad {};
    read_wad(w,bytes);
    assert(w.verts.len/4 == 1196 && w.sectors.len/26 == 182 && w.lines.len/14 == 1175);
    assert(w.subs.len/4 == 682 && w.nodes.len/28 == 681 && w.switches.len == 2);
    let tables = squid_tables(w);
    let target = "examples/mini_doom_e1m1.sq";
    if update || !file_exists(target) { save(target,tables); }
    if load(target)[..] != tables[..] { abort("Freedoom tables outdated. Run tests with UPDATE_DOOM_E1M1=1."); }
    var image: u8[>..] = [];
    assert(png_encode_rgba(2048,2048,w.pixels,image));
    save(str(dir,"/doom_atlas.png"),image);
    world_shader(w,dir);
    sounds(w,dir);
    var mesh = Mesh {};
    var poly = Polygon {};
    append_point(poly,Point {-32768,-32768});
    append_point(poly,Point {32768,-32768});
    append_point(poly,Point {32768,32768});
    append_point(poly,Point {-32768,32768});
    floors(w,mesh,w.nodes.len/28-1,poly,0);
    assert(mesh.indices.len/6 > 1000);
    walls(w,mesh);
    assert(mesh.positions.len > 15000 && mesh.positions.len%3 == 0);
    assert(mesh.indices.len > 15000 && mesh.indices.len%3 == 0);
    mesh_json(mesh,str(dir,"/e1m1_level.mesh.json"));
}
