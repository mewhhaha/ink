// Talk to Pen's headless GPU device over the same wire as the renderer.
import gpu_wire from "../../../pen/pen-goose/src";
import std;

import os;
import binary;

fn words(b:u8[>..]&, xs:const u32[:]) { for x in xs { binary::write_u32le(b,x); } }
fn blob(b:u8[>..]&, bytes:const u8[:]) {
    words(b,[bytes.len as u32]);
    b.append(bytes);
}
fn buffer(b:u8[>..]&, id:u32, usage:u32, data:const f32[:]) {
    let n=(data.len*4) as u32;
    words(b,[G_BUFFER,id,n,usage,G_UPLOAD,id,0,n]);
    for x in data { binary::write_u32le(b,binary::bits_of_f32(x)); }
}
fn image(b:u8[>..]&, id:u32, fmt:u32, w:u32, h:u32, data:const u8[:]) {
    words(b,[G_TEXTURE,id,w,h,1,1,1,fmt,G_TEX_UPLOAD|G_TEX_SAMPLE,G_D2,
             G_TEXELS,id,0,0,0,0,w,h,(data.len as u32)/h]);
    blob(b,data);
}
fn submit(b:u8[>..]&, reply:u8[>..]&) {
    var header:u8[>..]=[];
    words(header,[6,b.len as u32]);
    write_stdout(header);
    write_stdout(b);
    flush_stdout();
    reply.clear();
    while reply.len<4 { if !read_stdin(reply,4-reply.len) { abort("missing GPU reply"); } }
    let n=binary::u32le(reply,0) as i64;
    if n<4 || n>1048576 { abort("invalid GPU reply"); }
    reply.clear();
    while reply.len<n { if !read_stdin(reply,n-reply.len) { abort("short GPU reply"); } }
}
fn shader(b:u8[>..]&, code:const u8[:], depth:bool) {
    words(b,[G_SHADER,1]);
    blob(b,code);
    words(b,[G_PIPELINE,2,1]);
    blob(b,"vertex");
    if depth { words(b,[0]); }
    else { words(b,[1]); blob(b,"fragment"); }
}

fn draw(name:const u8[:], param:f32, fmt:u32, pixels:u8[>..]&) {
    let display=name=="display";
    let textured=display || name=="sprite";
    let depth=name=="shadow";
    let mesh=name=="mesh";
    let debug=name=="debug";
    var source:u8[>..]=[];
    if !read_file(str("shaders/",name,".wgsl"),source) { abort("missing shader"); }
    if fmt==G_SRGBA8 {
        let marker:const u8[:]="override encodeSRGB = true;";
        let i=find(source,marker);
        if i<0 { abort("missing display override"); }
        source[i+marker.len-5..i+marker.len-1].copy_from("false"[..4]);
        source[i+marker.len-1]='e';
        source[i+marker.len]=';';
    }
    var b:u8[>..]=[];
    let identity:f32[16]=[1,0,0,0,0,1,0,0,0,0,1,0,0,0,0,1];
    let size:u32=if display {2} else {1};
    words(b,[G_TEXTURE,3,size,size,1,1,1,fmt,G_TEX_DRAW|G_TEX_READ,G_D2]);
    var camera:f32[>..]=[];
    if display { camera.append([param,0,0,0]); }
    else { camera.append(identity); }
    if mesh {
        let r:f32=if param==0 {1} else {0.00001};
        camera.append([0,0,10,0,0,0,-1,0,r,r,r,0]);
    }
    buffer(b,4,G_BUF_UNIFORM,camera);
    if textured {
        var texels:u8[>..]=[];
        if display {
            let half:u16[16]=[0x211f,0x3266,0x4000,0x3c00,0xbc00,0x7bff,0,0x3c00,0x3666,0x38cd,0x3a66,0x3c00,0x3c00,0x3c00,0x3c00,0x3c00];
            for v in half {binary::write_u16le(texels,v);}
            image(b,5,G_RGBA16F,2,2,texels);
        } else { image(b,5,G_RGBA8,1,1,[128,64,255,128]); }
        words(b,[G_SAMPLER,6,1,1,1,0,1,G_LAYOUT,7,3,0,3,G_BIND_UNIFORM,0,0,
                 1,G_FS,G_BIND_IMAGE,G_D2,0,2,G_FS,G_BIND_SAMPLER,0,0,
                 G_GROUP,8,7,3,0,4,0,0,1,5,0,0,2,6,0,0]);
    } else {
        words(b,[G_LAYOUT,7,1,0,3,G_BIND_UNIFORM,0,0,G_GROUP,8,7,1,0,4,0,0]);
    }
    if depth || mesh {
        var object:f32[>..]=[];
        object.append(identity);
        if depth { object[14]=0.37; }
        else {
            object.append(identity);
            let rough:f32=if param==0 {0.7} else {0.04};
            object.append([0.2,0.4,0.6,0.8,param,rough,0,0,0.1,0.05,0.02,0]);
        }
        buffer(b,9,G_BUF_UNIFORM,object);
        words(b,[G_LAYOUT,10,1,0,3,G_BIND_UNIFORM,0,0,G_GROUP,11,10,1,0,9,0,0]);
    }
    var vertices:f32[>..]=[];
    if debug { vertices.append([-1,0,0,0.2,0.4,0.6,0.8,1,0,0,0.2,0.4,0.6,0.8]); }
    else if !display {
        let pos:f32[9]=[-1,-1,0,3,-1,0,-1,3,0];
        for i in 3 {
            vertices.append(pos[3*i..3*i+3]);
            if mesh { vertices.append([0,0,1]); }
            if textured { vertices.append([0.5,0.5,0.5,1,0.25,param]); }
        }
    }
    if !display { buffer(b,12,G_BUF_VERTEX,vertices); }
    shader(b,source,depth);
    if depth || mesh { words(b,[2,7,10]); } else { words(b,[1,7]); }
    if display { words(b,[0]); }
    else if debug { words(b,[1,1,28,2,G_FLOAT3,0,0,G_FLOAT4,12,1]); }
    else if depth { words(b,[1,1,12,1,G_FLOAT3,0,0]); }
    else if mesh { words(b,[1,1,24,2,G_FLOAT3,0,0,G_FLOAT3,12,1]); }
    else { words(b,[1,1,36,3,G_FLOAT3,0,0,G_FLOAT2,12,1,G_FLOAT4,20,2]); }
    words(b,[if debug {2} else {4},G_CULL_NONE,1,1]);
    if depth { words(b,[G_DEPTH,G_LESS,1,0,0,0,0,G_BEGIN,0,3,2,0x3f800000,0]); }
    else { words(b,[0,1,fmt,G_REPLACE,15,G_BEGIN,1,3,0,2,0x3dcccccd,0x3e4ccccd,0x3e99999a,0x3ecccccd,0]); }
    words(b,[G_SET_PIPELINE,2,G_SET_GROUP,0,8,0]);
    if depth || mesh { words(b,[G_SET_GROUP,1,11,0]); }
    if !display { words(b,[G_VERTEX,0,12,0,(vertices.len*4) as u32]); }
    words(b,[G_DRAW,if debug {2} else {3},1,0,0,G_END,G_READ,3,size,size]);
    submit(b,pixels);
    if pixels.len!=4*size*size { abort("wrong image extent"); }
}

fn near_pixel(byte:u8, expected:f64) {
    if !(abs(byte/255.0-expected)<=2.0/255.0) { abort(str("pixel ",byte," expected ",expected)); }
}

// sRGB raises linear intensity to 1/2.4 = 5/12.
fn encode(y:f64) -> f64 {
    if y<=0.0031308 { return 12.92*y; }
    var lo=0.0;
    var hi=1.0;
    for _ in 40 {
        let v=(lo+hi)*0.5;
        let v3=v*v*v;
        if v3*v3*v3*v3<y*y*y*y*y { lo=v; } else { hi=v; }
    }
    return 1.055*lo-0.055;
}

fn main() {
    var p:u8[>..]=[];
    let exposure:f32[4]=[0,2,-20,20];
    let formats:u32[2]=[G_RGBA8,G_SRGBA8];
    let hdr:f64[12]=[0.01,0.2,2,-1,65504,0,0.4,0.6,0.8,1,1,1];
    let scales:f64[4]=[1,4,1.0/65536,65536];
    for ev,j in exposure {
        for fmt in formats {
            draw("display",ev,fmt,p);
            for v,i in hdr {
                let x=max(0.0,v)*scales[j];
                let y=min(1.0,x*(2.51*x+0.03)/(x*(2.43*x+0.59)+0.14));
                near_pixel(p[i+i/3],encode(y));
            }
        }
    }
    draw("debug",0,G_RGBA8,p);
    for i in 4 { near_pixel(p[i],0.2*(i+1)); }
    draw("sprite",0,G_RGBA8,p);
    for i in 4 { near_pixel(p[i],0.1*(i+1)); }
    draw("sprite",0.5,G_RGBA8,p);
    for i in 4 { near_pixel(p[i],0.25); }
    draw("shadow",0,G_DEPTH,p);
    if !(abs(binary::f32_of_bits(binary::u32le(p,0))-0.37)<=1e-6) { abort("wrong shadow depth"); }
    let base:f64[3]=[0.2,0.4,0.6];
    let emission:f64[3]=[0.1,0.05,0.02];
    for m in 2 {
        draw("mesh",m,G_RGBA8,p);
        let rough=if m==0 {0.7} else {0.04};
        let light=if m==0 {1.0} else {0.00001};
        for v,i in base {
            let f=if m==0 {0.04} else {v};
            let diffuse=v*(1.0-f)*(1-m)/3.141592653589793;
            let spec=f/(4.0*3.141592653589793*rough*rough*rough*rough);
            near_pixel(p[i],min(1.0,(diffuse+spec)*light+emission[i]));
        }
        near_pixel(p[3],0.8);
    }
    let argv=args();
    grade_test(argv[1],argv[2]);
    write_stdout("\0\0\0\0");
    write_stderr("PASS shaders (116 color channels and shadow depth)\n");
}

// Compare Pen's actual WGSL on the headless device to the same Squid
// answers checked by the fixture runner. One pixel per light/UV sample.
fn grade_test(path:const u8[:], pen:const u8[:]) {
    var code:u8[>..]=[];
    if !read_file(str(pen,"/transfer.wgsl"),code) ||
       !read_file(str(pen,"/grade.wgsl"),code) ||
       !read_file("tools/goose/grade.wgsl",code) { abort("missing grade shader"); }
    var data:u8[>..]=[];
    if !read_file(path,data) { abort("missing color witnesses"); }
    let marker:const u8[:]="\0color_grade::pens_grade_shader_matches_the_squid_grade\0";
    var at=find(data,marker);
    if at<0 { abort("missing grade test"); }
    at+=marker.len;
    var total=0;
    while at<data.len && data[at]!=0 {
        let table=data[at]=='t';
        let count=if table {60} else {150};
        var expected:f32[>..]=[];
        var samples:f32[>..]=[];
        var b:u8[>..]=[];
        for i in count {
            let n=find(data[at..],"\0");
            if n!=6 && n!=7 { abort("grade entry"); }
            at+=n+2;
            let len=binary::u32le(data,at) as i64;
            at+=4;
            fn lane(k:i64) -> f32 { return binary::f32_of_bits(binary::u32le(data,at+4*k)); }
            if i==0 {
                let side:f32=if table {6} else {0};
                buffer(b,4,G_BUF_UNIFORM,[lane(0),lane(1),lane(2),lane(3),
                    lane(4),lane(5),lane(6),lane(19),lane(7),lane(8),lane(9),0,
                    lane(10),lane(11),lane(12),0,lane(13),lane(14),lane(15),0,
                    side,side,lane(18),1,lane(16),lane(17),0,0]);
                for t in 2 {
                    var texels:u8[>..]=[];
                    if table {
                        for j in 216 {
                            for ch in 3 { texels.push((lane(27+t*648+j*3+ch)*255.0+0.5) as u8); }
                            texels.push(255);
                        }
                        image(b,6+t as u32,G_RGBA8,36,6,texels);
                    } else { image(b,6+t as u32,G_RGBA8,1,1,[0,0,0,255]); }
                }
            }
            samples.append([lane(20),lane(21),lane(22),lane(23),lane(24),0,0,0]);
            at+=len*4+1;
            let result=binary::u32le(data,at) as i64;
            at+=4;
            expected.append([lane(0),lane(1),lane(2)]);
            at+=result*4;
        }
        let width=count as u32;
        buffer(b,5,G_BUF_STORAGE,samples);
        words(b,[G_TEXTURE,3,width,1,1,1,1,G_RGBA32F,G_TEX_READ|G_TEX_DRAW,G_D2,
            G_LAYOUT,8,4,0,G_FS,G_BIND_UNIFORM,0,0,1,G_FS,G_BIND_STORAGE,0,0,
            2,G_FS,G_BIND_IMAGE,G_D2,0,3,G_FS,G_BIND_IMAGE,G_D2,0,
            G_GROUP,9,8,4,0,4,0,0,1,5,0,0,2,6,0,0,3,7,0,0]);
        shader(b,code,false);
        words(b,[1,8,0,4,G_CULL_NONE,1,1,0,1,G_RGBA32F,G_REPLACE,15,
                 G_BEGIN,1,3,0,2,0,0,0,0,0,G_SET_PIPELINE,2,G_SET_GROUP,0,9,0,
                 G_DRAW,3,1,0,0,G_END,G_READ_RGBA32F,3,width,1,0]);
        var pixels:u8[>..]=[];
        submit(b,pixels);
        if pixels.len!=count*16 { abort("wrong grade extent"); }
        for i in count {
            var peak=0.0;
            var rgb:f64[3]=[0;3];
            for j in 3 {
                rgb[j]=binary::f32_of_bits(binary::u32le(pixels,16*i+4*j));
                peak=max(peak,abs(rgb[j]));
            }
            for v,j in rgb {
                if !(abs(expected[i*3+j]-v)<=8e-4*abs(v)+3e-6+4e-7*peak) {
                    abort(str("grade sample ",total+i,", channel ",j,": ",v," expected ",expected[i*3+j]));
                }
            }
        }
        total+=count;
    }
    write_stderr(str("PASS Pen grade shader (",total," samples)\n"));
}
