#include "frame.glsl"
#include "record.glsl"

/// Four texels per sheet of a block model, see RegionLooks.planes.
uniform sampler2D planes;

centroid out vec2 vUv;
centroid out vec3 vLocal;
out vec3 vRay;
flat out ivec3 vCell;
flat out ivec2 vFace;

vec4 planeAt(int i) { return texelFetch(planes, ivec2(i & 1023, i >> 10), 0); }

void main() {
  vUv = vec2(0.);
  vLocal = vRay = vec3(0.);
  vCell = ivec3(0);
  vFace = ivec2(0);
  gl_Position = vec4(2., 2., 2., 1.);
  ivec3 low = ivec3(frame.low.xyz), high = ivec3(frame.high.xyz), cell = cellOf();
  if (any(lessThan(cell, low)) || any(greaterThan(cell, high))) return;
  if (frame.part.y > 0. && all(greaterThan(cell, low)) && all(lessThan(cell, high))) return;
  if (frame.forward.w > 0. && distance(frame.eye.xyz, vec3(cell) + .5) > frame.forward.w + 2.) return;
  int i = int(record.y) * 4;
  vec4 a = planeAt(i), b = planeAt(i + 1), c = planeAt(i + 2), d = planeAt(i + 3);
  int meta = int(a.w), front = (meta >> 12) & 7, back = (meta >> 15) & 7;
  vec3 toward = frame.eye.xyz - (vec3(cell) + a.xyz) * frame.eye.w;
  bool facing = dot(cross(c.xyz, b.xyz), toward) > 0.;
  if (!facing && back == 7) return;
  vec2 q = vec2(float(gl_VertexIndex & 1), float(gl_VertexIndex >> 1));
  vLocal = a.xyz + b.xyz * q.x + c.xyz * q.y;
  if (!facing) q.x = 1. - q.x;
  vUv = vec2(b.w, c.w) + d.xy * q.x + d.zw * q.y;
  vCell = cell;
  vFace = ivec2(int(light(facing ? front : back)), meta & 0xfff);
  vec3 pos = vec3(cell) + vLocal;
  vRay = pos * frame.eye.w - frame.eye.xyz;
  gl_Position = frame.clip * vec4(pos, 1.);
}
