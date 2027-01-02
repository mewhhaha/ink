import package;
import png;
import binary;
import math;

const TILE_COLOR: i64[3][16] = [
    [117, 163, 69],
    [126, 89, 55],
    [126, 89, 55],
    [129, 132, 130],
    [220, 204, 150],
    [106, 76, 43],
    [173, 137, 81],
    [81, 128, 59],
    [177, 135, 79],
    [126, 131, 133],
    [121, 126, 128],
    [52, 126, 176],
    [61, 64, 74],
    [244, 198, 94],
    [255, 255, 255],
    [255, 255, 255],
];
const HEART: const u8[:][9] = [
    ".00...00.",
    "0420.0210",
    "043202310",
    "023333320",
    ".0333320.",
    "..02320..",
    "...020...",
    "....0....",
    ".........",
];
const BERRIES: const u8[:][9] = [
    ".....00..",
    "....0450.",
    "...04550.",
    ".00.050..",
    "0420200..",
    "03304320.",
    ".0203330.",
    "..0.020..",
    ".....0...",
];
const HEART_COLORS: u8[3][6] = [
    [27, 13, 21],
    [143, 27, 52],
    [180, 30, 52],
    [233, 51, 56],
    [255, 191, 167],
    [255, 191, 167],
];
const BERRY_COLORS: u8[3][6] = [
    [31, 21, 15],
    [136, 63, 26],
    [159, 77, 32],
    [224, 133, 49],
    [255, 207, 114],
    [151, 169, 87],
];

fn hash3(x: i64, y: i64, z: i64, seed: u32) -> u32 {
    var h = (x as u32)*374761393 + (y as u32)*668265263 + (z as u32)*2246822519 + seed*3266489917;
    h = (h ^ (h >> 13))*1274126177;
    return h ^ (h >> 16);
}

fn tile_pixel(tile: i64, x: i64, y: i64) -> u8[4] {
    var color = TILE_COLOR[tile];
    var grain = (hash3(x,tile,y,71)%27) as i64 - 13;
    if tile == 1 && y < 3 + hash3(x/2,0,0,8)%3 { color = TILE_COLOR[0]; }
    if tile == 3 && (x+y*3)%11 == 0 { grain -= 20; }
    if tile == 5 { grain += if (x+y/5)%4 == 0 { -30 } else { 9 }; }
    if tile == 6 { grain += if max(abs(x-7),abs(y-7))%3 == 0 { -30 } else { 12 }; }
    if tile == 7 { grain += if hash3(x/2,0,y/2,17)%3 == 0 { -28 } else { 10 }; }
    if tile == 8 {
        if y%4 == 0 || (x+y/4*7)%16 == 0 { grain = -42; }
        else if y%4 == 1 { grain += 12; }
    }
    if tile == 9 {
        if y%5 == 0 || (x+y/5*3)%7 == 0 { grain = -45; }
        else if y%5 == 1 { grain = 18; }
    }
    if tile == 10 && hash3(x/2,0,y/2,9)%5 == 0 { color = [32,34,39]; }
    if tile == 11 { grain = if (x+y*3)%13 < 2 { 20 } else { 0 }; }
    if tile == 12 { grain *= 2; }
    if tile == 13 {
        if x < 2 || x > 13 || y < 2 || y > 13 { color = [94,66,39]; }
        else { grain = if x == 7 || y == 7 { 25 } else { 0 }; }
    }
    if tile >= 14 { grain = 0; }
    var pixel: u8[4] = [255;4];
    for i in 3 { pixel[i] = clamp(color[i]+grain,0,255) as u8; }
    return pixel;
}

fn hud_pixel(x: i64, y: i64) -> u8[4] {
    if x < 32 {
        if x >= 30 || y >= 20 || x%10 == 9 || y%10 == 9 { return [0;4]; }
        let heart = y < 10;
        let code = if heart { HEART[y][x%10] } else { BERRIES[y-10][x%10] };
        if code == '.' { return [0;4]; }
        let filled = x >= 20 || (x >= 10 && ((heart && x < 15) || (!heart && x >= 14)));
        if !filled && code != '0' { return [57,49,51,255]; }
        let rgb = if heart { HEART_COLORS[code-'0'] } else { BERRY_COLORS[code-'0'] };
        return [rgb[0],rgb[1],rgb[2],255];
    }
    let col = (x-32)%24;
    let edge = min(min(col,23-col),min(y,23-y));
    if (col == 0 || col == 23) && (y == 0 || y == 23) { return [0;4]; }
    if x >= 56 {
        if edge == 0 { return [46,51,47,255]; }
        if edge == 1 { return [232,234,207,255]; }
        if edge == 2 { return [139,156,136,255]; }
    }
    if edge == 0 { return [45,43,42,255]; }
    if edge == 1 && (col == 1 || y == 1) { return [131,124,114,255]; }
    if edge == 1 { return [86,81,77,255]; }
    if edge == 2 { return [49,46,43,230]; }
    return [30,28,26,154];
}

fn minecraft(dir: const u8[:]) {
    var pixels: u8[>..] = [];
    var image: u8[>..] = [];
    for y in 16 { for x in 256 { pixels.append(tile_pixel(x/16,x%16,y)); } }
    assert(png_encode_rgba(256,16,pixels,image));
    assert(image[..8] == "\x89PNG\r\n\x1a\n" && binary::u32be(image,16) == 256 && binary::u32be(image,20) == 16);
    let lamp = tile_pixel(13,0,0);
    assert(tile_pixel(14,7,7) == [255 as u8;4] && lamp[0] > lamp[1] && lamp[1] > lamp[2]);
    save(str(dir,"/atlas.png"),image);
    pixels.clear();
    for y in 24 { for x in 80 { pixels.append(hud_pixel(x,y)); } }
    assert(png_encode_rgba(80,24,pixels,image));
    save(str(dir,"/hud.png"),image);
}

root struct Mesh {
    positions: f32[>..] = [],
    normals: f32[>..] = [],
    uvs: f32[>..] = [],
    attributes: f32[>..] = [],
    tangents: f32[>..] = [],
    indices: i64[>..] = [],
}

fn channel<T>(out: u8[>..]&, key: const u8[:], values: const T[:]) {
    if values.len == 0 { return; }
    json::format_key(out,key);
    out.push('[');
    for i in values.len {
        if i > 0 { out.push(','); }
        out.append(str(values[i]));
    }
    out.append("],");
}

fn mesh_json(m: const Mesh&, path: const u8[:]) {
    var out = str("{");
    channel(out,"positions",m.positions);
    channel(out,"normals",m.normals);
    channel(out,"uvs",m.uvs);
    channel(out,"attributes",m.attributes);
    channel(out,"tangents",m.tangents);
    channel(out,"indices",m.indices);
    out.append("\"lods\":[]}");
    save(path,out);
}

fn sphere(dir: const u8[:]) {
    var mesh = Mesh {};
    for lat in 11 {
        let v = (lat as f32)/10.0;
        let t = v*3.14159265;
        for lon in 21 {
            let u = (lon as f32)/20.0;
            let p = u*6.28318531;
            let n: f32[3] = [(sin_pure(t)*cos_pure(p)) as f32,cos_pure(t) as f32,(sin_pure(t)*sin_pure(p)) as f32];
            for x in n { mesh.positions.push(x*0.5); }
            mesh.normals.append(n);
            mesh.uvs.append([u,v]);
            if lat < 10 && lon < 20 {
                let i = lat*21+lon;
                mesh.indices.append([i,i+1,i+21,i+1,i+22,i+21]);
            }
        }
    }
    mesh_json(mesh,str(dir,"/sphere.mesh.json"));
}
