import 'dart:io';
import 'dart:typed_data';

import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/host.dart';
import 'package:iris_studio/iris_noise.dart';
import 'package:iris_studio/noise_grid.dart';
import 'package:iris_studio/noise_designer.dart';
import 'package:iris_studio/noise_designer_mixes.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/sketches.dart';

import 'lib/engine.dart';
import 'lib/sketch_isolate.dart';

/// Reads the pack exported by tool/noise-graph.cjs, samples its authored generator and generates a chunk with it. Then
/// samples what the noise designer writes.
Future<void> main(List<String> args) async {
  final engine = Engine(File('../build/engine-path').readAsStringSync().trim());
  final pack = Pack.unzip(File(args.single).readAsBytesSync());
  const path = 'generators/terrain.json';
  const grid = NoiseRequest(path, size: 64, x: -12, z: 21, span: 96);
  final Sketches sketches = irisSketches(engine.worlds);
  try {
    final samples = NoiseGrid(await engine.noise(pack, 1337, grid), grid.size);
    if (samples.invalid != 0 || samples.min >= samples.max) {
      throw StateError('Empty or invalid generator');
    }
    stdout.writeln(
      'Iris sampled the authored generator from ${samples.min} to ${samples.max}.',
    );
    final chunk = await engine.generate(pack, 1337, -1, 1);
    if (chunk.palette.isEmpty || chunk.x != -1 || chunk.z != 1) {
      throw StateError('Failed to generate the edited terrain.');
    }
    await _checkDesigns(sketches);
  } finally {
    sketches.stop();
    await engine.close();
  }
}

/// One node of [kind] with its numbers, or with a noise in every port.
Design _single(NodeKind kind, {required bool wired}) {
  Design design = Design.empty;
  final Map<int, Feed> feeds = <int, Feed>{};
  for (final (int i, Port port) in kind.ports.indexed) {
    if (!wired && i > 0 && port is! PatternPort) continue;
    final (Design next, int id) = design.add(
      Sources.noise,
      name: 'n$i',
      data: <String, dynamic>{
        'styleValue': <String, dynamic>{'style': 'SIMPLEX', 'zoom': 1 + i / 4, 'seed': i + 1},
        if (port is PatternPort) 'args': port.coordinates,
      },
    );
    design = next;
    feeds[i] = Wire(id);
  }
  final (Design whole, int id) = design.add(kind, feeds: feeds);
  return whole.connect(id, Design.output, 0);
}

/// Every operation and every starting mix of the noise designer, as the file
/// that it saves.
Future<void> _checkDesigns(Sketches sketches) async {
  final Map<String, Json> files = <String, Json>{
    for (final NodeKind kind in <NodeKind>[...Sources.fixed, ...operations])
      for (final bool wired in <bool>[false, if (kind.ports.length > 1) true])
        '${kind.id}-${wired ? 'noise' : 'numbers'}': _single(kind, wired: wired).write(),
    for (final (int i, Json mix) in startingMixes.values.indexed) 'mix-$i': Design.read(mix).write(),
  };
  Pack pack = Pack('designs', const <String, Uint8List>{});
  files.forEach((String name, Json file) => pack = pack.write('expressions/$name.json', file));
  final List<String> wrong = <String>[];
  for (final String name in files.keys) {
    final NoiseRequest grid = NoiseRequest('expressions/$name.json', size: 48, x: -12, z: 21, span: 300);
    try {
      final NoiseGrid samples = await sketches.noise(pack, 1337, grid).result;
      if (samples.invalid == samples.data.length) wrong.add('$name: no finite sample, ${files[name]!['expression']}');
    } on NoiseProblem catch (problem) {
      wrong.add('$name: ${problem.message}, ${files[name]!['expression']}');
    }
  }
  if (wrong.isNotEmpty) throw StateError('Iris cannot sample these designs:\n${wrong.join('\n')}');
  stdout.writeln('Sampled ${files.length} noise designs.');
}
