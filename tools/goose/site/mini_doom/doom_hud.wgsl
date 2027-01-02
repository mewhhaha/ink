@group(0) @binding(0) var<uniform> screen: vec4f;
struct SpriteData {
  rect: vec4f,
  uv: vec4f,
  color: vec4f,
  parameters: vec4f,
};
@group(0) @binding(1) var<storage, read> sprites: array<SpriteData>;
@group(0) @binding(2) var atlas: texture_2d<f32>;
@group(0) @binding(3) var atlas_sampler: sampler;

struct Out {
  @builtin(position) pos: vec4f,
  @location(0) uv: vec2f,
  @location(1) @interpolate(flat) rect: vec4f,
  @location(2) color: vec4f,
  @location(3) @interpolate(flat) mode: f32,
};

@vertex fn vertex(@builtin(vertex_index) v: u32, @builtin(instance_index) i: u32) -> Out {
  let corners = array<vec2f, 6>(
    vec2f(0.0, 0.0), vec2f(1.0, 0.0), vec2f(0.0, 1.0),
    vec2f(0.0, 1.0), vec2f(1.0, 0.0), vec2f(1.0, 1.0),
  );
  let s = sprites[i];
  let c = corners[v];
  let mode = s.parameters.x;
  var px: vec2f;
  if (mode >= 1.5) {
    let a = s.rect.xy;
    let b = s.rect.zw;
    let d = b - a;
    let len = max(length(d), 0.1);
    let n = vec2f(-d.y, d.x) * (s.parameters.y / len);
    px = mix(a, b, c.x) + n * (c.y * 2.0 - 1.0);
  } else {
    px = s.rect.xy + c * s.rect.zw;
  }
  let ndc = vec2f(px.x / max(screen.x, 1.0) * 2.0 - 1.0, 1.0 - px.y / max(screen.y, 1.0) * 2.0);
  return Out(vec4f(ndc, 0.0, 1.0), c, s.uv, s.color, mode);
}

fn srgb_encode(light: vec3f) -> vec3f {
  let l = max(light, vec3f(0.0));
  return select(1.055 * pow(l, vec3f(1.0 / 2.4)) - 0.055, l * 12.92, l <= vec3f(0.0031308));
}

@fragment fn fragment(in: Out) -> @location(0) vec4f {
  if (in.mode < 0.5 || in.mode >= 1.5) {
    return in.color;
  }
  let texel = in.rect.xy + clamp(floor(in.uv * in.rect.zw), vec2f(0.0), in.rect.zw - vec2f(1.0));
  let sample_color = textureLoad(atlas, vec2i(texel), 0);
  return vec4f(srgb_encode(sample_color.rgb) * in.color.rgb, sample_color.a * in.color.a);
}
