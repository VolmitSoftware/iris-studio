import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/iris_noise.dart';
import 'package:iris_studio_desktop/iris_worlds.dart';
import 'package:iris_studio_desktop/process_noise.dart';

import '../../app/test/smooth_iris.dart';

/// Answers the maps requests of Studio like its Iris process, with the noise of [SmoothIris].
class SmoothMaps {
  final SmoothIris iris = SmoothIris();
  final Map<int, _Kept> _packs = <int, _Kept>{};

  /// The operations that were asked for.
  final List<int> asked = <int>[];
  int get packs => _packs.length;

  /// The process ends. The next request of each pack gets no answer.
  void end() {
    _lost.addAll(_packs.keys);
    _packs.clear();
  }

  final Set<int> _lost = <int>{};

  /// Null when the process that knew the pack is gone.
  String? answer(Uint8List line) {
    final String text = ascii.decode(line);
    if (!text.startsWith('maps ') || !text.endsWith('\n')) throw StateError('Not a request: $text');
    final _Reader request = _Reader(base64.decode(text.substring(5, text.length - 1)));
    final int number = request.int32(), operation = request.byte();
    if (_lost.remove(number)) return null;
    asked.add(operation);
    final BytesBuilder out = BytesBuilder();
    void int32(int value) => out.add((ByteData(4)..setInt32(0, value, Endian.little)).buffer.asUint8List());
    void string(String value) {
      final Uint8List bytes = utf8.encode(value);
      int32(bytes.length);
      out.add(bytes);
    }

    int32(number);
    try {
      final Uint8List body = _run(_packs[number] ??= _Kept(iris.pack()), number, operation, request);
      out
        ..addByte(0)
        ..add(body);
    } on NoiseProblem catch (problem) {
      out.addByte(1);
      <String>[problem.file, problem.at, problem.message, problem.limit ? 'limit' : ''].forEach(string);
    }
    return 'STUDIO_MAPS ${base64.encode(out.takeBytes())}';
  }

  Uint8List _run(_Kept kept, int number, int operation, _Reader request) {
    final BytesBuilder out = BytesBuilder();
    void int32(int value) => out.add((ByteData(4)..setInt32(0, value, Endian.little)).buffer.asUint8List());
    void values(TypedData data) => out.add(Uint8List.sublistView(data));
    void strings(List<String> names) {
      int32(names.length);
      for (final String name in names) {
        final Uint8List bytes = utf8.encode(name);
        int32(bytes.length);
        out.add(bytes);
      }
    }

    switch (operation) {
      case 2:
        for (int left = request.int32(); left > 0; left--) {
          kept.pack.put(request.string(), request.bytes(request.int32()));
        }
        for (int left = request.int32(); left > 0; left--) {
          kept.pack.remove(request.string());
        }
      case 3:
        final int handle = request.int32();
        final NoiseKind kind = NoiseKind.values[request.byte()];
        final bool inline = request.byte() == 1;
        final String source = request.string();
        final IrisField field =
            kept.fields[handle] = kept.pack.open(kind, inline ? jsonDecode(source) as Json : source, request.int64());
        out.addByte(field.volume ? 1 : 0);
      case 4:
        final IrisField field = kept.fields[request.int32()]!;
        final (NoiseArea area, int from, int to) = request.grid();
        final bool level = request.byte() == 1;
        final double y = request.float64();
        final Float32List rows = Float32List((to - from) * area.width);
        field.fill(rows, area, from, to, level ? y : null);
        values(rows);
      case 5:
        final int handle = request.int32();
        final IrisWorld world = kept.worlds[handle] = kept.pack.world(request.string(), request.int64());
        <int>[world.revision, world.bottom, world.top, world.fluid, world.bendStep].forEach(int32);
        <List<String>>[world.regions, world.biomes, world.colors, world.missing].forEach(strings);
      case 6:
        final IrisWorld world = kept.worlds[request.int32()]!;
        final int bits = request.int32();
        final (NoiseArea area, int from, int to) = request.grid();
        final Map<Ground, TypedData> rows = <Ground, TypedData>{
          for (final Ground ground in Ground.values)
            if (bits & 1 << ground.index != 0) ground: ground.rows((to - from) * area.width),
        };
        world.fill(rows, area, from, to);
        rows.values.forEach(values);
      case 9:
        _packs.remove(number);
      case 10:
        final IrisField field = kept.fields[request.int32()]!;
        final Float64List places = Float64List(request.int32() * 3);
        for (int i = 0; i < places.length; i++) {
          places[i] = request.float64();
        }
        final Float32List found = Float32List(places.length ~/ 3);
        field.read(found, places);
        values(found);
      case 11:
        final String table = request.string();
        final int from = request.int32(), to = request.int32();
        values(kept.pack.chests(table, from, to, <int>[for (int left = request.int32(); left > 0; left--) request.int32()]));
      case 12:
        final int handle = request.int32();
        final IrisCarving cave = kept.caves[handle] = kept.pack.cave(jsonDecode(request.string()) as Json,
            key: request.string(), dimension: request.string(), seed: request.int64(), offset: request.int64(), ground: request.int32());
        out
          ..add((ByteData(8)..setInt64(0, int.parse(cave.seed), Endian.little)).buffer.asUint8List())
          ..addByte(cave.dense ? 1 : 0);
        int32(cave.biomes.length);
        for (final String biome in cave.biomes) {
          final Uint8List bytes = utf8.encode(biome);
          int32(bytes.length);
          out.add(bytes);
        }
      case 13:
        final CutCave cave = kept.caves[request.int32()]! as CutCave;
        final BlockBox box = BlockBox(request.int32(), request.int32(), request.int32(),
            width: request.int32(), height: request.int32(), depth: request.int32(), step: request.int32());
        final CaveBlocks blocks = cave.cut(box, density: request.byte() == 1);
        values(blocks.cells);
        if (blocks.density case final Float32List density?) values(density);
      case 14:
        strings(kept.worlds[request.int32()]!.ground(request.int32(), request.int32()));
      case 15:
        values(kept.worlds[request.int32()]!.solids(request.int32(), request.int32(), request.int32(), request.int32()));
      case 16:
        kept.ores[request.int32()] = kept.pack.ores(jsonDecode(request.string()) as List<dynamic>, request.int64());
      case 17:
        final IrisOres ores = kept.ores[request.int32()]!;
        values(ores.read(Int32List.fromList(<int>[for (int left = request.int32() * 3; left > 0; left--) request.int32()])));
      default:
        throw StateError('Unknown operation $operation');
    }
    return out.takeBytes();
  }
}

/// The process owner of a project, with [SmoothMaps] in place of the process.
class SmoothWorlds implements IrisWorlds {
  final SmoothMaps iris = SmoothMaps();

  @override
  Future<String?> maps(int pack, Uint8List request) async => iris.answer(request);
  @override
  void forget(Iterable<int> packs) => packs.map(ProcessNoise.forget).forEach(iris.answer);
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Kept {
  final IrisPack pack;
  final Map<int, IrisField> fields = <int, IrisField>{};
  final Map<int, IrisWorld> worlds = <int, IrisWorld>{};
  final Map<int, IrisCarving> caves = <int, IrisCarving>{};
  final Map<int, IrisOres> ores = <int, IrisOres>{};
  _Kept(this.pack);
}

class _Reader {
  final Uint8List _bytes;
  late final ByteData _data = ByteData.sublistView(_bytes);
  int _at = 0;
  _Reader(this._bytes);

  int _skip(int count) => (_at += count) - count;
  int byte() => _bytes[_skip(1)];
  int int32() => _data.getInt32(_skip(4), Endian.little);
  int int64() => _data.getInt64(_skip(8), Endian.little);
  double float64() => _data.getFloat64(_skip(8), Endian.little);
  Uint8List bytes(int count) {
    final int from = _skip(count);
    return Uint8List.fromList(Uint8List.sublistView(_bytes, from, from + count));
  }

  String string() => utf8.decode(bytes(int32()));

  (NoiseArea, int, int) grid() {
    final double x = float64(), z = float64(), step = float64();
    final int column = int32(), row = int32(), width = int32(), from = int32(), to = int32();
    return (NoiseArea(x: x, z: z, step: step, column: column, row: row, width: width, height: to), from, to);
  }
}
