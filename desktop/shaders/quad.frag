#include "frame.glsl"
#include "shade.glsl"

centroid in vec2 vUv;
in vec3 vRay;
in float vNear;
flat in ivec3 vCell;
flat in ivec2 vFace;
flat in vec3 vColor;

out vec4 color;

void main() {
  vec2 dx = dFdx(vUv), dy = dFdy(vUv);
  ivec2 f = ivec2(floor(vUv)), cell = vCell.xy + (vCell.z == 0 ? f : vCell.z == 1 ? ivec2(0, f.x) : ivec2(f.x, 0));
  if (frame.low.w > 1.) {
    color = lit(vColor, caveLight(vFace.x, vNear), cell, vRay);
  } else if (frame.low.w > 0.) {
    color = lit(vColor, vFace.x, cell, vRay);
  } else {
    vec4 texel = tile(vFace.y, vUv, dx, dy);
#ifdef HOLES
    if (texel.a < .5) discard;
#endif
    color = lit(texel.rgb, vFace.x, cell, vRay);
  }
}
