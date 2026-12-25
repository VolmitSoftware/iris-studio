import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:iris_studio/host.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/resources.dart';

/// Hands Iris a request about a pack. Null once the process that knew the pack is gone.
typedef AskIris = Future<String?> Function(int pack, Uint8List line);

/// Samples generators and expressions in the Studio process of Iris, which needs no world for them. The requests are
/// those of StudioMaps in Iris.
class ProcessNoise {
  static const String reply = 'STUDIO_MAPS ';
  static const int _files = 2, _open = 3, _fill = 4, _forget = 9;

  // Between two parts a newer request can take over.
  static const int _rows = 32;

  final AskIris _ask;
  final int _pack;
  Map<String, Uint8List> _known = const <String, Uint8List>{};
  Future<void> _last = Future<void>.value();
  int _turn = 0;
  ProcessNoise(this._ask, this._pack);

  /// The pack that a [line] of Iris answers.
  static int packOf(String line) =>
      ByteData.sublistView(base64.decode(line.substring(reply.length, reply.length + 8))).getInt32(0, Endian.little);

  /// The line with which Iris drops a pack.
  static Uint8List forget(int pack) => (_Request(pack, _forget)).line();

  void cancel() => _turn++;

  /// Ends the request before it.
  Future<Float32List> sample(Pack pack, int seed, NoiseRequest grid) {
    final int turn = ++_turn;
    final Future<Float32List> result = _last.then((_) async {
      try {
        return await _sample(pack, seed, grid, turn);
      } on _Gone {
        // The next process has none of the files.
        _known = const <String, Uint8List>{};
        return _sample(pack, seed, grid, turn);
      }
    });
    _last = result.then((_) {}, onError: (_) {});
    return result;
  }

  Future<Float32List> _sample(Pack pack, int seed, NoiseRequest grid, int turn) async {
    final List<String> changed = <String>[
      for (final MapEntry<String, Uint8List> e in pack.files.entries) if (!identical(_known[e.key], e.value)) e.key,
    ];
    final List<String> removed = <String>[for (final String path in _known.keys) if (!pack.files.containsKey(path)) path];
    if (changed.isNotEmpty || removed.isNotEmpty) {
      final _Request files = _Request(_pack, _files)..int32(changed.length);
      for (final String path in changed) {
        files
          ..string(utf8.encode(path))
          ..string(pack.files[path]!);
      }
      files.int32(removed.length);
      for (final String path in removed) {
        files.string(utf8.encode(path));
      }
      await _send(files, turn);
      _known = Map<String, Uint8List>.of(pack.files);
    }
    await _send(
      _Request(_pack, _open)
        ..int32(0)
        ..byte(grid.path.startsWith('expressions/') ? 1 : 0)
        ..byte(0)
        ..string(utf8.encode(loadKey(grid.path)))
        ..int64(seed),
      turn,
    );
    final Float32List values = Float32List(grid.size * grid.size);
    for (int row = 0; row < grid.size; row += _rows) {
      final _Request part = _Request(_pack, _fill)
        ..int32(0)
        ..float64(grid.x.toDouble())
        ..float64(grid.z.toDouble())
        ..float64(grid.span / grid.size);
      for (final int value in <int>[grid.size ~/ 2, grid.size ~/ 2, grid.size, row, math.min(row + _rows, grid.size)]) {
        part.int32(value);
      }
      part
        ..byte(0)
        ..float64(0);
      Uint8List.sublistView(values, row * grid.size).setAll(0, await _send(part, turn));
    }
    return values;
  }

  Future<Uint8List> _send(_Request request, int turn) async {
    if (turn != _turn) throw const PreviewCancelled();
    final String? line = await _ask(_pack, request.line());
    if (turn != _turn) throw const PreviewCancelled();
    if (line == null) throw const _Gone();
    final Uint8List answer = base64.decode(line.substring(reply.length));
    final Uint8List body = Uint8List.sublistView(answer, 5);
    if (answer[4] == 0) return body;
    // The file, the place in it and what is wrong there.
    final List<String> problem = <String>[];
    final ByteData data = ByteData.sublistView(body);
    for (int at = 0; at < body.length;) {
      final int end = at + 4 + data.getInt32(at, Endian.little);
      problem.add(utf8.decode(Uint8List.sublistView(body, at + 4, end)));
      at = end;
    }
    throw FormatException(problem.where((String part) => part.isNotEmpty).join(' · '));
  }
}

class _Gone implements Exception {
  const _Gone();
  @override
  String toString() => 'Iris stopped.';
}

/// The bytes of a request, little endian.
class _Request {
  final BytesBuilder _bytes = BytesBuilder();
  _Request(int pack, int operation) {
    int32(pack);
    byte(operation);
  }

  void byte(int value) => _bytes.addByte(value);
  void int32(int value) => _bytes.add(Uint8List.sublistView(ByteData(4)..setInt32(0, value, Endian.little)));
  void int64(int value) => _bytes.add(Uint8List.sublistView(ByteData(8)..setInt64(0, value, Endian.little)));
  void float64(double value) => _bytes.add(Uint8List.sublistView(ByteData(8)..setFloat64(0, value, Endian.little)));
  void string(Uint8List text) {
    int32(text.length);
    _bytes.add(text);
  }

  Uint8List line() => ascii.encode('maps ${base64.encode(_bytes.toBytes())}\n');
}
