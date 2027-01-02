import binary;
import std;
import math;

// Feed each complete simulation state into the next step. Checking only
// the last packet against the reference saves 120 MiB of repeated states.
fn tower(h:u64, c:Case, out:u8[>..]&) {
    var state:u8[>..]=[];
    state.append(c.data);
    for _ in 300 {
        call(h,"step",4,state,4,out);
        call(h,"step",4,out,4,state);
    }
    out.clear();
    out.append(state);
    fn lane(i:i64) -> f64 { return binary::f32_of_bits(binary::u32le(state,4+i*4)); }
    let count=(lane(13) as i64)-1;
    let sleep=lane(14+75+25)==1.0;
    let drift=if sleep {0.06} else if count==50 {0.2} else {0.4};
    let sag=if sleep {0.5} else if count==50 {0.45} else {0.55};
    for i in count {
        let o=14+75*(i+1);
        if !(abs(lane(o+1))<drift && abs(lane(o+3))<drift && abs(lane(o+2)-(0.5+i))<sag) {
            fail(str("tower drift at ",i));
        }
        if (!sleep || i==count-1) && (lane(o+33)==1.0)!=sleep { fail("unexpected sleep state"); }
    }
}
