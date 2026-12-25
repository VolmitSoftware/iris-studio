in vec2 corner;

out vec2 vAt;

void main() {
  vAt = corner * 2. - 1.;
  gl_Position = vec4(vAt, 1., 1.);
}
