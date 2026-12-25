#include "frame.glsl"

/// A corner of the unit square. Flutter GPU crashes on a vertex shader without an input.
in vec2 corner;

out vec3 vPos;
out vec3 vRay;
out float vNear;

void main() {
  int side = int(frame.part.x), axis = side < 2 ? 1 : side < 4 ? 0 : 2;
  vec3 lo = frame.low.xyz, hi = frame.high.xyz + 1.;
  vPos = mix(lo, hi, side < 2 ? corner.yxx : corner.xyx);
  vPos[axis] = (side & 1) == 0 ? hi[axis] : lo[axis];
  vRay = vPos * frame.eye.w - frame.eye.xyz;
  vNear = dot(frame.near, vec4(vPos, 1.));
  gl_Position = frame.clip * vec4(vPos, 1.);
}
