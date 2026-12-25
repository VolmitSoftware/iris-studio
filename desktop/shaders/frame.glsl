/// What all region shaders know. The picture of the software camera is the model
/// for light and texture, down to its 8 bit steps.
uniform Frame {
  /// Local blocks to clip space with a depth of 0 to 1.
  mat4 clip;

  /// The eye, or with w = 0 the direction towards a camera without perspective.
  vec4 eye;

  /// The cut box in whole blocks. The w of low is the texture mode, of high the opacity.
  vec4 low, high;

  /// 1 on every side that a cut moved inwards.
  vec4 lowCut, highCut;

  /// The light of sides 0 to 3, then 4 and 5, jitter mask and layer of still water.
  vec4 lights, more;

  /// Darkens color-coded caves with the distance.
  vec4 near;

  /// Where the camera looks, and the block distance the fog ends at, or 0.
  vec4 forward;

  /// Sine and cosine of the pitch and half the height of the view, for the sky.
  vec4 sky;

  /// Side of the cut image, 1 for buried shapes, overlap of faces in blocks, samples of a pixel.
  vec4 part;
}
frame;

float light(int side) { return side < 4 ? frame.lights[side] : frame.more[side - 4]; }
