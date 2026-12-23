import 'dart:math';
import 'dart:typed_data';

import 'package:iris_studio/iob.dart';
import 'package:iris_studio/preview.dart';
import 'package:test/test.dart';

void main() {
  test('items are ordered by rank and equal ones keep their order', () {
    final Random random = Random(3);
    for (final int count in <int>[0, 1, 2, 40, 900]) {
      final List<(int, int)> items = <(int, int)>[
        for (int i = 0; i < count; i++) (random.nextInt(60) - 30, i),
      ];
      final List<(int, int)> expected = <(int, int)>[...items]
        ..sort(((int, int) a, (int, int) b) => a.$1 == b.$1 ? a.$2 - b.$2 : a.$1 - b.$1);
      expect(ranked(items, ((int, int) item) => item.$1), expected, reason: '$count items');
    }
  });

  test('the later of two blocks in one place stays the later one', () {
    final Uint8List file = encodeFixedObject(12, 1, 12, <Voxel>[
      for (int i = 0; i < 144; i++) (x: i % 12 - 6, y: 0, z: i ~/ 12 - 6, block: i < 72 ? 'wood' : 'leaves'),
    ]);
    // The cells of eight bytes stand before the last four. The second half
    // moves to the places of the first.
    final int cells = file.length - 4 - 144 * 8;
    for (int i = 0; i < 72; i++) {
      file.setRange(cells + (72 + i) * 8, cells + (72 + i) * 8 + 6, file, cells + i * 8);
    }
    final Map<(int, int), String> last = <(int, int), String>{
      for (final Voxel v in FixedObject.read(file).model.voxels) (v.x, v.z): v.block,
    };
    expect(last.length, 72);
    expect(last.values.toSet(), <String>{'leaves'});
  });
}
