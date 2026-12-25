#include "frame.glsl"
#include "looks.glsl"
#include "shade.glsl"

/// The look of every block on this side of the box, low byte first. A cut only
/// changes this image, never a mesh.
uniform sampler2D cut;

in vec3 vPos;
in vec3 vRay;
in float vNear;

out vec4 color;

/// The four samples of a pixel, seen from its middle. Metal and Vulkan agree on them.
const vec2 samples[4] = vec2[](vec2(-.125, -.375), vec2(.375, -.125), vec2(-.375, .125), vec2(.125, .375));

vec2 uvOf(vec3 at, int side) { return side < 2 ? at.xz : vec2(side < 4 ? at.z : at.x, -at.y); }

vec3 inBox(vec3 at) { return clamp(at, frame.low.xyz, frame.high.xyz + .999); }

/// The texel of the cut at a place. The alpha is 0 in a hole and -1 where no block is.
vec4 solidAt(vec3 at, int side, vec2 dx, vec2 dy) {
  ivec3 cell = ivec3(floor(at));
  vec4 pair = texelFetch(cut, side < 2 ? cell.xz : side < 4 ? cell.zy : cell.xy, 0);
  int look = int(pair.r * 255. + .5) + int(pair.g * 255. + .5) * 256;
  if (look == 0) return vec4(-1.);
  if (frame.low.w > 0.) return vec4(averageOf(look), 1.);
  int layer = layerOf(look, side);
  return layer == 0xffff ? vec4(-1.) : tile(layer, uvOf(at, side), dx, dy);
}

void main() {
  int side = int(frame.part.x), shade = int(light(side));
  vec3 across = dFdx(vPos), down = dFdy(vPos), at = inBox(vPos);
  vec2 dx = uvOf(across, side), dy = uvOf(down, side);
  vec4 middle = solidAt(at, side, dx, dy), texel = middle;
  int mask = middle.a < .5 ? 0 : 15;
  // Beside an opening every sample has to find its own block, or the background shines through.
  for (int i = 0; i < 4 && frame.part.w > 1.; i++) {
    vec3 own = inBox(vPos + across * samples[i].x + down * samples[i].y);
    if (floor(own) == floor(inBox(vPos))) continue;
    vec4 found = solidAt(own, side, dx, dy);
    if (found.a < 0.) mask &= ~(1 << i);
    if (middle.a >= .5 || found.a < .5) continue;
    mask |= 1 << i;
    if (texel.a < .5) {
      texel = found;
      at = own;
    }
  }
  if (mask == 0) discard;
  gl_SampleMask[0] = mask;
  color = lit(texel.rgb, frame.low.w > 1. ? caveLight(shade, vNear) : shade, ivec3(floor(at)).xz, vRay);
}
