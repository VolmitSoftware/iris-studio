import 'dart:math' as math;
import 'dart:typed_data';

import 'package:iris_studio/region_mesh.dart';
import 'package:test/test.dart';

const int _n = 32, _height = 24;

final MeshTables _tables = MeshTables(Uint8List.fromList(<int>[0, 1, 1, 2, 3, 0]), Uint16List.fromList(<int>[0, 1, 2, 3, 4, 0]),
    Uint8List(6), Int32List(7), Uint8List(0), 6, false);

/// An object of any [width], which lists its occupied columns only.
(MeshColumns, List<int>) _object(int seed, int width) {
  final math.Random random = math.Random(seed);
  final List<int> cells = List<int>.filled(width * width * _height, 0), runs = <int>[0], offsets = <int>[0];
  final Map<int, int> columns = <int, int>{};
  for (int i = 0; i < width * width; i++) {
    if (random.nextInt(4) == 0) continue;
    columns[i] = offsets.length;
    offsets.add(runs.length);
    int last = -1;
    for (int y = 0; y < _height; y++) {
      final int id = last >= 0 && random.nextInt(3) > 0 ? last : random.nextInt(5);
      if (id != last) runs.add(id << 16 | y);
      last = cells[i * _height + y] = id;
    }
  }
  offsets.add(runs.length);
  return (
    MeshColumns(width, _height, (width + 15) ~/ 16, Uint32List.fromList(runs), Uint32List.fromList(offsets), sparse: columns),
    cells,
  );
}

/// Random runs of air, two solids, a cutout and a plant.
(MeshColumns, MeshTables, List<int>) _volume(int seed) {
  final math.Random random = math.Random(seed);
  final List<int> cells = List<int>.filled(_n * _n * _height, 0), runs = <int>[], offsets = <int>[0];
  for (int cx = 0; cx < 2; cx++) {
    for (int cz = 0; cz < 2; cz++) {
      for (int i = 0; i < 256; i++) {
        final int x = cx * 16 + (i >> 4), z = cz * 16 + (i & 15);
        int last = -1;
        for (int y = 0; y < _height; y++) {
          final int id = last >= 0 && random.nextInt(4) > 0 ? last : random.nextInt(8).clamp(0, 5) % 5;
          if (id != last) runs.add(id << 16 | y);
          last = cells[(x * _n + z) * _height + y] = id;
        }
        offsets.add(runs.length);
      }
    }
  }
  return (
    MeshColumns(_n, _height, 2, Uint32List.fromList(runs), Uint32List.fromList(offsets)),
    _tables,
    cells,
  );
}

/// Every unit face of the quads as cell, side and look. Fails on overlap.
Set<(int, int, int, int, int)> _faces(SectionMesh mesh, {Set<(int, int, int, int, int)>? into}) {
  final Set<(int, int, int, int, int)> out = into ?? <(int, int, int, int, int)>{};
  for (int range = 0; range < SectionMesh.shapes; range++) {
    for (int i = mesh.ranges[range]; i < mesh.ranges[range + 1]; i++) {
      final int a = mesh.quads[i * 2], b = mesh.quads[i * 2 + 1], side = b >>> 27;
      expect(side, range ~/ FaceBucket.count);
      for (int across = 0; across <= (b >>> 16) & 31; across++) {
        for (int down = 0; down <= (b >>> 21) & 63; down++) {
          final int x = (a & 63) + (side < 2 ? down : side < 4 ? 0 : across);
          final int z = ((a >>> 6) & 63) + (side < 4 ? across : 0);
          final int y = (a >>> 12) + (side < 2 ? 0 : down);
          expect(out.add((x, y, z, side, b & 0xffff)), isTrue, reason: 'faces overlap at $x $y $z side $side');
        }
      }
    }
  }
  return out;
}

const List<(int, int, int)> _out = <(int, int, int)>[(0, 1, 0), (0, -1, 0), (1, 0, 0), (-1, 0, 0), (0, 0, 1), (0, 0, -1)];

void main() {
  test('lit and dark quads cover each exposed face once', () {
    for (int seed = 0; seed < 12; seed++) {
      final (MeshColumns area, MeshTables tables, List<int> cells) = _volume(seed);
      final RegionMesher mesher = RegionMesher(area, tables, CoverBlends(tables.count, BlendLane.whole));
      final Set<(int, int, int, int, int)> found = _faces(mesher.build(0, 0, MeshPart.lit));
      _faces(mesher.build(0, 0, MeshPart.dark), into: found);
      final Set<(int, int, int, int, int)> wanted = <(int, int, int, int, int)>{};
      for (int x = 0; x < _n; x++) {
        for (int z = 0; z < _n; z++) {
          for (int y = 0; y < _height; y++) {
            final int id = cells[(x * _n + z) * _height + y], kind = tables.kinds[id];
            for (final (int side, (int dx, int dy, int dz)) in _out.indexed) {
              final int u = x + dx, v = y + dy, w = z + dz;
              // The outside faces of a volume come from cut images.
              if (u < 0 || v < 0 || w < 0 || u >= _n || v >= _height || w >= _n) continue;
              final int next = tables.kinds[cells[(u * _n + w) * _height + v]];
              final bool open = kind == CellKind.plant ? next == CellKind.air : kind != CellKind.air && next != CellKind.solid;
              if (open) wanted.add((x, y, z, side, id));
            }
          }
        }
      }
      expect(found.difference(wanted).take(8), isEmpty, reason: 'not exposed');
      expect(wanted.difference(found).take(8), isEmpty, reason: 'missing');
    }
  });

  test('the lit part holds every face a ray from above can reach', () {
    final math.Random random = math.Random(7);
    int hits = 0;
    for (int seed = 0; seed < 6; seed++) {
      final (MeshColumns area, MeshTables tables, List<int> cells) = _volume(seed);
      final Set<(int, int, int, int, int)> lit = _faces(
          RegionMesher(area, tables, CoverBlends(tables.count, BlendLane.whole)).build(0, 0, MeshPart.lit));
      for (int shot = 0; shot < 4000; shot++) {
        final double yaw = random.nextDouble() * math.pi * 2, pitch = .05 + random.nextDouble() * 1.4;
        final double dx = math.cos(yaw) * math.cos(pitch), dy = -math.sin(pitch), dz = math.sin(yaw) * math.cos(pitch);
        // Exact cell walk, since fixed steps can jump a solid corner.
        final List<double> d = <double>[dx, dy, dz], size = <double>[_n + 0.0, _height + 0.0, _n + 0.0];
        final List<double> p = <double>[random.nextDouble() * _n, random.nextDouble() * _height, random.nextDouble() * _n];
        double enter = double.negativeInfinity;
        int axis = 0;
        for (int i = 0; i < 3; i++) {
          final double t = ((d[i] > 0 ? 0 : size[i]) - p[i]) / d[i];
          if (t > enter) {
            enter = t;
            axis = i;
          }
        }
        final List<int> cell = <int>[for (int i = 0; i < 3; i++)
          i == axis ? (d[i] > 0 ? 0 : size[i].toInt() - 1) : (p[i] + d[i] * enter).floor()];
        bool inside() => <int>[0, 1, 2].every((int i) => cell[i] >= 0 && cell[i] < size[i]);
        bool first = true;
        while (inside()) {
          final int id = cells[(cell[0] * _n + cell[2]) * _height + cell[1]];
          if (tables.kinds[id] == CellKind.solid) {
            // Cut images draw the outside faces.
            if (!first) {
              final int side = switch (axis) { 1 => 0, 0 => d[0] > 0 ? 3 : 2, _ => d[2] > 0 ? 5 : 4 };
              expect(lit, contains((cell[0], cell[1], cell[2], side, id)));
              hits++;
            }
            break;
          }
          first = false;
          double next = double.infinity;
          for (int i = 0; i < 3; i++) {
            final double t = ((d[i] > 0 ? cell[i] + 1 : cell[i]) - p[i]) / d[i];
            if (t < next) {
              next = t;
              axis = i;
            }
          }
          cell[axis] += d[axis] > 0 ? 1 : -1;
        }
      }
    }
    expect(hits, greaterThan(5000));
  });

  test('a dragged horizontal cut matches a fresh one', () {
    final (MeshColumns area, MeshTables tables, List<int> cells) = _volume(3);
    final RegionMesher moved = RegionMesher(area, tables, CoverBlends(tables.count, BlendLane.whole));
    final math.Random random = math.Random(1);
    int at = 10;
    for (int i = 0; i < 200; i++) {
      at = (at + random.nextInt(7) - 3).clamp(0, _height - 1);
      final Uint16List image = moved.cut(0, at)?.looks ?? Uint16List(_n * _n);
      for (int x = 0; x < _n; x++) {
        for (int z = 0; z < _n; z++) {
          expect(image[z * _n + x], tables.looks[cells[(x * _n + z) * _height + at]]);
        }
      }
    }
  });

  test('a cut in the sky needs no image', () {
    final MeshColumns area = MeshColumns(16, 20, 1,
        Uint32List.fromList(<int>[for (int i = 0; i < 256; i++) ...<int>[1 << 16, 7]]),
        Uint32List.fromList(<int>[for (int i = 0; i <= 256; i++) i * 2]));
    final RegionMesher mesher = RegionMesher(
        area,
        MeshTables(Uint8List.fromList(<int>[0, 1, 0]), Uint16List.fromList(<int>[0, 1, 0]), Uint8List(3), Int32List(4), Uint8List(0), 2, false),
        CoverBlends(2, BlendLane.page));
    expect(mesher.cut(0, 7), isNull);
    expect(mesher.cut(0, 19), isNull);
    expect(mesher.cut(0, 6)!.looks, everyElement(1));
  });

  test('looks added by the page and both meshes never share a number', () {
    final Set<int> numbers = <int>{};
    for (final BlendLane lane in BlendLane.values) {
      final CoverBlends blends = CoverBlends(40, lane);
      for (int i = 0; i < 50; i++) {
        expect(numbers.add(blends.of(i, 7)), isTrue);
      }
    }
    expect(numbers.every((int n) => n >= 40), isTrue);
  });

  test('half resolution cells follow the majority of their blocks', () {
    void check(MeshColumns area, List<int> cells) {
      final int n = area.width;
      final RegionMesher mesher = RegionMesher(area, _tables, CoverBlends(_tables.count, BlendLane.half)).halved();
      final MeshColumns half = mesher.area;
      expect(half.width * 2, greaterThanOrEqualTo(n));
      for (int x = 0; x < half.width; x++) {
        for (int z = 0; z < half.width; z++) {
          final int column = half.column(x, z);
          int run = half.offsets[column];
          for (int y = 0; y < _height ~/ 2; y++) {
            while (run + 1 < half.offsets[column + 1] && (half.runs[run + 1] & 65535) <= y) {
              run++;
            }
            int filled = 0;
            for (int i = 0; i < 8; i++) {
              final int u = x * 2 + (i & 1), v = z * 2 + ((i >> 1) & 1);
              if (u < n && v < n && _tables.kinds[cells[(u * n + v) * _height + y * 2 + (i >> 2)]] != 0) filled++;
            }
            expect(_tables.kinds[half.runs[run] >>> 16] != 0, filled >= 4, reason: '$n wide at $x $y $z');
          }
        }
      }
      for (final MeshPart part in MeshPart.values) {
        mesher.build(0, 0, part);
      }
    }

    final (MeshColumns region, _, List<int> blocks) = _volume(5);
    check(region, blocks);
    for (final int width in <int>[1, 7, 16, 21, 48, 70]) {
      final (MeshColumns object, List<int> cells) = _object(width, width);
      check(object, cells);
    }
  });
}
