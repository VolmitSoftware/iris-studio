/// 16 x 16 faces, 64 to a row, with four smaller levels of their own.
uniform sampler2D tiles;

ivec2 texelOf(vec2 uv, int size) { return ivec2(floor(uv * float(size))) & (size - 1); }

vec4 texelAt(int layer, vec2 uv) {
  return texelFetch(tiles, ivec2(layer & 63, layer >> 6) * 16 + texelOf(uv, 16), 0);
}

/// Many texels under one pixel show their average. The holes stay those of the
/// face itself, or plants would fade away with the distance.
vec4 tile(int layer, vec2 uv, vec2 dx, vec2 dy) {
  vec4 texel = texelAt(layer, uv);
  float texels = abs(dx.x * dy.y - dx.y * dy.x) * 256.;
  if (texels > 2. && texel.a > .5) {
    int level = min(int(.5 * log2(texels) + .5), 4), size = 16 >> level;
    texel.rgb = texelFetch(tiles, ivec2(layer & 63, layer >> 6) * size + texelOf(uv, size), level).rgb;
  }
  return texel;
}

/// Fog has the color of the sky behind it.
vec3 skyAt(float rise) {
  return floor(vec3(171., 217., 255.) * clamp(floor(250.5 - 55. * rise), 155., 255.) / 256.);
}

vec4 lit(vec3 texel, int light, ivec2 cell, vec3 ray) {
  light -= (cell.x * 13 ^ cell.y * 37) & int(frame.more.z);
  vec3 c = floor(texel * 255. + .5);
  if (frame.forward.w > 0.) {
    float fog = clamp(length(ray) / frame.forward.w * 1.6 - .6, 0., 1.);
    vec3 sky = skyAt(ray.y / dot(ray, frame.forward.xyz));
    c = floor(c * floor(float(light) * (1. - fog) + .5) / 256.) + floor(sky * floor(fog * 255. + .5) / 256.);
  } else {
    c = floor(c * float(light) / 256.);
  }
  return vec4(c / 255., 1.) * frame.high.w;
}

int caveLight(int light, float near) { return light - int(clamp(floor(near * 58. + .5), 0., 82.)); }
