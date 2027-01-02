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
  @location(0) world: vec3f,
  @location(1) uv: vec2f,
  @location(2) params: vec4f,
};

fn build_out(model: mat4x4f, position: vec3f, uv: vec2f, params: vec4f) -> Out {
  let w = model * vec4f(position, 1.0);
  return Out(scene.projection * scene.view * w, w.xyz, uv, params);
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
  let model = mat4x4f(m0, m1, m2, m3);
  return build_out(model, position, uv, params);
}

fn srgb_encode(light: vec3f) -> vec3f {
  let l = max(light, vec3f(0.0));
  return select(1.055 * pow(l, vec3f(1.0 / 2.4)) - 0.055, l * 12.92, l <= vec3f(0.0031308));
}

@fragment fn fragment(in: Out) -> @location(0) vec4f {
  let tile = clamp(i32(in.params.x + 0.5), 0, 15);
  let shade = in.params.y;
  let day = clamp(scene.light_color.x, 0.0, 1.0);
  let u = 0.5 + (in.uv.x - 0.5) * 0.25;
  let v = 0.5 + (in.uv.y - 0.5) * 0.25;
  let tx = clamp(i32(floor(u * 16.0)), 0, 15);
  let ty = clamp(i32(floor(v * 16.0)), 0, 15);
  let base = srgb_encode(textureLoad(atlas_tex, vec2i(tile * 16 + tx, ty), 0).rgb);
  var light = mix(vec3f(0.10, 0.14, 0.23), vec3f(0.64, 0.73, 0.82) * 0.48, day);
  light += vec3f(0.66, 0.59, 0.43) * 0.5 * day;
  light *= shade;
  let color = base * light;
  let dist = length(scene.eye.xyz - in.world);
  let fog = smoothstep(34.0, 83.0, dist);
  return vec4f(mix(color, scene.horizon.rgb, fog), 1.0);
}
