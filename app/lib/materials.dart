import 'dart:math' as math;

import 'atlas.dart';
import 'cave_styles.dart';
import 'expression.dart' show Sample;
import 'iris_values.dart';
import 'noise.dart' show NoiseAtlas;
import 'pack.dart';
import 'preview.dart';
import 'water_config.dart' show numberOr;

/// A suggested layer stack, from the visible surface down. The tuples are
/// (minimum thickness, maximum thickness, material weights).
typedef Stratum = (int, int, Map<String, int>);

const materialPresets = <String, List<Stratum>>{
  'Forest floor': [
    (1, 1, {'grass_block': 7, 'podzol': 2, 'coarse_dirt': 1}),
    (2, 4, {'dirt': 8, 'rooted_dirt': 2}),
    (2, 3, {'stone': 5, 'andesite': 1}),
  ],
  'Sedimentary rock': [
    (1, 2, {'gravel': 3, 'clay': 1}),
    (1, 2, {'calcite': 4, 'diorite': 1}),
    (3, 6, {'tuff': 4, 'stone': 3}),
  ],
  'Sandstone': [
    (2, 3, {'sand': 8, 'suspicious_sand': 1}),
    (3, 5, {'sandstone': 9, 'cut_sandstone': 1}),
    (1, 3, {'smooth_sandstone': 1}),
  ],
  'Volcanic stone': [
    (1, 2, {'blackstone': 6, 'basalt': 3, 'magma_block': 1}),
    (2, 5, {'smooth_basalt': 5, 'tuff': 1}),
    (1, 3, {'deepslate': 1}),
  ],
  'Glacial shelf': [
    (1, 2, {'snow_block': 6, 'packed_ice': 1}),
    (2, 6, {'packed_ice': 5, 'blue_ice': 1}),
    (2, 4, {'stone': 5, 'gravel': 1}),
  ],
  'Reef bed': [
    (1, 2, {'sand': 4, 'gravel': 2, 'clay': 1}),
    (2, 4, {'sandstone': 4, 'stone': 1}),
  ],
};

List<Json> materialLayers(String preset) => [
  for (final (min, max, weights) in materialPresets[preset]!)
    {
      'minHeight': min,
      'maxHeight': max,
      'palette': [
        for (final entry in weights.entries)
          {
            'block': 'minecraft:${entry.key}',
            if (entry.value > 1) 'weight': entry.value,
          },
      ],
    },
];

int weightOf(dynamic item) => item is Map && item['weight'] is int
    ? (item['weight'] as int)
          .clamp(IrisBlockData.weightRange.min, IrisBlockData.weightRange.max)
          .toInt()
    : IrisBlockData.weight;

Map<String, String> inlineStates(String key) {
  if (!key.contains('[')) return {};
  return {
    for (final pair in key.split('[').last.replaceAll(']', '').split(','))
      if (pair.contains('='))
        pair.split('=').first.trim(): pair.split('=').last.trim(),
  };
}

Map<String, String> blockStates(String id, dynamic data) => {
  ...inlineStates(id),
  if (data is Map)
    for (final e in data.entries) '${e.key}': '${e.value}',
};

const List<String> _compass = <String>['north', 'east', 'south', 'west'];

/// The key of a block turned clockwise by quarters, seen from above.
String turnedBlock(String key, int quarters) => quarters % 4 == 0
    ? key
    : _changed(key, (String word) => switch (_compass.indexOf(word)) {
        -1 => quarters.isOdd ? const <String, String>{'x': 'z', 'z': 'x'}[word] ?? word : word,
        final int side => _compass[(side + quarters) % 4],
      }, (int rotation) => rotation + 4 * quarters);

/// The key of a block seen in a mirror, its left on its right.
String flippedBlock(String key) => _changed(
  key,
  (String word) => const <String, String>{'east': 'west', 'west': 'east', 'left': 'right', 'right': 'left'}[word] ?? word,
  (int rotation) => -rotation,
);

/// [key] with every direction in its state replaced, and its sixteenths of a turn.
String _changed(String key, String Function(String word) word, int Function(int rotation) turn) {
  final Map<String, String> states = inlineStates(key);
  if (states.isEmpty) return key;
  // Rails name north and south before east and west.
  int order(String side) => _compass.indexOf(side) + (_compass.indexOf(side).isOdd ? _compass.length : 0);
  String words(String text) {
    final List<String> parts = text.split('_').map(word).toList();
    if (parts.every(_compass.contains)) parts.sort((String a, String b) => order(a) - order(b));
    return parts.join('_');
  }

  return '${key.split('[').first}[${<String>[
    for (final MapEntry<String, String> state in states.entries)
      if ((state.key, int.tryParse(state.value)) case ('rotation', final int rotation))
        'rotation=${turn(rotation) % 16}'
      else
        '${words(state.key)}=${words(state.value)}',
  ].join(',')}]';
}

const String missingBlock = 'minecraft:${IrisBlockData.block}';

/// The block of [item], or [usual] where it names none.
String blockWithState(Json item, {String usual = missingBlock}) {
  final String name = item['block'] is String ? item['block'] as String : usual;
  if (item['data'] is! Map || item['data'].isEmpty) return name;
  final data = blockStates(name, item['data']);
  return '${name.split("[").first}[${data.entries.map((e) => "${e.key}=${e.value}").join(",")}]';
}

/// Iris merges the placement's state overrides on top of each linked block.
/// Keep the original key in the document and only resolve for display.
class BlockAppearance {
  final String id;
  final Map<String, String> states;
  final bool cyclic;
  BlockAppearance(this.id, this.states, {this.cyclic = false});
  String get key => blockWithState({'block': id, 'data': states});
}

BlockAppearance resolveBlock(
  Pack? pack,
  String key, [
  Map<String, String>? overrides,
]) {
  var id = key.split('[').first;
  var states = <String, String>{...inlineStates(key), ...?overrides};
  final seen = <String>{};
  while (pack != null &&
      !id.contains(':') &&
      pack.files.containsKey('blocks/$id.json')) {
    if (!seen.add(id)) return BlockAppearance(id, states, cyclic: true);
    try {
      final doc = pack.read('blocks/$id.json');
      final base = doc['block'];
      if (base is! String) break;
      states = {...blockStates(base, doc['data']), ...states};
      id = base.split('[').first;
    } on FormatException {
      break; // The document inspector reports the invalid definition.
    }
  }
  return BlockAppearance(id, states);
}

Json? resolveMaterial(Pack pack, dynamic item) {
  if (item is Json) return item;
  if (item is String && item.startsWith('snippet/')) {
    final path = item.endsWith('.json') ? item : '$item.json';
    if (pack.files.containsKey(path)) {
      try {
        return pack.read(path);
      } on FormatException {
        return null;
      }
    }
  }
  return null;
}

/// A cross-section of the layers of a palette [channel], without their slopes.
class PaletteSample {
  final Model model = Model();
  final Map<String, int> counts = <String, int>{};
  final Set<String> unresolved = <String>{};
  PaletteSample(
    Pack pack,
    List<dynamic> layers,
    int seed, {
    int? isolate,
    int Function(int, int)? relief,
    NoiseAtlas? noise,
    String channel = 'layers',
  }) {
    final CaveStyles styles = CaveStyles.seeded(pack, noise, seed);
    final List<({int min, int max, CaveField blocks, Sample? thickness, List<(int, String)> rows})> prepared =
        <({int min, int max, CaveField blocks, Sample? thickness, List<(int, String)> rows})>[];
    for (final (int i, Object? entry) in layers.indexed) {
      if (isolate != null && isolate != i) continue;
      final Json? layer = resolveMaterial(pack, entry);
      if (layer == null || layer['palette'] is! List) {
        unresolved.add(entry.toString());
        continue;
      }
      final int min = layer['minHeight'] is int
          ? (layer['minHeight'] as int)
                .clamp(
                  IrisBiomePaletteLayer.minHeightRange.min,
                  IrisBiomePaletteLayer.minHeightRange.max,
                )
                .toInt()
          : IrisBiomePaletteLayer.minHeight;
      final int max = layer['maxHeight'] is int
          ? (layer['maxHeight'] as int)
                .clamp(
                  IrisBiomePaletteLayer.maxHeightRange.min,
                  IrisBiomePaletteLayer.maxHeightRange.max,
                )
                .toInt()
          : IrisBiomePaletteLayer.maxHeight;
      int total = 0;
      final List<(int, String)> rows = <(int, String)>[];
      for (final Object? raw in layer['palette']) {
        final Json? item = resolveMaterial(pack, raw);
        if (item == null) {
          unresolved.add('$raw');
          continue;
        }
        final BlockAppearance resolved = resolveBlock(pack, blockWithState(item));
        if (resolved.cyclic) unresolved.add(resolved.id);
        total += weightOf(item);
        rows.add((total, resolved.key));
      }
      if (rows.isEmpty) continue;
      prepared.add((
        min: min,
        max: math.max(min, max),
        blocks: switch (channel) {
          'rockPalette' || 'fluidPalette' => styles.column(layer['style']),
          'slab' || 'wall' => styles.field(layer['style'], zoom: numberOr(layer['zoom'], IrisBiomePaletteLayer.zoom)),
          'deposits' => styles.rolls.at,
          _ => styles.layer(layer, i) ?? styles.rolls.at,
        },
        thickness: channel == 'deposits' ? null : styles.thickness(layer, i),
        rows: rows,
      ));
    }
    for (int x = 0; x < 22; x++) {
      for (int z = 0; z < 14; z++) {
        int depth = 0;
        final int y0 = relief?.call(x, z) ?? 0;
        for (final (int i, ({int min, int max, CaveField blocks, Sample? thickness, List<(int, String)> rows}) item) in prepared.indexed) {
          final double share = item.min == item.max ? 0 : item.thickness?.call(x.toDouble(), z.toDouble()) ?? .5;
          final int thickness = (item.min + (item.max - item.min) * share).round();
          for (int y = 0; y < thickness && depth < 30; y++, depth++) {
            final String block = palettePick(item.rows, item.blocks(x, y, z, i));
            counts[block] = (counts[block] ?? 0) + 1;
            // An orbit or a layer cut can expose any column from below.
            model.voxels.add((x: x, y: y0 - depth, z: z, block: block));
          }
          if (depth >= 30) break;
        }
      }
    }
  }
}

/// The entry of [rows] at a share from 0 to 1. The first of a row counts the weights up to it.
T palettePick<T>(List<(int, T)> rows, double share) {
  // Iris rounds to the nearest entry, so the ends get half a share.
  final int entry = share.isNaN ? 0 : (share * (rows.last.$1 - 1)).round();
  for (final (int, T) row in rows) {
    if (entry < row.$1) return row.$2;
  }
  return rows.last.$2;
}

List<dynamic> layersFor(Json doc, String channel) {
  if (channel == '') return [doc];
  final values = doc[channel];
  return values is List
      ? values
      : values == null
      ? []
      : [values];
}
