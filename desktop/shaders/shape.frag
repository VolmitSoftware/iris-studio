#include "frame.glsl"
#include "shade.glsl"

centroid in vec2 vUv;
centroid in vec3 vLocal;
in vec3 vRay;
flat in ivec3 vCell;
flat in ivec2 vFace;

out vec4 color;

void main() {
  vec2 dx = dFdx(vUv), dy = dFdy(vUv);
  vec3 pos = vec3(vCell) + vLocal;
  // Less tolerance than this gets lost in the large coordinates of a region.
  vec3 out3 = step(pos, frame.low.xyz - 1e-3) * frame.lowCut.xyz + step(frame.high.xyz + 1.001, pos) * frame.highCut.xyz;
  if (out3.x + out3.y + out3.z > 0.) discard;
  // The far edge would wrap around to the first texel.
  vec4 texel = tile(vFace.y, clamp(vUv, 0., .9999), dx, dy);
  if (texel.a < .5) discard;
#ifdef WET
  // The water in front of the sheet covers it, from where the ray enters the cell.
  vec3 ray = normalize(vRay), inside = clamp(vLocal, 0., 1.);
  bvec3 along = lessThan(abs(ray), vec3(1e-6));
  vec3 back = mix((inside - step(ray, vec3(0.))) / mix(ray, vec3(1e-6), along), vec3(9.), along);
  float depth = min(back.x, min(back.y, back.z));
  vec3 entry = inside - ray * depth;
  vec2 at = back.x == depth ? vec2(entry.z, -entry.y) : back.y == depth ? entry.xz : vec2(entry.x, -entry.y);
  vec4 fluid = texelAt(int(frame.more.w), at);
  if (depth > 1e-4) texel.rgb = mix(texel.rgb, fluid.rgb, floor(fluid.a * 255. * min(1., depth) + .5) / 255.);
  vec4 clip = frame.clip * vec4(vec3(vCell) + entry, 1.);
  // The four samples of a pixel share this depth, while those of the water face follow its slope.
  float z = clip.z / clip.w;
  gl_FragDepth = z - .5 * fwidth(z) - 1e-6;
#endif
  // A part over a neighboring column takes the shade of that column.
  vec2 over = min(step(vec2(1.0001), vLocal.xz) + step(vec2(1e-4), -vLocal.xz), 1.);
  color = lit(texel.rgb, vFace.x, vCell.xz + ivec2(floor(vLocal.xz) * over), vRay);
}
