import 'package:image/image.dart' as im;
import 'package:iris_studio/pixels.dart';
import 'package:iris_studio/structure_replay.dart';
import 'package:test/test.dart';

im.Image _grid(StructureProjection map) {
  const int side = StructureProjection.side;
  final im.Image canvas = im.Image(width: side, height: side, numChannels: 4);
  final int step = map.scale < 3 ? 16 : map.scale < 10 ? 4 : 1;
  final double stride = map.scale * step < 8 ? 8 : map.scale * step;
  final im.ColorRgba8 line = im.ColorRgba8(129, 143, 165, 33);
  for (double x = map.left % stride; x < side; x += stride) {
    im.drawLine(canvas, x1: x.round(), x2: x.round(), y1: 0, y2: side - 1, color: line);
  }
  for (double z = map.top % stride; z < side; z += stride) {
    im.drawLine(canvas, y1: z.round(), y2: z.round(), x1: 0, x2: side - 1, color: line);
  }
  return canvas;
}

void main() {
  test('plans keep the pixels of the image package', () {
    for (final (int size, List<StructureBox> boxes) in <(int, List<StructureBox>)>[
      (200, <StructureBox>[
        const StructureBox((x: 0, y: 0, z: 0), (x: 90, y: 4, z: 60)),
        const StructureBox((x: 40, y: 0, z: 30), (x: 199, y: 4, z: 199)),
        const StructureBox((x: 80, y: 0, z: 50), (x: 81, y: 4, z: 50)),
      ]),
      (12, <StructureBox>[const StructureBox((x: 1, y: 0, z: 1), (x: 11, y: 4, z: 7))]),
    ]) {
      final StructureProjection map = StructureProjection(StructureBox((x: 0, y: 0, z: 0), (x: size - 1, y: 4, z: size - 1)));
      final im.Image expected = _grid(map), actual = map.grid();
      expect(Pixels.of(actual).rgba, Pixels.of(expected).rgba);
      for (final (int n, StructureBox b) in boxes.indexed) {
        final int rgb = const <int>[0x28877e, 0x3574f0, 0xd44252][n];
        final int x = (map.left + b.min.x * map.scale).round(), z = (map.top + b.min.z * map.scale).round();
        final int x2 = (map.left + (b.max.x + 1) * map.scale).round() - 1;
        final int z2 = (map.top + (b.max.z + 1) * map.scale).round() - 1;
        im.fillRect(expected, x1: x, y1: z, x2: x2, y2: z2, color: im.ColorRgba8(rgb >> 16, rgb >> 8 & 255, rgb & 255, 150));
        im.drawRect(expected, x1: x, y1: z, x2: x2, y2: z2, color: im.ColorRgb8(rgb >> 16, rgb >> 8 & 255, rgb & 255), thickness: 2);
        map.rectangle(actual, b, rgb);
        expect(Pixels.of(actual).rgba, Pixels.of(expected).rgba, reason: '$size, box $n');
      }
      expect(Pixels.of(map.grid()).rgba, Pixels.of(_grid(map)).rgba, reason: 'the next plan starts clean');
    }
  });
}
