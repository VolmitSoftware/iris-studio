/// Two texels per look: the layers of its six faces, then the average color.
uniform sampler2D looks;

vec4 lookAt(int look, int part) { return texelFetch(looks, ivec2((look & 511) * 2 + part, look >> 9), 0); }

int layerOf(int look, int side) { return int(lookAt(look, side >> 2)[side & 3]); }

vec3 averageOf(int look) {
  int color = int(lookAt(look, 1).z);
  return vec3(float(color & 255), float((color >> 8) & 255), float((color >> 16) & 255)) / 255.;
}
