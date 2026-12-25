import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:iris_studio/host.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio_desktop/process_noise.dart';

const int _files = 2, _open = 3, _fill = 4;
const String _hills = 'generators/hills.json', _swell = 'expressions/swell.json';

/// Answers like StudioMaps: every cell gets the number of its row.
class _Iris {
  final List<int> operations = <int>[];
  final List<ByteData> requests = <ByteData>[];
  String? Function(int operation)? instead;

  Future<String?> ask(int pack, Uint8List line) async {
    final Uint8List bytes = base64.decode(ascii.decode(line).trim().substring('maps '.length));
    final ByteData data = ByteData.sublistView(bytes);
    expect(data.getInt32(0, Endian.little), pack);
    operations.add(bytes[4]);
    requests.add(ByteData.sublistView(bytes, 5));
    if (instead case final String? Function(int) other) {
      instead = null;
      return other(bytes[4]);
    }
    return answer(pack, switch (bytes[4]) {
      _open => <int>[0],
      _fill => _rows(ByteData.sublistView(bytes, 5)),
      _ => const <int>[],
    });
  }

  static String answer(int pack, List<int> body, {int status = 0}) =>
      '${ProcessNoise.reply}${base64.encode(<int>[pack, 0, 0, 0, status, ...body])}';

  static Uint8List _rows(ByteData fill) {
    final int width = fill.getInt32(36, Endian.little);
    final int from = fill.getInt32(40, Endian.little), to = fill.getInt32(44, Endian.little);
    return Uint8List.sublistView(Float32List.fromList(<double>[
      for (int row = from; row < to; row++) ...List<double>.filled(width, row.toDouble()),
    ]));
  }
}

void main() {
  late _Iris iris;
  late ProcessNoise noise;
  setUp(() => noise = ProcessNoise((iris = _Iris()).ask, 5));
  final Pack pack = Pack('p', const <String, Uint8List>{})
      .write(_hills, <String, dynamic>{'zoom': 2})
      .write(_swell, <String, dynamic>{'expression': 'x'});

  test('a field arrives whole, whatever parts Iris sends', () async {
    final Float32List values = await noise.sample(pack, 1337, const NoiseRequest(_hills, size: 70, span: 140, x: -12, z: 21));
    expect(iris.operations, <int>[_files, _open, _fill, _fill, _fill]);
    expect(<double>[for (int row = 0; row < 70; row++) values[row * 70 + 69]], <double>[for (int row = 0; row < 70; row++) row.toDouble()]);
    final ByteData fill = iris.requests.last;
    expect(
      <double>[for (final int at in <int>[4, 12, 20]) fill.getFloat64(at, Endian.little)],
      <double>[-12, 21, 2],
      reason: 'the centre and the step',
    );
    expect(<int>[for (final int at in <int>[28, 32]) fill.getInt32(at, Endian.little)], <int>[35, 35]);
  });

  test('Iris gets only the files that changed', () async {
    const NoiseRequest swell = NoiseRequest(_swell, size: 2);
    await noise.sample(pack, 1, swell);
    iris.operations.clear();
    await noise.sample(pack, 2, swell);
    expect(iris.operations, <int>[_open, _fill]);
    expect(iris.requests[iris.requests.length - 2].getUint8(4), 1, reason: 'an expression');
    iris.requests.clear();
    await noise.sample(pack.write(_hills, <String, dynamic>{'zoom': 3}), 2, swell);
    expect(iris.requests.first.getInt32(0, Endian.little), 1);
  });

  test('a newer request ends the one before', () async {
    const NoiseRequest hills = NoiseRequest(_hills, size: 128);
    final Future<Float32List> first = noise.sample(pack, 1, hills);
    final Future<void> refused = expectLater(first, throwsA(isA<PreviewCancelled>()));
    await noise.sample(pack, 2, hills);
    await refused;
    expect(iris.operations.where((int operation) => operation == _fill), hasLength(4));
  });

  test('the next process gets every file again', () async {
    const NoiseRequest hills = NoiseRequest(_hills, size: 2);
    await noise.sample(pack, 1, hills);
    iris
      ..operations.clear()
      ..instead = (_) => null;
    await noise.sample(pack, 1, hills);
    expect(iris.operations, <int>[_open, _files, _open, _fill]);
  });

  test('a problem names its file, its place and its reason', () async {
    List<int> text(String value) => <int>[value.length, 0, 0, 0, ...ascii.encode(value)];
    iris.instead = (_) => _Iris.answer(5, <int>[...text(_hills), ...text('.composite[0]'), ...text('No such style')], status: 1);
    await expectLater(
      noise.sample(pack, 1, const NoiseRequest(_hills, size: 2)),
      throwsA(isA<FormatException>().having((FormatException e) => e.message, 'message', '$_hills · .composite[0] · No such style')),
    );
  });
}
