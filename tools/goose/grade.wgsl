@group(0) @binding(0) var<uniform> g: Grade;
@group(0) @binding(1) var<storage, read> inputs: array<vec4f>;
@group(0) @binding(2) var lut_a: texture_2d<f32>;
@group(0) @binding(3) var lut_b: texture_2d<f32>;

@vertex fn vertex(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f {
  let p = vec2f(f32((i << 1u) & 2u), f32(i & 2u));
  return vec4f(2.0 * p - 1.0, 0.0, 1.0);
}

@fragment fn fragment(@builtin(position) pos: vec4f) -> @location(0) vec4f {
  let i = u32(pos.x) * 2u;
  let a = inputs[i];
  return vec4f(grade_apply(g, lut_a, lut_b, a.xyz, vec2f(a.w, inputs[i + 1u].x)), 0.0);
}
