import 'dart:io';

import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/caves.dart';
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/pixels.dart';
import 'package:iris_studio/sketches.dart';

import 'lib/engine.dart';
import 'lib/sketch_isolate.dart';

Future<void> main() async {
  final engine = Engine(File('../build/engine-path').readAsStringSync().trim());
  var pack =
      (Creation(Foundation.overworld)
            ..name = 'Underground'
            ..key = 'underground')
          .build();
  final dim = pack.read(pack.dimension);
  dim['caves'] = [
    for (final (i, _) in caveTemplates.entries.indexed) 'trial-$i',
  ];
  pack = pack.write(pack.dimension, dim);
  for (final (i, t) in caveTemplates.values.indexed) {
    pack = pack.write('caves/trial-$i.json', t);
  }
  try {
    for (final (i, name) in [...caveTemplates.keys, 'Combined'].indexed) {
      final key = i < caveTemplates.length ? 'caves/trial-$i.json' : null;
      // The name of a cave seeds its noise, so the first place can be solid.
      CaveVolume data;
      int offset = i;
      do {
        data = await engine.cave(pack, 1337, CavePosition(key, offset: offset));
      } while (data.counts[CaveCell.rock.index] == CaveVolume.total && key != null && ++offset < i + 8);
      stdout.writeln('$name · $offset · ${data.counts}');
      if (data.ground != null || data.counts.reduce((a, b) => a + b) != 262144) {
        throw StateError('Invalid volume');
      }
      if (data.counts[CaveCell.rock.index] == CaveVolume.total ||
          (name == 'Flooded chambers' &&
              data.counts[CaveCell.water.index] == 0) ||
          (name == 'Magma tubes' && data.counts[CaveCell.lava.index] == 0)) {
        throw StateError('Missing cave geometry or fluid for $name');
      }
      if (name == 'Noise network' && data.density == null) {
        throw StateError('Missing density');
      }
      for (final mode in CavePlane.values) {
        File('../build/cave-$i-${mode.name}.png')
            .writeAsBytesSync(data.render(mode, 52).png());
      }
    }
    final Sketches sketches = irisSketches(engine.worlds);
    await _checkSketches(sketches, pack);
    await _checkBeds(sketches, pack);
    sketches.stop();
    final chunk = await engine.generate(pack, 1337, 0, 0);
    stdout.writeln('Generated ${chunk.height} levels');
    File('../build/caves.zip').writeAsBytesSync(pack.zip());
  } finally {
    await engine.close();
  }
}

/// The caves that the page draws under flat ground, each where it shows well.
Future<void> _checkSketches(Sketches sketches, Pack pack) async {
  final Set<int> pictures = <int>{};
  for (final (int i, String name) in caveTemplates.keys.indexed) {
    final String path = 'caves/trial-$i.json';
    final CaveVolume cave = await sketches.cave(pack, 1337, CavePosition.open(path), pack.read(path)).result;
    final Pixels? picture = await sketches.cavePicture(pack, 1337, path, pack.read(path), 88).result;
    stdout.writeln('$name · ${cave.x + 32} ${cave.y + 32} ${cave.z + 32} · ${cave.counts}');
    File('../build/cave-sketch-$i.png').writeAsBytesSync(cave.render(CavePlane.cutaway, 52).png());
    final double open = 1 - (cave.counts[CaveCell.rock.index] + cave.counts[CaveCell.pillar.index]) / CaveVolume.total;
    final bool pillars = caveTemplates[name]!['cavern']?['pillars'] != null;
    if (cave.ground == null || open < .09 || open > .76 || pillars && cave.counts[CaveCell.pillar.index] == 0) {
      throw StateError('$name shows ${(open * 100).round()} % open');
    }
    if (picture == null || !pictures.add(Object.hashAll(picture.rgba))) throw StateError('$name has no picture of its own');
  }
}

/// The slate beds of the overworld pack: the middle of a picture can show their thin rooms while the rest is rock.
Future<void> _checkBeds(Sketches sketches, Pack pack) async {
  const String path = 'caves/shapes/stone/slate-beds.json';
  const Json beds = <String, dynamic>{
    'seed': 1891374725,
    'depth': <String, dynamic>{'min': -168, 'max': -37},
    'fade': 10,
    'surfaceClearance': 14,
    'ceilingFade': 7,
    'tunnel': <String, dynamic>{
      'width': <String, dynamic>{
        'min': 10,
        'max': 15,
        'style': <String, dynamic>{'style': 'SIMPLEX', 'zoom': 1.8},
      },
      'height': 4,
      'spacing': <String, dynamic>{'horizontal': 86, 'vertical': 45},
      'warp': <String, dynamic>{'style': 'SIMPLEX', 'zoom': .88, 'multiplier': 6},
      'verticalWarp': .12,
      'coverage': .76,
    },
    'cavern': <String, dynamic>{'size': 81, 'height': 10, 'coverage': .056, 'roughness': .12},
  };
  final Json deep = <String, dynamic>{
    ...pack.read(pack.dimension),
    'dimensionHeight': <String, dynamic>{'min': -256, 'max': 512},
    'fluidHeight': 50,
    'varyCaveWalls': true,
  };
  final Pack changed = pack.write(pack.dimension, deep).write(path, beds);
  final CaveVolume cave = await sketches.cave(changed, 1337, CavePosition.open(path), beds).result;
  final Pixels picture = (await sketches.cavePicture(changed, 1337, path, beds, 128).result)!;
  final int stone = CaveCell.rock.rgb, solid = Pixels.channels(stone >> 16, stone >> 8 & 255, stone & 255);
  final int rock = picture.rgba.where((int pixel) => pixel == solid).length;
  final double layer = 1 - rock / picture.rgba.length;
  final double volume = 1 - cave.counts[CaveCell.rock.index] / CaveVolume.total;
  stdout.writeln('Slate beds · ${cave.x + 32} ${cave.y + 32} ${cave.z + 32} · list $layer · large $volume');
  if (layer < .1 || volume < .09) throw StateError('The slate beds are hidden');
}
