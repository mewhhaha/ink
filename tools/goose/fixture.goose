import replay;
// One private wtime-aot library per Squid module. No guest address survives
// an export call, which may grow or replace linear memory.
import std;
import binary;
import os;

extern "./guest.so" {
    fn wtime_aot_abi_version() -> u32;
    fn wtime_aot_new(user:u64, host:u64, pages:u64, trap:u8&) -> u64;
    fn wtime_aot_drop(handle:u64);
    fn wtime_aot_call_export(handle:u64, name:const u8&, len:i64, arg:u64, result:u64&, trap:u8&) -> i32;
    fn wtime_aot_mem_data(handle:u64, base:u64&, size:u64&);
    fn wtime_aot_get_global(handle:u64, name:const u8&, len:i64, value:u64&, kind:u8&) -> i32;
}
extern "libc.so.6" {
    fn load_bytes(dst:u8&, src:u64, n:u64) -> u64 = "memcpy";
    fn store_bytes(dst:u64, src:const u8&, n:u64) -> u64 = "memcpy";
}

fn fail(msg:const u8[:]) {
    write_stderr(str(msg,"\n"));
    exit(1);
}

fn instance() -> u64 {
    if wtime_aot_abi_version()!=1 { fail("expected wtime library API 1"); }
    var trap:u8=0;
    let h=wtime_aot_new(0,0,4096,trap);
    if h==0 { fail(str("instantiate failed, trap ",trap)); }
    return h;
}

fn address(h:u64, ptr:u64, n:u64) -> u64 {
    var base:u64=0;
    var size:u64=0;
    wtime_aot_mem_data(h,base,size);
    if base==0 || ptr%4!=0 || ptr>size || n>size-ptr { fail("invalid guest array"); }
    return base+ptr;
}

fn invoke(h:u64, name:const u8[:], arg:u64, optional:bool=false, traps:bool=false) -> u64 {
    var value:u64=0;
    var trap:u8=0;
    if name.len==0 { fail("empty export"); }
    let status=wtime_aot_call_export(h,name[0],name.len,arg,value,trap);
    if traps && status==1 && trap==1 { return 0; }
    if optional && status==3 { return 0; }
    if status!=0 || traps { fail(str(name," status ",status,", trap ",trap,", expected unreachable ",traps)); }
    return value;
}

// A value starts with the lane count followed by little-endian lanes.
// Tags 0..5 denote unit, U32, Bool, F32, #[F32], #[U32]. 6 expects a trap.
fn call(h:u64, name:const u8[:], input:u8, data:const u8[:], output:u8, out:u8[>..]&) {
    out.clear();
    let _=invoke(h,"squid:ownership_enter",0,true);
    let _=invoke(h,"squid:reset",0,true);
    var arg:u64=0;
    if input>=4 {
        arg=invoke(h,"squid:allocate",data.len as u64);
        let _=store_bytes(address(h,arg,data.len as u64),data[0],data.len as u64);
    } else if input!=0 { arg=binary::u32le(data,4); }
    let value=invoke(h,name,arg,false,output==6);
    if output==6 {
        let _=invoke(h,"squid:ownership_leave",1,true);
        return;
    }
    if output>=4 {
        out.resize(4,0);
        let _=load_bytes(out[0],address(h,value,4),4);
        let n=4+4*(binary::u32le(out,0) as u64);
        let src=address(h,value,n);
        out.resize(n as i64,0);
        let _=load_bytes(out[0],src,n);
    } else if output!=0 {
        binary::write_u32le(out,1);
        binary::write_u32le(out,value as! u32);
    } else if value!=0 { fail("invalid unit result"); }
    let _=invoke(h,"squid:finish_invocation",0,true);
    let _=invoke(h,"squid:ownership_leave",0,true);
}

fn tag(name:const u8[:]) -> u8 {
    let names:const u8[:][6]=["unit","u32","bool","f32","floats","words"];
    for t,i in names { if t==name { return i as u8; } }
    fail(str("unknown type ",name));
    return 0;
}

fn main() {
    let argv=args();
    if argv.len==2 && argv[1]=="--statistics" { check_statistics(); return; }
    if argv.len==4 && argv[1]=="--replay" { replay(argv[2],argv[3]); return; }
    if argv.len<4 { fail("expected ENTRY ARGTYPE RESULTTYPE [ARG...]"); }
    let input=tag(argv[2]);
    let output=tag(argv[3]);
    let h=instance();
    if argv.len==5 && argv[4]=="--batch" {
        var lines:u8[>..]=[];
        read_stdin(lines);
        for line in split(lines,'\n') {
            if line.len==0 { continue; }
            var fields:const u8[:][>..]=[];
            for field in split(line,' ') { if field.len>0 { fields.push(field); } }
            run(h,argv[1],input,output,fields);
        }
    } else { var fields:const u8[:][>..]=[]; for a in argv[4..] { fields.push(a); } run(h,argv[1],input,output,fields); }
    wtime_aot_drop(h);
}

fn run(h:u64, name:const u8[:], input:u8, output:u8, fields:const u8[:][:]) {
    var data:u8[>..]=[];
    let n=fields.len;
    if (input==0 && n!=0) || (input>0 && input<4 && n!=1) { fail("wrong argument count"); }
    binary::write_u32le(data,n as u32);
    for a in fields {
        if input==3 || input==4 {
            let v,ok=parse_flt(a);
            if !ok { fail("expected float"); }
            binary::write_u32le(data,binary::bits_of_f32(v as f32));
        } else {
            let v,ok=parse_uint(a);
            if !ok || v>0xffffffff || (input==2 && v>1) { fail("expected unsigned number"); }
            binary::write_u32le(data,v as u32);
        }
    }
    var out:u8[>..]=[];
    call(h,name,input,data,output,out);
    for i in 1..out.len/4 {
        if i>1 { write_stdout(" "); }
        let v=binary::u32le(out,i*4);
        if output==3 || output==4 { write_stdout(str(binary::f32_of_bits(v))); }
        else { write_stdout(str(v)); }
    }
    write_stdout("\n");
}
