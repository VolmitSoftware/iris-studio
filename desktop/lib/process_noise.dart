import 'dart:collection';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/iris_noise.dart';

/// Hands Iris the request of a pack and waits for the answer: a line that starts with [ProcessNoise.reply], nothing
/// when the process that knew the pack is gone, else the reason why there is none.
typedef AskIris = Uint8List Function(int pack, Uint8List line);

/// The noise code of Iris in its Studio process. The requests are those of StudioMaps in Iris.
class ProcessNoise implements IrisNoise {
  static final Uint8List command = ascii.encode('maps ');
  static const String reply = 'STUDIO_MAPS ';
  final AskIris _ask;
  int _pack;

  /// The packs count from [first], so that no other isolate uses their numbers.
  ProcessNoise(this._ask, int first) : _pack = first;

  /// The pack that a [line] of Iris answers.
  static int packOf(String line) =>
      ByteData.sublistView(base64.decode(line.substring(reply.length, reply.length + 8))).getInt32(0, Endian.little);

  /// The line with which Iris drops a pack.
  static Uint8List forget(int pack) => (_Request()
        ..int32(pack)
        ..byte(_Operation.forget.number))
      .line();

  @override
  int get rows => 32;
  @override
  IrisPack pack() => _ProcessPack(_ask, _pack++);
}

enum _Operation {
  files(2),
  open(3),
  fill(4),
  world(5),
  fillWorld(6),
  forget(9),
  read(10),
  chests(11),
  cave(12),
  fillCave(13),
  ground(14),
  solids(15),
  ores(16),
  readOres(17);

  /// Its number in Iris.
  final int number;
  const _Operation(this.number);
}

/// The process that knew a pack ended.
class _Gone implements Exception {
  const _Gone();
}

class _ProcessPack implements IrisPack {
  final AskIris _ask;
  final int _number;

  /// The files that Iris has, and what it still has to hear about them. Null removes a file.
  final Map<String, Uint8List> _files = <String, Uint8List>{};
  Map<String, Uint8List?> _changes = <String, Uint8List?>{};
  final Queue<int> _unused = Queue<int>();
  late final Finalizer<int> _dropped = Finalizer<int>(_unused.add);

  /// Counts the processes that had this pack.
  int _life = 0;
  int _handles = 0;
  _ProcessPack(this._ask, this._number);

  @override
  void put(String path, Uint8List text) => _changes[path] = text;
  @override
  void remove(String path) => _changes[path] = null;

  @override
  IrisField open(NoiseKind kind, Object source, int seed) {
    final Object document = kind == NoiseKind.style && source is String && !source.startsWith('snippet/')
        ? <String, dynamic>{'style': source}
        : source;
    final bool key = document is String && kind != NoiseKind.style;
    return _ProcessField(this, (_Request request) => request
      ..byte(kind.index)
      ..byte(key ? 0 : 1)
      ..string(utf8.encode(key ? document : jsonEncode(document)))
      ..int64(seed));
  }

  @override
  IrisWorld world(String dimension, int seed) => _ProcessWorld(this, (_Request request) => request
    ..string(utf8.encode(dimension))
    ..int64(seed));

  @override
  Int32List chests(String table, int from, int to, List<int> sizes) => _within(() {
    _give();
    return _integers(_send(_Operation.chests, (_Request request) => request
      ..string(utf8.encode(table))
      ..int32(from)
      ..int32(to)
      ..int32(sizes.length)
      ..bytes(Uint8List.sublistView(Int32List.fromList(sizes)))));
  });

  // The answer may not start at a multiple of four.
  static Int32List _integers(Uint8List numbers) => Uint8List.fromList(numbers).buffer.asInt32List();

  @override
  IrisOres ores(List<dynamic> ores, int seed) => _ProcessOres(this, (_Request request) => request
    ..string(utf8.encode(jsonEncode(ores)))
    ..int64(seed));

  @override
  IrisCarving cave(Json document, {required String key, required String dimension, required int seed, int offset = 0, required int ground}) =>
      _ProcessCave(this, (_Request request) => request
        ..string(utf8.encode(jsonEncode(document)))
        ..string(utf8.encode(key))
        ..string(utf8.encode(dimension))
        ..int64(seed)
        ..int64(offset)
        ..int32(ground));

  Uint8List _send(_Operation operation, void Function(_Request request) write) {
    final _Request request = _Request()
      ..int32(_number)
      ..byte(operation.number);
    write(request);
    final Uint8List answer = _ask(_number, request.line());
    if (answer.isEmpty) throw const _Gone();
    final String line = latin1.decode(answer);
    if (!line.startsWith(ProcessNoise.reply)) throw StateError(utf8.decode(answer));
    final Uint8List bytes = base64.decode(line.substring(ProcessNoise.reply.length));
    final Uint8List body = Uint8List.sublistView(bytes, 5);
    if (bytes[4] == 0) return body;
    final _Answer problem = _Answer(body);
    throw NoiseProblem(problem.string(), problem.string(), problem.string(), limit: problem.string() == 'limit');
  }

  void _give() {
    if (_changes.isEmpty) return;
    final Map<String, Uint8List?> changes = _changes;
    final List<String> gone = <String>[for (final String path in changes.keys) if (changes[path] == null) path];
    _send(_Operation.files, (_Request request) {
      request.int32(changes.length - gone.length);
      changes.forEach((String path, Uint8List? text) {
        if (text != null) request..string(utf8.encode(path))..string(text);
      });
      request.int32(gone.length);
      for (final String path in gone) {
        request.string(utf8.encode(path));
      }
    });
    changes.forEach((String path, Uint8List? text) => text == null ? _files.remove(path) : _files[path] = text);
    _changes = <String, Uint8List?>{};
  }

  /// Runs [work] again when the process ended, once the next one has the files.
  T _within<T>(T Function() work) {
    try {
      return work();
    } on _Gone {
      _life++;
      _changes = <String, Uint8List?>{..._files, ..._changes};
      try {
        return work();
      } on _Gone {
        throw StateError('Iris stopped.');
      }
    }
  }
}

/// Something that is open in the process under a number. The next process has to open it again.
abstract class _Opened {
  final _ProcessPack _pack;
  final int _handle;
  final void Function(_Request request) _source;
  int _life = -1;
  _Opened(this._pack, this._source)
      : _handle = _pack._unused.isEmpty ? _pack._handles++ : _pack._unused.removeFirst() {
    _pack._within(_open);
    _pack._dropped.attach(this, _handle);
  }

  _Operation get _operation;
  void _read(_Answer answer);

  void _open() {
    _pack._give();
    _read(_Answer(_pack._send(_operation, (_Request request) {
      request.int32(_handle);
      _source(request);
    })));
    _life = _pack._life;
  }

  Uint8List _fill(_Operation operation, void Function(_Request request) write) => _pack._within(() {
    if (_life != _pack._life) _open();
    return _pack._send(operation, (_Request request) {
      request.int32(_handle);
      write(request);
    });
  });
}

class _ProcessField extends _Opened implements IrisField {
  @override
  late bool volume;
  _ProcessField(super._pack, super._source);
  @override
  _Operation get _operation => _Operation.open;
  @override
  void _read(_Answer answer) => volume = answer.byte() != 0;

  @override
  void fill(Float32List target, NoiseArea area, int from, int to, [double? y]) {
    final Uint8List values = _fill(_Operation.fill, (_Request request) => request
      ..grid(area, from, to)
      ..byte(y == null ? 0 : 1)
      ..float64(y ?? 0));
    Uint8List.sublistView(target).setAll(0, values);
  }

  @override
  void read(Float32List target, Float64List places) {
    final Uint8List values = _fill(_Operation.read, (_Request request) => request
      ..int32(places.length ~/ 3)
      ..bytes(Uint8List.sublistView(places)));
    Uint8List.sublistView(target).setAll(0, values);
  }
}

class _ProcessOres extends _Opened implements IrisOres {
  _ProcessOres(super._pack, super._source);
  @override
  _Operation get _operation => _Operation.ores;
  @override
  void _read(_Answer answer) {}

  @override
  Int32List read(Int32List places) => _ProcessPack._integers(_fill(_Operation.readOres, (_Request request) => request
    ..int32(places.length ~/ 3)
    ..bytes(Uint8List.sublistView(places))));
}

class _ProcessWorld extends _Opened implements IrisWorld {
  // The next process counts its revisions from the start.
  static const int _lives = 1 << 32;
  @override
  late int revision, bottom, top, fluid, bendStep;
  @override
  late List<String> regions, biomes, colors, missing;
  _ProcessWorld(super._pack, super._source);
  @override
  _Operation get _operation => _Operation.world;
  @override
  void _read(_Answer answer) {
    revision = _pack._life * _lives + answer.int32();
    bottom = answer.int32();
    top = answer.int32();
    fluid = answer.int32();
    bendStep = answer.int32();
    regions = answer.strings();
    biomes = answer.strings();
    colors = answer.strings();
    missing = answer.strings();
  }

  @override
  List<String> ground(int x, int z) => _Answer(_fill(_Operation.ground, (_Request request) => request
    ..int32(x)
    ..int32(z))).strings();

  @override
  Int32List solids(int x, int z, int width, int depth) => _ProcessPack._integers(_fill(_Operation.solids, (_Request request) {
    <int>[x, z, width, depth].forEach(request.int32);
  }));

  @override
  void fill(Map<Ground, TypedData> targets, NoiseArea area, int from, int to) {
    final List<Ground> wanted = <Ground>[for (final Ground ground in Ground.values) if (targets.containsKey(ground)) ground];
    final Uint8List values = _fill(_Operation.fillWorld, (_Request request) => request
      ..int32(wanted.fold(0, (int bits, Ground ground) => bits | 1 << ground.index))
      ..grid(area, from, to));
    final int cells = (to - from) * area.width;
    int at = 0;
    for (final Ground ground in wanted) {
      final TypedData target = targets[ground]!;
      final int size = cells * target.elementSizeInBytes;
      Uint8List.sublistView(target).setRange(0, size, values, at);
      at += size;
    }
  }
}

class _ProcessCave extends _Opened implements IrisCarving {
  @override
  late String seed;
  @override
  late bool dense;
  @override
  late List<String> biomes;
  _ProcessCave(super._pack, super._source);
  @override
  _Operation get _operation => _Operation.cave;
  @override
  void _read(_Answer answer) {
    seed = '${answer.int64()}';
    dense = answer.byte() != 0;
    biomes = answer.strings();
  }

  @override
  Future<CaveBlocks?> blocks(BlockBox box, bool Function() active, {bool density = false}) async {
    if (!active()) return null;
    final Uint8List values = _fill(_Operation.fillCave, (_Request request) {
      <int>[box.x, box.y, box.z, box.width, box.height, box.depth, box.step].forEach(request.int32);
      request.byte(density ? 1 : 0);
    });
    final Float32List? dense = density ? Float32List(box.blocks) : null;
    if (dense != null) Uint8List.sublistView(dense).setRange(0, dense.lengthInBytes, values, box.blocks);
    return (cells: Uint8List.fromList(Uint8List.sublistView(values, 0, box.blocks)), density: dense);
  }
}

/// The bytes of a request, little endian.
class _Request {
  Uint8List _bytes = Uint8List(256);
  late ByteData _data = ByteData.sublistView(_bytes);
  int _size = 0;

  int _room(int count) {
    final int at = _size;
    _size += count;
    if (_size > _bytes.length) {
      final Uint8List more = Uint8List(math.max(_size, _bytes.length * 2))..setRange(0, at, _bytes);
      _bytes = more;
      _data = ByteData.sublistView(more);
    }
    return at;
  }

  // Making room can replace the bytes, so it comes first.
  void byte(int value) {
    final int at = _room(1);
    _bytes[at] = value;
  }

  void int32(int value) {
    final int at = _room(4);
    _data.setInt32(at, value, Endian.little);
  }

  void int64(int value) {
    final int at = _room(8);
    _data.setInt64(at, value, Endian.little);
  }

  void float64(double value) {
    final int at = _room(8);
    _data.setFloat64(at, value, Endian.little);
  }

  void bytes(Uint8List bytes) {
    final int at = _room(bytes.length);
    _bytes.setRange(at, at + bytes.length, bytes);
  }

  void string(Uint8List text) {
    int32(text.length);
    bytes(text);
  }

  void grid(NoiseArea area, int from, int to) {
    float64(area.x);
    float64(area.z);
    float64(area.step);
    for (final int value in <int>[area.column, area.row, area.width, from, to]) {
      int32(value);
    }
  }

  Uint8List line() => (BytesBuilder(copy: false)
        ..add(ProcessNoise.command)
        ..add(ascii.encode(base64.encode(Uint8List.sublistView(_bytes, 0, _size))))
        ..addByte(10))
      .takeBytes();
}

class _Answer {
  final Uint8List _bytes;
  late final ByteData _data = ByteData.sublistView(_bytes);
  int _at = 0;
  _Answer(this._bytes);

  int byte() => _bytes[_at++];
  int int32() {
    _at += 4;
    return _data.getInt32(_at - 4, Endian.little);
  }

  int int64() {
    _at += 8;
    return _data.getInt64(_at - 8, Endian.little);
  }

  String string() {
    final int size = int32();
    _at += size;
    return utf8.decode(Uint8List.sublistView(_bytes, _at - size, _at));
  }

  List<String> strings() => <String>[for (int left = int32(); left > 0; left--) string()];
}
