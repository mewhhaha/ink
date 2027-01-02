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
  @location(1) color: vec4f,
  @location(2) params: vec4f,
};

@vertex fn vertex(@builtin(vertex_index) v: u32, @builtin(instance_index) i: u32) -> Out {
  let corners = array<vec2f, 6>(
    vec2f(0.0, 0.0), vec2f(1.0, 0.0), vec2f(0.0, 1.0),
    vec2f(0.0, 1.0), vec2f(1.0, 0.0), vec2f(1.0, 1.0),
  );
  let s = sprites[i];
  let c = corners[v];
  let px = s.rect.xy + c * s.rect.zw;
  let ndc = vec2f(px.x / max(screen.x, 1.0) * 2.0 - 1.0, 1.0 - px.y / max(screen.y, 1.0) * 2.0);
  let uv = mix(s.uv.xy, s.uv.zw, c);
  return Out(vec4f(ndc, 0.0, 1.0), uv, s.color, s.parameters);
}

fn srgb_encode(light: vec3f) -> vec3f {
  let l = max(light, vec3f(0.0));
  return select(1.055 * pow(l, vec3f(1.0 / 2.4)) - 0.055, l * 12.92, l <= vec3f(0.0031308));
}

@fragment fn fragment(in: Out) -> @location(0) vec4f {
  if (in.params.x < 0.5) {
    return in.color;
  }
  let dims = vec2i(textureDimensions(atlas, 0));
  let coord = clamp(vec2i(floor(in.uv * vec2f(dims))), vec2i(0, 0), dims - vec2i(1, 1));
  let texel = textureLoad(atlas, coord, 0);
  return vec4f(srgb_encode(texel.rgb) * in.color.rgb, texel.a * in.color.a);
}
