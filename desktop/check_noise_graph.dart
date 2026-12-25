import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/bundle_io.dart';
import 'package:iris_studio/host.dart';
import 'package:iris_studio/noise.dart';
import 'package:iris_studio/noise_grid.dart';
import 'package:iris_studio/noise_designer.dart';
import 'package:iris_studio/noise_designer_mixes.dart';
import 'package:iris_studio/pack.dart';

import 'lib/engine.dart';

/// Read the pack exported by tool/noise-graph.cjs and exercise its authored
/// generator, then compare deterministic composition against the native engine.
Future<void> main(List<String> args) async {
  final engine = Engine(File('../build/engine-path').readAsStringSync().trim());
  final pack = Pack.unzip(File(args.single).readAsBytesSync());
  const path = 'generators/terrain.json';
  const grid = NoiseRequest(path, size: 64, x: -12, z: 21, span: 96);
  final atlas = NoiseAtlas(
    repositoryBundle('..', 'iris/noise'),
  );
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
    final trial = pack
        .write('expressions/check.json', {
          'expression': '0.5 + 0.4 * sin(x/12) * cos(y/8)',
        })
        .write(path, {
          'seed': 100,
          'opacity': .85,
          'zoom': 1.25,
          'exponent': 1.2,
          'surfaceDetail': .3,
          'offsetX': -3,
          'offsetZ': 12,
          'cliffHeightMin': 19,
          'cliffHeightMax': 19,
          'composite': [
            {
              'seed': 0,
              'style': {'expression': 'check'},
              'zoom': 1.4,
              'opacity': .7,
              'parametric': true,
              'negative': true,
              'fracture': [
                {
                  'seed': 1,
                  'style': {'expression': 'check'},
                  'opacity': .6,
                },
                {
                  'seed': 2,
                  'style': {'expression': 'check'},
                  'enabled': false,
                  'offsetY': 22,
                },
              ],
            },
            {
              'seed': 3,
              'style': {'expression': 'check'},
              'opacity': .35,
              'offsetX': 5,
            },
          ],
        });
    final exact = await engine.noise(trial, 1337, grid);
    final sketch = NoiseSketch(trial, atlas, 1337).sample(grid);
    double error = 0;
    for (int i = 0; i < exact.length; i++) {
      error = math.max(error, (exact[i] - sketch.data[i]).abs());
    }
    if (!error.isFinite || error > .00001) {
      throw StateError(
        'Expression composition differs by $error. First sample ${exact.first} vs ${sketch.data.first}',
      );
    }
    stdout.writeln(
      'Generated a chunk and matched ${exact.length} expression, fracture, cliff and smoothing samples within $error.',
    );
    await _checkDesigns(engine, atlas);
  } finally {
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

/// Studio draws the styles from tiles, which lie elsewhere than those of Iris.
/// Here each noise gets a pattern that both calculate.
Json _exactNoises(Json file) => <String, dynamic>{
  ...file,
  for (final String list in const <String>['variables', 'functions'])
    if (file[list] case final List<Object?> entries)
      list: <Object?>[
        for (final Json entry in entries.cast<Json>())
          <String, dynamic>{
            ...entry,
            if (entry['styleValue'] case final Json style)
              'styleValue': <String, dynamic>{...style, 'expression': 'pattern-${style['seed']}'},
          },
      ],
};

/// Every operation and every starting mix of the noise designer, as the file
/// that it saves.
Future<void> _checkDesigns(Engine engine, NoiseAtlas atlas) async {
  // Studio draws no noise with a third coordinate, so there is nothing to compare.
  final Iterable<NodeKind> drawn = operations.where((NodeKind kind) => (kind.pattern?.coordinates ?? 2) == 2);
  final Map<String, Json> files = <String, Json>{
    for (final NodeKind kind in <NodeKind>[...Sources.fixed, ...drawn])
      for (final bool wired in <bool>[false, if (kind.ports.length > 1) true])
        '${kind.id}-${wired ? 'noise' : 'numbers'}': _single(kind, wired: wired).write(),
    for (final (int i, Json mix) in startingMixes.values.indexed) 'mix-$i': Design.read(mix).write(),
  };
  Pack pack = Pack('designs', const <String, Uint8List>{});
  files.forEach((String name, Json file) => pack = pack.write('expressions/$name.json', _exactNoises(file)));
  for (int i = 1; i <= 5; i++) {
    pack = pack.write('expressions/pattern-$i.json', <String, dynamic>{
      'expression': '0.5 + 0.55 * sin(x / ${9 + i * 4} + $i) * cos(y / ${19 - i * 2} - $i)',
    });
  }
  final NoiseSketch sketch = NoiseSketch(pack, atlas, 1337);
  final List<String> wrong = <String>[];
  double worst = 0;
  int samples = 0;
  for (final String name in files.keys) {
    final NoiseRequest grid = NoiseRequest('expressions/$name.json', size: 48, x: -12, z: 21, span: 300);
    final Float32List exact = await engine.sampleField(pack, 1337, grid);
    final Float32List studio = sketch.sample(grid).data;
    double error = 0;
    int off = 0;
    for (int i = 0; i < exact.length; i++) {
      final double wanted = exact[i], value = studio[i];
      if (wanted == value || wanted.isNaN && value.isNaN) continue;
      final double here = (wanted - value).abs() / math.max(1, wanted.abs());
      if (here.isNaN || here > .00001) off++;
      error = here.isNaN ? double.infinity : math.max(error, here);
    }
    samples += exact.length;
    if (!exact.any((double value) => value.isFinite)) wrong.add('$name: no finite sample');
    if (off > 0) wrong.add('$name: $off of ${exact.length} samples, up to $error, ${files[name]!['expression']}');
    worst = math.max(worst, error);
  }
  if (wrong.isNotEmpty) throw StateError('Designs differ from Iris:\n${wrong.join('\n')}');
  stdout.writeln('Matched $samples samples of ${files.length} noise designs within $worst.');
}
