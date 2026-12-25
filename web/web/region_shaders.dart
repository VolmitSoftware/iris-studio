/// Faces, sheets and cut images share the light and texture rules of
/// RegionOrbit and RegionWalk. Integer steps match its 8 bit shading.
const String _head = '''#version 300 es
precision highp float;
precision highp int;
precision highp usampler2D;
precision highp sampler2D;
precision mediump sampler2DArray;
''';

String _defines(Set<String> flags) => <String>[for (final String f in flags) '#define $f\n'].join();

/// Lights a texel. WALK adds distance fog in the color of the sky behind it.
const String _shade = '''
uniform int uJitter;
uniform float uDim;
out vec4 color;
#ifdef WALK
uniform vec3 uForward;
in vec3 vEye;
vec3 sky() {
  float rise = vEye.y / dot(vEye, uForward);
  return floor(vec3(171., 217., 255.) * clamp(floor(250.5 - 55. * rise), 155., 255.) / 256.);
}
#endif
void emit(vec3 texel, int light, ivec2 cell) {
  light -= (cell.x * 13 ^ cell.y * 37) & uJitter;
  vec3 c = floor(texel * 255. + .5);
#ifdef WALK
  float fog = clamp(length(vEye) / 51. * 1.6 - .6, 0., 1.);
  c = floor(c * floor(float(light) * (1. - fog) + .5) / 256.) + floor(sky() * floor(fog * 255. + .5) / 256.);
#else
  c = floor(c * float(light) / 256.);
#endif
  color = vec4(c / 255., 1.) * uDim;
}
''';

const String _looks = '''
uniform usampler2D uLooks;
uvec4 look(uint i) { return texelFetch(uLooks, ivec2(int(i & 1023u), int(i >> 10)), 0); }
int layer(uvec4 l, int side) {
  uint pair = side < 2 ? l.x : side < 4 ? l.y : l.z;
  return int((side & 1) == 0 ? pair & 0xffffu : pair >> 16);
}
vec3 average(uvec4 l) {
  return vec3(float(l.w & 255u), float((l.w >> 8) & 255u), float((l.w >> 16) & 255u)) / 255.;
}
''';

/// Records live in a texture and a shared index buffer draws them. Instancing
/// is slower: some drivers set up every four vertex instance as its own draw.
const String _record = '''
uniform highp usampler2D uQuads;
uniform int uBase;
uniform ivec2 uAt;
#define RECORD int row = (gl_VertexID >> 2) + uBase, corner = gl_VertexID & 3; uvec2 aQuad = texelFetch(uQuads, ivec2(row & 2047, row >> 11), 0).rg;
''';

String quadVertex(Set<String> flags) => '''$_head${_defines(flags)}
${_record}uniform mat4 uView;
uniform ivec3 uMin, uMax;
uniform float uBleed;
uniform int uLight[6];
uniform vec4 uNear;
$_looks
out vec2 vUv;
flat out ivec3 vCell;
flat out ivec2 vFace;
flat out vec3 vColor;
#ifdef WALK
uniform vec3 uEye;
out vec3 vEye;
#endif
#ifdef CAVES
out float vNear;
#endif
void main() {
  RECORD
  gl_Position = vec4(2., 2., 2., 1.);
  ivec3 cell = ivec3(aQuad.x & 63u, aQuad.x >> 12, (aQuad.x >> 6) & 63u);
  cell.xz += uAt;
  int side = int(aQuad.y >> 27);
  int axis = side < 2 ? 1 : side < 4 ? 0 : 2;
  if (cell[axis] < uMin[axis] || cell[axis] > uMax[axis]) return;
  int wide = int((aQuad.y >> 16) & 31u) + 1, tall = int((aQuad.y >> 21) & 63u) + 1;
  ivec3 size = side < 2 ? ivec3(tall, 1, wide) : side < 4 ? ivec3(1, tall, wide) : ivec3(wide, tall, 1);
  vec3 lo = vec3(max(cell, uMin)), hi = vec3(min(cell + size, uMax + 1));
  if (any(lessThanEqual(hi, lo))) return;
  float edge = (side & 1) == 0 ? hi[axis] : lo[axis];
#ifdef WALK
  vec3 near = clamp(uEye, lo, hi);
  near[axis] = edge;
  if (distance(near, uEye) > 51.) return;
#endif
  // Counterclockwise from outside for every side.
  vec2 c = vec2(float(corner & 1), float(corner >> 1));
  if (side == 1 || side == 2 || side == 5) c.x = 1. - c.x;
  vec3 at = side < 2 ? vec3(c.y, 0., c.x) : vec3(c.x, c.y, c.x);
  vec3 spread = (at * 2. - 1.) * uBleed;
  spread[axis] = 0.;
  vec3 pos = mix(lo, hi, at) + spread;
  pos[axis] = edge;
  vec3 local = pos - vec3(cell);
  vUv = side < 2 ? local.xz : vec2(side < 4 ? local.z : local.x, -local.y);
  vCell = ivec3(cell.xz, side >> 1);
  uvec4 l = look(aQuad.y & 0xffffu);
  vFace = ivec2(uLight[side], layer(l, side));
  vColor = average(l);
#ifdef WALK
  vEye = pos - uEye;
#endif
#ifdef CAVES
  vNear = dot(uNear, vec4(pos, 1.));
#endif
  gl_Position = uView * vec4(pos, 1.);
}
''';

String quadFragment(Set<String> flags) => '''$_head${_defines(flags)}
uniform sampler2DArray uTiles;
in vec2 vUv;
flat in ivec3 vCell;
flat in ivec2 vFace;
flat in vec3 vColor;
#ifdef CAVES
in float vNear;
#endif
$_shade
void main() {
  ivec2 f = ivec2(floor(vUv));
  ivec2 cell = vCell.xy + (vCell.z == 0 ? f : vCell.z == 1 ? ivec2(0, f.x) : ivec2(f.x, 0));
#ifdef CAVES
  emit(vColor, vFace.x - int(clamp(floor(vNear * 58. + .5), 0., 82.)), cell);
#elif defined(FLAT)
  emit(vColor, vFace.x, cell);
#else
  vec4 texel = texture(uTiles, vec3(vUv, float(vFace.y)));
#ifdef CUTOUT
  if (texel.a < .5) discard;
#endif
  emit(texel.rgb, vFace.x, cell);
#endif
}
''';

/// Models are stored once per block state as sheets in cell coordinates.
String shapeVertex(Set<String> flags) => '''$_head${_defines(flags)}
${_record}uniform mat4 uView;
uniform ivec3 uMin, uMax;
uniform int uLight[6];
uniform vec4 uToward;
uniform bool uBuried;
uniform sampler2D uPlanes;
out vec2 vUv;
out vec3 vLocal;
flat out ivec3 vCell;
flat out ivec2 vFace;
#ifdef WALK
uniform vec3 uEye;
out vec3 vEye;
#endif
vec4 plane(int i) { return texelFetch(uPlanes, ivec2(i & 1023, i >> 10), 0); }
void main() {
  RECORD
  gl_Position = vec4(2., 2., 2., 1.);
  ivec3 cell = ivec3(aQuad.x & 63u, aQuad.x >> 12, (aQuad.x >> 6) & 63u);
  cell.xz += uAt;
  if (any(lessThan(cell, uMin)) || any(greaterThan(cell, uMax))) return;
  if (uBuried && all(greaterThan(cell, uMin)) && all(lessThan(cell, uMax))) return;
  int i = int(aQuad.y) * 4;
  vec4 a = plane(i), b = plane(i + 1), c = plane(i + 2), d = plane(i + 3);
  int meta = int(a.w);
  int front = (meta >> 12) & 7, back = (meta >> 15) & 7;
  vec3 normal = cross(c.xyz, b.xyz);
#ifdef WALK
  vec3 toward = uEye - vec3(cell) - a.xyz;
  if (distance(uEye, vec3(cell) + .5) > 53.) return;
#else
  vec3 toward = uToward.xyz - uToward.w * (vec3(cell) + a.xyz);
#endif
  bool facing = dot(normal, toward) > 0.;
  if (!facing && back == 7) return;
  vec2 q = vec2(float(corner & 1), float(corner >> 1));
  vLocal = a.xyz + b.xyz * q.x + c.xyz * q.y;
  if (!facing) q.x = 1. - q.x;
  vUv = vec2(b.w, c.w) + d.xy * q.x + d.zw * q.y;
  vCell = cell;
  vFace = ivec2(uLight[facing ? front : back], meta & 0xfff);
  vec3 pos = vec3(cell) + vLocal;
#ifdef WALK
  vEye = pos - uEye;
#endif
  gl_Position = uView * vec4(pos, 1.);
}
''';

/// WET replaces the texel with the water in front of it and moves the depth
/// to where the ray enters the cell, just ahead of the water face itself.
String shapeFragment(Set<String> flags) => '''$_head${_defines(flags)}
uniform sampler2DArray uTiles;
uniform mat4 uView;
uniform ivec3 uMin, uMax;
uniform bvec3 uLowCut, uHighCut;
in vec2 vUv;
in vec3 vLocal;
flat in ivec3 vCell;
flat in ivec2 vFace;
#ifdef WET
uniform vec4 uToward;
uniform int uFluid;
#endif
$_shade
void main() {
  vec3 pos = vec3(vCell) + vLocal;
  if (any(lessThan(pos, vec3(uMin))) || any(greaterThan(pos, vec3(uMax + 1)))) {
    if (any(bvec3(uLowCut.x && pos.x < float(uMin.x), uLowCut.y && pos.y < float(uMin.y), uLowCut.z && pos.z < float(uMin.z))) ||
        any(bvec3(uHighCut.x && pos.x > float(uMax.x + 1), uHighCut.y && pos.y > float(uMax.y + 1), uHighCut.z && pos.z > float(uMax.z + 1)))) discard;
  }
  // The far edge would wrap around to the first texel.
  vec4 texel = texture(uTiles, vec3(clamp(vUv, 0., .9999), float(vFace.y)));
  if (texel.a < .5) discard;
#ifdef WET
#ifdef WALK
  vec3 ray = normalize(vEye);
#else
  vec3 ray = normalize(uToward.w * pos - uToward.xyz);
#endif
  vec3 inside = clamp(vLocal, 0., 1.);
  vec3 back = (inside - step(ray, vec3(0.))) / mix(ray, vec3(1e-6), lessThan(abs(ray), vec3(1e-6)));
  back = mix(back, vec3(9.), lessThan(abs(ray), vec3(1e-6)));
  float depth = min(back.x, min(back.y, back.z));
  vec3 entry = inside - ray * depth;
  int axis = back.x == depth ? 0 : back.y == depth ? 1 : 2;
  vec2 at = axis == 1 ? entry.xz : vec2(axis == 0 ? entry.z : entry.x, -entry.y);
  vec4 fluid = textureLod(uTiles, vec3(at, float(uFluid)), 0.);
  float alpha = floor(fluid.a * 255. * min(1., depth) + .5) / 255.;
  if (depth > 1e-4) texel.rgb = mix(texel.rgb, fluid.rgb, alpha);
  vec4 clip = uView * vec4(vec3(vCell) + entry, 1.);
  gl_FragDepth = clip.z / clip.w * .5 + .5 - 2e-6;
#endif
  // A part over a neighboring column takes the shade of that column.
  vec2 over = min(step(vec2(1.0001), vLocal.xz) + step(vec2(1e-4), -vLocal.xz), 1.);
  emit(texel.rgb, vFace.x, vCell.xz + ivec2(floor(vLocal.xz) * over));
}
''';

/// One side of the cut box. The material of every cell on it comes from an
/// image of looks, so moving a cut never rebuilds a mesh.
const String cutVertex = '''$_head
uniform mat4 uView;
uniform ivec3 uMin, uMax;
uniform int uSide;
uniform vec4 uNear;
out vec3 vPos;
out float vNear;
void main() {
  vec2 c = vec2(float(gl_VertexID & 1), float(gl_VertexID >> 1));
  vec3 lo = vec3(uMin), hi = vec3(uMax + 1);
  vPos = mix(lo, hi, uSide < 2 ? vec3(c.y, 0., c.x) : vec3(c.x, c.y, c.x));
  int axis = uSide < 2 ? 1 : uSide < 4 ? 0 : 2;
  vPos[axis] = (uSide & 1) == 0 ? hi[axis] : lo[axis];
  vNear = dot(uNear, vec4(vPos, 1.));
  gl_Position = uView * vec4(vPos, 1.);
}
''';

String cutFragment(Set<String> flags) => '''$_head${_defines(flags)}
uniform sampler2DArray uTiles;
uniform usampler2D uCut;
uniform ivec3 uMin, uMax;
uniform int uSide;
uniform int uLight[6];
in vec3 vPos;
in float vNear;
$_looks$_shade
void main() {
  ivec3 cell = clamp(ivec3(floor(vPos)), uMin, uMax);
  ivec2 at = uSide < 2 ? cell.xz : uSide < 4 ? cell.zy : cell.xy;
  vec2 uv = uSide < 2 ? vPos.xz : vec2(uSide < 4 ? vPos.z : vPos.x, -vPos.y);
  vec2 dx = dFdx(uv), dy = dFdy(uv);
  uint id = texelFetch(uCut, at, 0).r;
  if (id == 0u) discard;
  uvec4 l = look(id);
#ifdef CAVES
  emit(average(l), uLight[uSide] - int(clamp(floor(vNear * 58. + .5), 0., 82.)), cell.xz);
#elif defined(FLAT)
  emit(average(l), uLight[uSide], cell.xz);
#else
  int tile = layer(l, uSide);
  if (tile == 0xffff) discard;
  vec4 texel = textureGrad(uTiles, vec3(uv, float(tile)), dx, dy);
  if (texel.a < .5) discard;
  emit(texel.rgb, uLight[uSide], cell.xz);
#endif
}
''';

const String skyVertex = '''$_head
out vec2 vAt;
void main() {
  vAt = vec2(float((gl_VertexID << 1) & 2), float(gl_VertexID & 2)) * 2. - 1.;
  gl_Position = vec4(vAt, 1., 1.);
}
''';

const String skyFragment = '''$_head
uniform vec3 uTilt;
in vec2 vAt;
out vec4 color;
void main() {
  float rise = uTilt.x + vAt.y * uTilt.z * uTilt.y;
  color = vec4(floor(vec3(171., 217., 255.) * clamp(floor(250.5 - 55. * rise), 155., 255.) / 256.) / 255., 1.);
}
''';
