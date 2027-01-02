struct Scene {
  view: mat4x4f,
  projection: mat4x4f,
  ambient: vec4f,
  light_direction: vec4f,
  light_color: vec4f,
  light_view_projection: mat4x4f,
  shadow: vec4f,
  zenith: vec4f,
  horizon: vec4f,
  ground: vec4f,
  eye: vec4f,
};
struct Draw {
  model: mat4x4f,
  normal: mat4x4f,
  color: vec4f,
  settings: vec4f,
  parameters: vec4f,
  extra: array<vec4f, 32>,
  surface: array<vec4f, 5>,
};
@group(0) @binding(0) var<uniform> scene: Scene;
@group(1) @binding(0) var<uniform> draw: Draw;
@group(1) @binding(1) var atlas_tex: texture_2d<f32>;
@group(1) @binding(2) var atlas_sampler: sampler;

struct Out {
  @builtin(position) pos: vec4f,
  @location(0) uv: vec2f,
  @location(1) @interpolate(flat) rect: vec4f,
  @location(2) @interpolate(flat) light: f32,
  @location(3) dir: vec3f,
};

fn decode_rect(pxy: f32, pwh: f32) -> vec4f {
  let xy = u32(max(pxy, 0.0) + 0.5);
  let wh = u32(max(pwh, 0.0) + 0.5);
  return vec4f(
    f32(xy & 2047u),
    f32((xy >> 11u) & 2047u),
    max(f32(wh & 2047u), 1.0),
    max(f32((wh >> 11u) & 2047u), 1.0),
  );
}

fn build_out(model: mat4x4f, position: vec3f, uv: vec2f, params: vec4f) -> Out {
  let world = (model * vec4f(position, 1.0)).xyz;
  return Out(
    scene.projection * scene.view * vec4f(world, 1.0),
    uv,
    decode_rect(params.x, params.y),
    params.z,
    world - scene.eye.xyz,
  );
}

@vertex fn vertex(@location(0) position: vec3f, @location(2) uv: vec2f) -> Out {
  return build_out(draw.model, position, uv, draw.parameters);
}

@vertex fn vertex_instanced(
  @location(0) position: vec3f,
  @location(2) uv: vec2f,
  @location(3) m0: vec4f,
  @location(4) m1: vec4f,
  @location(5) m2: vec4f,
  @location(6) m3: vec4f,
  @location(7) params: vec4f,
) -> Out {
  return build_out(mat4x4f(m0, m1, m2, m3), position, uv, params);
}

fn srgb_encode(light: vec3f) -> vec3f {
  let l = max(light, vec3f(0.0));
  return select(1.055 * pow(l, vec3f(1.0 / 2.4)) - 0.055, l * 12.92, l <= vec3f(0.0031308));
}

@fragment fn fragment(in: Out) -> @location(0) vec4f {
  let local = clamp(in.uv, vec2f(0.0), vec2f(0.9999));
  var shade = in.light * max(0.38, 1.0 - length(in.dir) / 1800.0);
  shade = floor((0.10 + shade * 0.90) * 24.0) / 24.0;
  let texel = in.rect.xy + clamp(floor(local * in.rect.zw), vec2f(0.0), in.rect.zw - vec2f(1.0));
  let sample_color = textureLoad(atlas_tex, vec2i(texel), 0);
  if (sample_color.a < 0.5) {
    discard;
  }
  return vec4f(srgb_encode(sample_color.rgb) * shade, 1.0);
}
