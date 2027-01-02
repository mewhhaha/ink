// Independent numerical checks without an associated Squid invocation.
import os;
import math;
import binary;

// Standalone wtime programs have no libm. These series only cover the
// ranges used below, keeping the reference independent of renderer code.
fn cosine(x: f64) -> f64 {
    // |x| <= pi.
    var term = 1.0;
    var sum = 1.0;
    for i in 1..16 {
        term *= -x*x / ((2*i-1)*(2*i));
        sum += term;
    }
    return sum;
}

fn angle(y: f64, x: f64) -> f64 {
    // For positive x, two half-angle reductions put |tan| below 0.42.
    var t = y/x;
    for _ in 2 { t /= 1.0 + sqrt(1.0+t*t); }
    var a = 0.0;
    for i in 18 { a = 1.0 / (35-2*i) - a*t*t; }
    return 4.0*t*a;
}

fn unit_power(x: f64, power: f64) -> f64 {
    if x == 0.0 { return 0.0; }
    // Normalize x to [sqrt(1/2), sqrt(2)] to bound the atanh series.
    let ln2 = 0.69314718055994530942;
    let bits = binary::bits_of_f64(x);
    var exponent = ((bits >> 52) as i64) - 1023;
    var m = binary::f64_of_bits((bits & 0x000fffffffffffff) | 0x3ff0000000000000);
    if m > 1.4142135623730951 { m *= 0.5; exponent++; }
    let z = (m-1.0)/(m+1.0);
    var a = 0.0;
    for i in 10 { a = 1.0/(19-2*i) + z*z*a; }
    let y = power * (2.0*z*a + exponent*ln2);
    if y < -700.0 { return 0.0; }
    // exp(y) = 2^k exp(y - k log 2), with |remainder| <= 0.347.
    let k = floor(y/ln2+0.5);
    let r = y - k*ln2;
    var value = 1.0;
    for i in 13 { value = 1.0 + r*value/(13-i); }
    return value * binary::f64_of_bits(((k+1023.0) as u64) << 52);
}

fn require(ok: bool, what: const u8[:]) {
    if !ok { write_stderr(str("Reference failed: ", what, "\n")); exit(1); }
}

fn product(a: f64[4], b: f64[4]) -> f64[4] {
    return [
        a[3]*b[0] + a[0]*b[3] + a[1]*b[2] - a[2]*b[1],
        a[3]*b[1] - a[0]*b[2] + a[1]*b[3] + a[2]*b[0],
        a[3]*b[2] + a[0]*b[1] - a[1]*b[0] + a[2]*b[3],
        a[3]*b[3] - a[0]*b[0] - a[1]*b[1] - a[2]*b[2],
    ];
}

fn swing_twist() {
    // Compose an X swing and a Y twist. Recover the twist by projecting
    // onto the Y axis, then remove it to measure the remaining swing.
    for pair in [[0.3,0.2], [0.9,-1.0], [0.0,2.0], [1.5,0.0]] {
        let x = pair[0] * 0.5;
        let y = pair[1] * 0.5;
        let q = product([cosine(PI/2 - x),0.0,0.0,cosine(x)], [0.0,cosine(PI/2 - y),0.0,cosine(y)]);
        let twist = 2.0 * angle(q[1], q[3]);
        let len = sqrt(q[1]*q[1] + q[3]*q[3]);
        let s = product(q, [0.0, -q[1]/len, 0.0, q[3]/len]);
        let swing = 2.0 * angle(sqrt(s[0]*s[0] + s[1]*s[1] + s[2]*s[2]), abs(s[3]));
        require(abs(swing-pair[0]) <= 1e-9 && abs(twist-pair[1]) <= 1e-9, "swing/twist");
    }
}

// Midpoint quadrature over cosine and azimuth. Mirror about the view plane
// to integrate just half of the azimuths. Each sample contributes D V nl.
const STEPS: i64 = 256;
fn sheen(nv: f64, roughness: f64, azimuth: const f64[:]) -> f64 {
    let v = sqrt(1.0 - nv*nv);
    let alpha = roughness * roughness;
    let normalization = (2.0 + 1.0/alpha) / TAU;
    let exponent = 0.5/alpha;
    var sum = 0.0;
    for i in STEPS {
        let nl = (i + 0.5)/STEPS;
        let ring = sqrt(1.0 - nl*nl);
        let visibility = 1.0 / (4.0*(nl + nv - nl*nv));
        for cosine in azimuth {
            // The squared length of two added unit vectors is 2 + 2 dot(v,l).
            let nh2 = (nv + nl)*(nv + nl) / (2.0 + 2.0*(v*ring*cosine + nv*nl));
            sum += normalization * unit_power(max(1.0-nh2, 0.0), exponent) * visibility * nl;
        }
    }
    return min(1.0, sum*TAU/STEPS/STEPS);
}

fn check_table() {
    let path = "lib/render/lighting.sq";
    var source: u8[>..] = [];
    require(read_file(path, source), path);
    let marker = "// sheen-table:begin\n";
    let at = find(source, marker);
    let start = at + marker.len;
    let end = find(source, "// sheen-table:end\n");
    require(at >= 0 && end > start, "sheen table markers");
    var table = str("const sheen_table: #[F32] = #[\n");
    var azimuth: f64[STEPS] = [0.0; STEPS];
    for j in STEPS { azimuth[j] = cosine((j + 0.5) * PI / STEPS); }
    var expected: f64[>..] = [];
    for row in 16 {
        let t = row/15.0;
        for column in 32 {
            let s = column/31.0;
            let value = sheen(max(s*s, 1e-5), 0.07 + 0.93*t*t, azimuth);
            expected.push(floor(value * 1e8 + 0.5)/1e8);
            if column%8 == 0 { table.append("  "); }
            else { table.push(' '); }
            format_flt(table, value, 8);
            table.push(',');
            if column%8 == 7 { table.push('\n'); }
        }
    }
    table.append("]\n\n");
    var flag: u8[>..] = [];
    if env("INK_WRITE_SHEEN_TABLE", flag) {
        require(write_file_atomic(path, str(source[..start], table, source[end..])), path);
        return;
    }
    var n = 0;
    for fragment in split(source[start..end], ',') {
        let token = trim(fragment);
        if token == "]" { continue; }
        let value, ok = parse_flt(trim(token[rfind(token, "\n")+1..]));
        if !ok || n >= expected.len || !(abs(value-expected[n]) <= 1e-8) {
            require(false, str("sheen table entry ", n, " ", token));
        }
        n++;
    }
    require(n == 32*16, "sheen table size");
}

fn main() {
    var filter: u8[>..] = [];
    let _ = env("PEN_TEST_FILTER", filter);
    let joint = "joint_limits::swing_twist_reference_matches_constructed_rotations";
    let table = "surface::sheen_table_in_the_source_is_the_quadrature";
    if filter.len == 0 || find(joint, filter) >= 0 { swing_twist(); print("ok ", joint); }
    if filter.len == 0 || find(table, filter) >= 0 { check_table(); print("ok ", table); }
}
