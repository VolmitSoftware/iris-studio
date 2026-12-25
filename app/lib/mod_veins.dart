/// Balls of layered rock, as Create puts them into the ground, as objects that only replace rock.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'atlas.dart' show Json;
import 'iob.dart';
import 'mod_build.dart';
import 'mod_content.dart';
import 'mod_json.dart';
import 'mod_ores.dart' show hostsOf;
import 'mod_placement.dart';
import 'mod_shape_random.dart';
import 'mod_values.dart';
import 'preview.dart' show Voxel;

const int _variants = 8;

/// One layer: how thick it is, and which blocks it picks from.
typedef _Layer = ({Json source, double thick});

ModBuild modVein(ModFeature feature, ModLand land, HeightLimits limits, {double share = 1}) {
  final List<List<Json>> patterns = <List<Json>>[
    for (final Object? pattern in asList(feature.config['layer_patterns']))
      if (<Json>[for (final Object? layer in asList(pattern)) ?asJson(layer)] case final List<Json> layers when layers.isNotEmpty) layers,
  ];
  final int size = wholeOf(feature.config['size']).clamp(1, 64);
  if (patterns.isEmpty) throw const Refusal('It places nothing');
  final ModPlacement place = ModPlacement.read(feature.placement, limits, blockTags: land.blockTags, share: share);
  if (place.spot != ModSpot.anywhere) throw const Refusal('Its height depends on the ground');
  final String path = feature.key.replaceFirst(':', '/');
  final Map<String, Object> files = <String, Object>{};
  final List<String> keys = <String>[];
  // The patterns take turns, so that each has as many objects as the others.
  final int count = (_variants / patterns.length).ceil() * patterns.length;
  for (int i = 0; i < count; i++) {
    final Uint8List? object = _ball(patterns[i % patterns.length], size, ShapeRandom('${feature.key}/$i'), land.blockTags);
    if (object == null) continue;
    keys.add('${path}_${i + 1}');
    files['objects/${keys.last}.iob'] = object;
  }
  if (keys.isEmpty) throw const Refusal('It places nothing');
  final int reach = (size * 0.5).ceil() - 1;
  final Json entry = place.objects(<String, dynamic>{'place': keys, 'meld': true}, limits).single;
  final Json at = asJson(entry['translate'])!;
  return ModBuild(
    files: files,
    entries: <Json>[<String, dynamic>{...entry, 'translate': <String, dynamic>{...at, 'y': wholeOf(at['y']) - reach}}],
    list: 'objects',
    notes: <String>[...place.notes, 'It also replaces dirt and ores in its way'],
  );
}

Uint8List? _ball(List<Json> pattern, int size, ShapeRandom random, Map<String, List<String>> tags) {
  double between(double least, double most) => least + random.nextDouble() * (most - least);
  final double radius = size * 0.5;
  final int across = size + 1, reach = radius.ceil() - 1;
  final List<_Layer> stack = <_Layer>[];
  double total = 0;
  Json? last;
  while (total < across) {
    // A layer never follows itself, as long as there is another one.
    final List<Json> others = <Json>[for (final Json each in pattern) if (!identical(each, last)) each];
    final Json next = last = rollWeighted(others.isEmpty ? pattern : others, random);
    final double thick = math.max(0.5, between(numberOf(next['min_size'], 1), numberOf(next['max_size'], 1)));
    stack.add((source: next, thick: thick));
    total += thick;
  }
  // The layers in the order of their starts, with how far each reaches to the rim.
  final List<(double start, double rim, Json source)> layers = <(double, double, Json)>[];
  double start = (across - total) * random.nextDouble();
  for (final _Layer layer in stack) {
    final double from = layers.isEmpty ? double.negativeInfinity : start * 2 / across - 1;
    start += layer.thick;
    if (start >= 0) layers.add((from, between(0.5, 1), layer.source));
  }
  final double raw = between(-1, 1), gy = raw.sign * math.pow(raw.abs(), 1 / 3), flat = math.sqrt(math.max(0, 1 - gy * gy)), turn = between(0, 2 * math.pi);
  final double gx = math.cos(turn) * flat, gz = math.sin(turn) * flat;
  const Json waves = <String, dynamic>{'firstOctave': -3, 'amplitudes': <double>[1]};
  final ShapeNoise bend = ShapeNoise(waves, random.nextInt(1 << 30)), rim = ShapeNoise(waves, random.nextInt(1 << 30));
  final List<Voxel> cells = <Voxel>[];
  for (int z = -reach; z <= reach; z++) {
    for (int x = -reach; x <= reach; x++) {
      for (int y = -reach; y <= reach; y++) {
        final double dx = x / radius, dy = y / radius, dz = z / radius, away = dx * dx + dy * dy + dz * dz;
        if (away > 1) continue;
        final double ramp = gx * dx + gy * dy + gz * dz + bend.sample(x.toDouble(), y.toDouble(), z.toDouble()) * 1.75 / across;
        final (double, double, Json) layer = layers.lastWhere(((double, double, Json) each) => each.$1 <= ramp, orElse: () => layers.first);
        if (away > layer.$2 || away > layer.$2 * (0.875 + 0.125 * rim.sample(x.toDouble(), y.toDouble(), z.toDouble()).clamp(-1, 1))) continue;
        if (_blockOf(layer.$3, random, tags) case final String block) cells.add((x: x, y: y, z: z, block: block));
      }
    }
  }
  return cells.isEmpty ? null : encodeFixedObject(reach * 2 + 1, reach * 2 + 1, reach * 2 + 1, cells);
}

/// The block of a layer in the most usual rock, or null where the layer leaves the rock alone.
String? _blockOf(Json layer, ShapeRandom random, Map<String, List<String>> tags) {
  final List<Object?> choices = asList(layer['targets']);
  if (choices.isEmpty) return null;
  final List<Json> targets = <Json>[for (final Object? each in asList(choices[random.nextInt(choices.length)])) ?asJson(each)];
  if (targets.isEmpty) return null;
  final Json target = targets.firstWhere(
    (Json each) => hostsOf(each['target'], tags)?.contains('minecraft:stone') ?? true,
    orElse: () => targets.first,
  );
  final Json block = irisBlock(target['state']);
  if (block['block'] == 'minecraft:air') return null;
  final Map<String, dynamic> data = asJson(block['data']) ?? const <String, dynamic>{};
  return data.isEmpty ? '${block['block']}' : '${block['block']}[${(data.keys.toList()..sort()).map((String key) => '$key=${data[key]}').join(',')}]';
}
