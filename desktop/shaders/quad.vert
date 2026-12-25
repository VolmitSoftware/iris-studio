#include "frame.glsl"
#include "looks.glsl"
#include "record.glsl"

centroid out vec2 vUv;
out vec3 vRay;
out float vNear;
flat out ivec3 vCell;
flat out ivec2 vFace;
flat out vec3 vColor;

void main() {
  vUv = vec2(0.);
  vRay = vColor = vec3(0.);
  vNear = 0.;
  vCell = ivec3(0);
  vFace = ivec2(0);
  gl_Position = vec4(2., 2., 2., 1.);
  ivec3 low = ivec3(frame.low.xyz), high = ivec3(frame.high.xyz), cell = cellOf();
  int side = int(record.y >> 27), axis = side < 2 ? 1 : side < 4 ? 0 : 2;
  if (cell[axis] < low[axis] || cell[axis] > high[axis]) return;
  int wide = int((record.y >> 16) & 31u) + 1, tall = int((record.y >> 21) & 63u) + 1;
  ivec3 size = side < 2 ? ivec3(tall, 1, wide) : side < 4 ? ivec3(1, tall, wide) : ivec3(wide, tall, 1);
  vec3 lo = vec3(max(cell, low)), hi = vec3(min(cell + size, high + 1));
  if (any(lessThanEqual(hi, lo))) return;
  float edge = (side & 1) == 0 ? hi[axis] : lo[axis];
  if (frame.forward.w > 0.) {
    vec3 closest = clamp(frame.eye.xyz, lo, hi);
    closest[axis] = edge;
    if (distance(closest, frame.eye.xyz) > frame.forward.w) return;
  }
  // Counterclockwise from outside for every side.
  vec2 c = vec2(float(gl_VertexIndex & 1), float(gl_VertexIndex >> 1));
  if (side == 1 || side == 2 || side == 5) c.x = 1. - c.x;
  vec3 at = side < 2 ? vec3(c.y, 0., c.x) : vec3(c.x, c.y, c.x);
  vec3 spread = (at * 2. - 1.) * frame.part.z;
  spread[axis] = 0.;
  vec3 pos = mix(lo, hi, at) + spread;
  pos[axis] = edge;
  vec3 local = pos - vec3(cell);
  int look = int(record.y & 0xffffu);
  vUv = side < 2 ? local.xz : vec2(side < 4 ? local.z : local.x, -local.y);
  vRay = pos * frame.eye.w - frame.eye.xyz;
  vNear = dot(frame.near, vec4(pos, 1.));
  vCell = ivec3(cell.xz, side >> 1);
  vFace = ivec2(int(light(side)), layerOf(look, side));
  vColor = averageOf(look);
  gl_Position = frame.clip * vec4(pos, 1.);
}
