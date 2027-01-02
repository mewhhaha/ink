import tower;
// Each block begins with a zero byte and a NUL-terminated case name.
// All calls in the block share an instance. A call contains the NUL-terminated
// export name, typed argument and typed reference result, including trap tags.
import std;
import binary;
import os;
import math;
import generate_common;

extern "libc.so.6" {
    fn clock_gettime(id:i32, seconds:i64&) -> i32;
}

fn cpu_ns() -> i64 {
    var t:i64[2]=[0,0];
    if clock_gettime(2,t[0])!=0 { abort("missing process clock"); }
    return t[0]*1000000000+t[1];
}

fn memory(h:u64) -> u64 {
    var base:u64=0;
    var n:u64=0;
    wtime_aot_mem_data(h,base,n);
    return n;
}

fn valid_times(samples:const f64[:]) -> bool {
    for x in samples { if !(x>=0.0 && x<1e100) { return false; } }
    return samples.len!=0;
}

fn check_statistics() {
    var odd:f64[5]=[4.0,1.0,3.0,2.0,5.0];
    var even:f64[4]=[1.0,2.0,3.0,6.0];
    var report:u8[>..]=[];
    if median(odd)!=3.0 || odd[0]!=1.0 || odd[4]!=5.0 || summary(report,odd)!=3.0 || median(odd)!=1.0 {
        fail("bad odd timing summary");
    }
    if median(even)!=2.5 || even[0]!=1.0 || even[3]!=6.0 || summary(report,even)!=2.5 || median(even)!=1.0 {
        fail("bad even timing summary");
    }
    var bad:f64[3]=[-1.0,binary::f32_of_bits(0x7fc00000),binary::f32_of_bits(0x7f800000)];
    if valid_times(bad[..0]) { fail("accepted empty timings"); }
    for i in bad.len { if valid_times(bad[i..i+1]) { fail("accepted invalid timing"); } }
}

fn median(samples:f64[:]) -> f64 {
    if !valid_times(samples) { abort("invalid timing"); }
    sort(samples);
    return (samples[samples.len/2]+samples[(samples.len-1)/2])*0.5;
}

fn summary(report:u8[>..]&, samples:f64[:]) -> f64 {
    let m=median(samples);
    format(report,"{\"median\":",m,",\"min\":",samples[0],",\"max\":",samples[samples.len-1],",\"samples\":",samples.len);
    for i in samples.len { samples[i]=abs(samples[i]-m); }
    format(report,",\"medianAbsoluteDeviation\":",median(samples),"}");
    return m;
}

fn label(bytes:const u8[:], at:i64&) -> const u8[:] {
    let start=at;
    while at<bytes.len && bytes[at]!=0 { at+=1; }
    if at==bytes.len { abort("truncated witness"); }
    at+=1;
    return bytes[start..at-1];
}

fn lanes(bytes:const u8[:], at:i64&) -> const u8[:] {
    let start=at;
    if at+4>bytes.len { abort("missing count"); }
    at+=4+4*(binary::u32le(bytes,at) as i64);
    if at>bytes.len { abort("short vector"); }
    return bytes[start..at];
}

struct Case {
    name:const u8[:], input:u8, data:const u8[:], output:u8, expected:const u8[:],
}

fn check_result(c:Case, out:const u8[:], test:const u8[:], index:i64) {
    if c.output==6 || c.output==0 { return; }
    if out==c.expected { return; }
    if out.len!=c.expected.len { fail(str(test," ",c.name," #",index," bytes ",out.len," expected ",c.expected.len)); }
    for i in out.len/4 {
        let a=binary::u32le(out,i*4);
        let b=binary::u32le(c.expected,i*4);
        if a==b { continue; }
        if i>0 && (c.output==3 || c.output==4) {
            // NaN sign and payload may differ between Wasm runtimes.
            if (a&0x7fffffff)>0x7f800000 && (b&0x7fffffff)>0x7f800000 { continue; }
            fail(str(test," ",c.name," #",index," lane ",i-1,": ",binary::f32_of_bits(a)," expected ",binary::f32_of_bits(b)));
        }
        fail(str(test," ",c.name," #",index," word ",i,": ",a," expected ",b));
    }
}

fn measured(h:u64, test:const u8[:], cases:const Case[:], spec:json::Node?) {
    let expensive,_=json::as_bool(json::member(spec,"expensive"));
    let warmup=if expensive {3} else {20};
    let count=if expensive {5} else {9};
    let dim=max(1,gen::number(spec,"dimension"));
    var sizes .= json::member(spec,"sizes");
    guard sizes else { fail("missing workload sizes"); return; }
    var size .= sizes.first;
    var result=str("{\"name\":\"",test,"\",\"warmup\":",warmup,",\"sizes\":[");
    var out:u8[>..]=[];
    var first=0.0;
    var last=0.0;
    var lo:i64=0;
    var hi:i64=0;
    for c,i in cases {
        let n,valid=json::as_i64(size);
        if !valid || n!=binary::u32le(c.data,4) || c.name!=gen::string(spec,"entry") { fail(str(test," stale workload")); }
        if size { size .= size.next; }
        if i>0 { result.push(','); }
        format(result,"{\"size\":",n,",\"firstCallsMs\":[");
        var wall:f64[>..]=[];
        var cpu:f64[>..]=[];
        for j in 1+warmup+count {
            let process=cpu_ns();
            let start=clock_ns();
            call(h,c.name,c.input,c.data,c.output,out);
            let elapsed=(clock_ns()-start)*1e-6;
            let used=(cpu_ns()-process)*1e-6;
            check_result(c,out,test,j);
            if j<4 {
                if j!=0 { result.push(','); }
                format(result,elapsed);
            }
            if j>warmup { wall.push(elapsed); cpu.push(used); }
        }
        result.append("],\"samplesMs\":[");
        for x,j in wall { if j>0 { result.push(','); } format(result,x); }
        result.append("],\"processCpuSamplesMs\":[");
        for x,j in cpu { if j>0 { result.push(','); } format(result,x); }
        result.append("],\"milliseconds\":");
        last=summary(result,wall);
        if i==0 { first=last; lo=n; }
        hi=n;
        result.append(",\"processCpuMilliseconds\":");
        let _=summary(result,cpu);
        format(result,",\"nsPerUnit\":",last*1e6/pow(n as f64,dim as f64),",\"witness\":[");
        for j in 1..out.len/4 {
            if j>1 { result.push(','); }
            let word=binary::u32le(out,j*4);
            if c.output==3 || c.output==4 { json::format_number(result,binary::f32_of_bits(word)); }
            else { format(result,word); }
        }
        result.push(']');
        traffic(h,c,test,out,result);
        result.push('}');
    }
    if size { fail("missing size witness"); }
    let before=memory(h);
    for _ in (if expensive {4} else {16}) {
        for c,i in cases {
            call(h,c.name,c.input,c.data,c.output,out);
            check_result(c,out,test,i);
        }
    }
    if memory(h)!=before { fail(str(test," retained memory grew")); }
    let exponent=log(last/first)/log((hi as f64)/lo);
    format(result,"],\"scalingExponent\":",exponent,",\"memoryBytes\":",before,",\"replayGrowthBytes\":0}");
    print(result);
    write_stderr(str(test,": ",last," ms, ",before/1024," KiB\n"));
}

fn replay(filter:const u8[:], config:const u8[:]) {
    var doc=gen::Documents {};
    var specs:json::Node?=null;
    if config.len!=0 { specs .= gen::read(doc,config); if !specs { fail("missing workloads"); } }
    var bytes:u8[>..]=[];
    read_stdin(bytes);
    var at:i64=0;
    var ran=0;
    var out:u8[>..]=[];
    while at<bytes.len {
        if bytes[at]!=0 { fail("invalid case"); }
        at+=1;
        let test=label(bytes,at);
        var cases:Case[>..]=[];
        while at<bytes.len && bytes[at]!=0 {
            let name=label(bytes,at);
            let input=bytes[at];
            at+=1;
            let data=lanes(bytes,at);
            let output=bytes[at];
            at+=1;
            let expected=lanes(bytes,at);
            if input>5 || output>6 { fail("bad value tag"); }
            cases.push(Case{name,input,data,output,expected});
        }
        if cases.len==0 { fail("empty case"); }
        if config.len!=0 {
            if !starts_with(test,"bench::") { continue; }
            var found=false;
            if specs {
                var w .= specs.first;
                while w {
                    if gen::string(w,"name")==test[7..] {
                        let h=instance();
                        measured(h,test[7..],cases,w);
                        wtime_aot_drop(h);
                        found=true;
                        break;
                    }
                    w .= w.next;
                }
            }
            if !found { continue; }
            ran+=1;
            continue;
        }
        if filter.len!=0 && find(test,filter)<0 { continue; }
        let h=instance();
        var warm:u64=0;
        for c,i in cases {
            let start=clock_ns();
            if starts_with(test,"physics::physics_towers_") { tower(h,c,out); }
            else { call(h,c.name,c.input,c.data,c.output,out); }
            limits(test,c,i,cases.len,h,warm,clock_ns()-start);
            check_result(c,out,test,i);
            ran+=1;
        }
        wtime_aot_drop(h);
    }
    if ran==0 { fail("empty fixture selection"); }
    if config.len==0 { print(ran); }
}

// Ownership traffic is optional. Report only cumulative counters exported
// by this module, with one additional untimed invocation per size.
fn traffic(h:u64, c:Case, test:const u8[:], out:u8[>..]&, result:u8[>..]&) {
    let names:const u8[:][7]=["squid:rc_retains","squid:rc_releases","squid:rc_destroyed",
        "squid:cycle_passes","squid:cycle_vertices","squid:cycle_edges","squid:cycle_bytes"];
    var before:u32[7]=[0;7];
    var present:bool[7]=[false;7];
    var bits:u64=0;
    var kind:u8=0;
    for name,i in names {
        if wtime_aot_get_global(h,name[0],name.len,bits,kind)==0 {
            present[i]=true;
            before[i]=bits as! u32;
        }
    }
    call(h,c.name,c.input,c.data,c.output,out);
    check_result(c,out,test,0);
    result.append(",\"ownershipTraffic\":{");
    var comma=false;
    for name,i in names {
        if !present[i] { continue; }
        if wtime_aot_get_global(h,name[0],name.len,bits,kind)!=0 { fail("missing counter"); }
        if comma { result.push(','); }
        format(result,"\"",name,"\":",(bits as! u32)-before[i]);
        comma=true;
    }
    result.push('}');
}

// These are properties of the current runtime, so check them live in
// addition to the packet comparisons. Limits are in committed KiB.
fn limits(test:const u8[:], c:Case, i:i64, count:i64, h:u64, warm:u64&, elapsed:i64) {
    var kib:u64=0;
    var stable=false;
    if test=="algorithm::dense_bodies_and_snapshots_keep_committed_memory_bounded" {
        kib=40960;
        if c.name=="spatial_dense_refit" { kib=4096; }
        if c.name=="scene_dense" { kib=12288; }
    }
    if test=="ui_reference::ui_and_text_adversarial_workloads_reuse_bounded_memory" {
        kib=1024;
        if c.name=="ui_deep_tree" { kib=4096; }
        if c.name=="text_join_many" { kib=512; }
        stable=true;
    }
    if starts_with(test,"numeric_stress::signed_root") && i>=count-5 {
        kib=2048;
        stable=true;
    }
    if test=="animation_input::flock_witnesses_ordering_and_memory_plateau" && i>=count-33 {
        stable=true;
    }
    if kib>0 || stable {
        let bytes=memory(h);
        if kib>0 && bytes>kib*1024 { fail(str(test," ",c.name," committed ",bytes," bytes")); }
        if stable {
            if warm!=0 && bytes!=warm { fail(str(test," memory changed on replay")); }
            warm=bytes;
        }
    }
    if starts_with(test,"navigation::") && (c.name=="large" || c.name=="large_flow") && elapsed>=5000000000 {
        fail(str(test," exceeded five seconds"));
    }
    if (starts_with(test,"steering::") && (c.name=="crowd" || c.name=="flock_step") ||
        starts_with(test,"contact_fixtures::") && c.name=="thousand") && elapsed>=1000000000 {
        fail(str(test," exceeded one second"));
    }
}
