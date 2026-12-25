#include "frame.glsl"
#include "shade.glsl"

in vec2 vAt;

out vec4 color;

void main() { color = vec4(skyAt(frame.sky.x + vAt.y * frame.sky.z * frame.sky.y) / 255., 1.); }
