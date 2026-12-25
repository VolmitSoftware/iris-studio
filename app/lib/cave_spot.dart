import 'dart:math' as math;
import 'dart:typed_data';

import 'atlas.dart' show Json;
import 'caves.dart';
import 'iris_noise.dart';
import 'pack.dart' show WorldHeight;
import 'pixels.dart';

/// The blocks that are looked at around a place, which a look from above shows.
const int _wide = 2 * CaveVolume.n;

/// How much of a picture is open where a cave shows well.
const double _least = .1, _most = .75;

/// Parts of the heights of a cave, and places in the world, in the order they are looked at.
const List<double> _heights = <double>[1 / 2, 1 / 4, 3 / 4, 1 / 8, 3 / 8, 5 / 8, 7 / 8];
const List<(int, int)> _places = <(int, int)>[(0, 0), (256, 0), (0, 256), (-256, 0), (0, -256)];

/// Where a [CaveVolume] can stand in the blocks around a place, the middle first.
const List<(int, int)> _volumes = <(int, int)>[
  (0, 0), (-32, 0), (32, 0), (0, -32), (0, 32), (-32, -32), (32, -32), (-32, 32), (32, 32), //
];

bool _isOpen(int cell) => cell & 15 != CaveCell.rock.index && cell & 15 != CaveCell.pillar.index;

/// The first picture that shows a cave well, else the one that comes closest. The middle of its heights at the origin
/// comes first. [look] tells how much of its pictures of a place is open, or nothing to stop.
Future<T?> _firstGood<T extends Object>(
    Json design, WorldHeight world, Future<Iterable<(double, T)>?> Function(int x, int y, int z) look) async {
  final (double low, double high) = caveSpan(design, world);
  final Set<int> heights = <int>{for (final double part in _heights) (low + (high - low) * part).round()};
  T? best;
  double least = double.infinity;
  for (final (int x, int z) in _places) {
    for (final int y in heights) {
      final Iterable<(double, T)>? pictures = await look(x, y, z);
      if (pictures == null) return null;
      for (final (double open, T picture) in pictures) {
        final double miss = open == 0 ? 1 : math.max(0, math.max(_least - open, open - _most));
        if (miss < least) {
          best = picture;
          least = miss;
        }
        if (miss == 0) return best;
      }
    }
  }
  return best;
}

/// The middle of a [CaveVolume] that shows [cave] well, or null once [active] is false.
Future<CavePosition?> caveSpot(IrisCarving cave, Json design, WorldHeight world, bool Function() active) =>
    _firstGood(design, world, (int x, int y, int z) async {
      const int step = 4, columns = _wide ~/ step;
      final BlockBox box = BlockBox(x - _wide ~/ 2, CaveVolume.lowest(y, world), z - _wide ~/ 2,
          width: columns, height: CaveVolume.n, depth: columns, step: step);
      final Uint8List? cells = (await cave.blocks(box, active))?.cells;
      return cells == null ? null : _volumes.map(((int, int) at) =>
          (_openAround(cells, at.$1 ~/ step, at.$2 ~/ step, columns), CavePosition(null, x: x + at.$1, y: y, z: z + at.$2)));
    });

/// How much is open in the middle of [cells], moved by [east] and [south]. They are [columns] wide and deep.
double _openAround(Uint8List cells, int east, int south, int columns) {
  final int side = columns ~/ 2, west = side ~/ 2 + east, north = side ~/ 2 + south;
  int open = 0;
  for (int layer = 0; layer < cells.length; layer += columns * columns) {
    for (int v = north; v < north + side; v++) {
      for (int u = west; u < west + side; u++) {
        if (_isOpen(cells[layer + v * columns + u])) open++;
      }
    }
  }
  return open / (CaveVolume.n * side * side);
}

/// The blocks of a layer that shows [cave] well from above, or null once [active] is false.
Future<Uint8List?> caveLayer(IrisCarving cave, Json design, WorldHeight world, bool Function() active) =>
    _firstGood(design, world, (int x, int y, int z) async {
      final BlockBox box = BlockBox(x - _wide ~/ 2, y, z - _wide ~/ 2, width: _wide, depth: _wide);
      final Uint8List? cells = (await cave.blocks(box, active))?.cells;
      return cells == null ? null : <(double, Uint8List)>[(cells.where(_isOpen).length / cells.length, cells)];
    });

/// The [cells] of a [caveLayer] from above, or null where nothing is open.
Pixels? caveFromAbove(Uint8List cells, {required int size}) {
  if (!cells.any(_isOpen)) return null;
  final Pixels picture = Pixels(size, size);
  int edge(int pixel) => pixel * _wide ~/ size;
  for (int v = 0, at = 0; v < size; v++) {
    for (int u = 0; u < size; u++, at++) {
      int red = 0, green = 0, blue = 0, blocks = 0;
      for (int z = edge(v); z < edge(v + 1); z++) {
        for (int x = edge(u); x < edge(u + 1); x++, blocks++) {
          final CaveCell cell = CaveCell.values[cells[z * _wide + x] & 15];
          final int rgb = (cell == CaveCell.rejected ? CaveCell.open : cell).rgb;
          red += rgb >> 16;
          green += rgb >> 8 & 255;
          blue += rgb & 255;
        }
      }
      picture.rgba[at] = Pixels.channels(red ~/ blocks, green ~/ blocks, blue ~/ blocks);
    }
  }
  return picture;
}
