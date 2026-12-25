import 'dart:io';
import 'dart:typed_data';

import 'package:iris_studio/host.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/sketches.dart';

import 'lib/engine.dart';
import 'lib/sketch_isolate.dart';

/// Compares the noise of Studio's pictures to a full Iris workspace after changes to the authored generator, nested
/// snippets and expressions. Run it after tool/noise-graph.cjs.
Future<void> main(List<String> args) async {
  final Engine engine = Engine(File('../build/engine-path').readAsStringSync().trim());
  final Sketches sketches = irisSketches(engine.worlds);
  const String terrain = 'generators/terrain.json';
  const String expression = 'expressions/check.json';
  bool equal(Float32List a, Float32List b) {
    for (int i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return a.length == b.length;
  }

  Future<Float32List> compare(Pack pack, String path, {int seed = 1337, Float32List? previous}) async {
    final NoiseRequest request = NoiseRequest(path, size: 128, span: 96, x: -12, z: 21);
    final Float32List full = await engine.noise(pack, seed, request);
    final Float32List data = (await sketches.noise(pack, seed, request).result).data;
    if (!equal(full, data) || data.any((double n) => !n.isFinite) || data.every((double n) => n == data.first)) {
      throw StateError('Unexpected or inconsistent field for $path');
    }
    if (previous != null && equal(data, previous)) throw StateError('Stale samples for $path');
    stdout.writeln('Matched ${data.length} samples for $path');
    return data;
  }

  try {
    final Pack pack = Pack.unzip(File(args.single).readAsBytesSync());
    final Float32List initial = await compare(pack, terrain);
    final Pack edited = pack.write(terrain, <String, dynamic>{...pack.read(terrain), 'zoom': 1.25});
    final Float32List changed = await compare(edited, terrain, previous: initial);
    await compare(edited, terrain, seed: 481, previous: changed);
    final Pack nested = pack
        .write(expression, <String, dynamic>{'expression': '0.5 + 0.4 * sin(x/12) * cos(y/8)'})
        .write('snippet/style/field.json', <String, dynamic>{'expression': 'check'})
        .write('snippet/generator/warp.json', <String, dynamic>{'seed': 0, 'style': 'snippet/style/field'})
        .write(terrain, <String, dynamic>{
      'seed': 100,
      'composite': <String>['snippet/generator/warp'],
    });
    final Float32List linked = await compare(nested, terrain);
    final Pack modified = nested.write(expression, <String, dynamic>{'expression': '0.5 + 0.2 * cos(x/7) * sin(y/13)'});
    await compare(modified, terrain, previous: linked);
    await compare(modified, expression);
    if (!equal(initial, await compare(pack, terrain))) throw StateError('Reseeding changed the original field');
  } finally {
    sketches.stop();
    await engine.close();
  }
}
