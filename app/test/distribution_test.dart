import 'dart:typed_data';

import 'package:iris_studio/creation.dart';
import 'package:iris_studio/distribution.dart';
import 'package:iris_studio/iris_release.dart';
import 'package:iris_studio/pack.dart';
import 'package:test/test.dart';

void main() {
  final pack =
      (Creation(Foundation.standard)
            ..name = 'Stone hills'
            ..key = 'hills'
            ..spawns = true)
          .build();
  test('Git bundle handles repeated, empty and UTF-8 file names', () {
    final data = Uint8List.fromList([1, 4, 9]);
    final input = pack
        .write('read me', Uint8List(0))
        .write('notes/é.txt', data)
        .write('notes.txt', data);
    final time = DateTime.utc(2026);
    final output = gitHandoff(input, at: time);
    expect(gitHandoff(input, at: time), output);
    expect(
      String.fromCharCodes(output.take(15)),
      startsWith('# v2 git bundle'),
    );
    expect(() => gitHandoff(input.write('notes', data)), throwsFormatException);
  });
  test('compiled archive filename chooses the starting dimension', () {
    final next = pack.write('dimensions/marsh.json', pack.read(pack.dimension));
    expect(Pack.unzip(next.zip(), filename: 'marsh.iris').key, 'marsh');
    expect(Pack.unzip(next.zip()).key, 'hills');
  });
  test('only supported export targets reach the runtime', () {
    expect(
      () => const ExportRequest(ExportKind.datapack, ExportOptions(namespace: '../bad')).arguments,
      throwsFormatException,
    );
    expect(
      () => const ExportRequest(ExportKind.datapack, ExportOptions(version: '1.20')).arguments,
      throwsFormatException,
    );
    expect(const ExportRequest(ExportKind.datapack).arguments, [
      'datapack',
      minecraftVersion,
      'overworld',
      'iris_export',
      'true',
    ]);
  });
  test('one option changes, the others stay', () {
    const ExportOptions options = ExportOptions(removeUnused: true, namespace: 'hills', objects: false);
    final ExportOptions next = options.copyWith(minify: false, mode: 'preset');
    expect((next.removeUnused, next.namespace, next.objects), (true, 'hills', false));
    expect(ExportRequest(ExportKind.package, next).arguments, <String>['package', 'false']);
    expect(ExportRequest(ExportKind.datapack, next).filename('hills'), 'hills-$minecraftVersion-preset.zip');
  });
}
