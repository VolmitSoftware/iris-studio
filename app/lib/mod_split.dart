/// Takes features apart that only pick, repeat or wrap others.
library;

import 'atlas.dart' show Json;
import 'mod_blocks.dart' show placedBlocks;
import 'mod_content.dart';
import 'mod_json.dart';
import 'mod_plants.dart' show patchSteps, patchTypes, spread;
import 'mod_shape_parts.dart' show choicesOf;
import 'mod_values.dart';

/// [feature] as one JSON object.
Json wholeFeature(ModFeature feature) => <String, dynamic>{...feature.config, 'type': feature.type};

String typeOfFeature(ModFeature feature) => typeOf(<String, dynamic>{'type': feature.type});

/// A feature inside of another one, with the chance that it is picked.
typedef FeaturePart = ({ModFeature feature, double share});

ModFeature _with(ModFeature feature, Json json, List<Json> placement, [String? key]) => ModFeature(
  key: key ?? feature.key,
  type: '${json['type'] ?? ''}',
  config: <String, dynamic>{...json}..remove('type'),
  placement: placement,
  kind: feature.kind,
  biomes: feature.biomes,
  blocks: placedBlocks(json),
);

/// [feature] with [placement] in the place of its own.
ModFeature placedAt(ModFeature feature, List<Json> placement) => _with(feature, wholeFeature(feature), placement);

ModFeature withConfig(ModFeature feature, Json config) => _with(feature, <String, dynamic>{...config, 'type': feature.type}, feature.placement);

/// The feature that [holder] has inside of [feature]. Its placement goes after [placement].
ModFeature heldBy(ModFeature feature, Object? holder, List<Json> placement) {
  final (List<Json> own, Json json) = _open(holder);
  return _with(feature, json, <Json>[...placement, ...own]);
}

/// The placement and the feature of [holder], through everything that only wraps it.
(List<Json>, Json) _open(Object? holder) {
  final List<Json> placement = <Json>[];
  Object? at = holder;
  for (int depth = 0; depth < 16; depth++) {
    if (at is String) throw Refusal('It needs ${fullId(at)}, which no file describes');
    final Json? json = asJson(at);
    if (json == null) break;
    final bool wraps = json.containsKey('feature') && const <String>{'', 'lithostitched:placed'}.contains(typeOf(json));
    if (!wraps) {
      if (!json.containsKey('type')) break;
      return (placement, <String, dynamic>{...json, ...?asJson(json['config'])}..remove('config'));
    }
    placement.addAll(<Json>[for (final Object? each in asList(json['placement'])) ?asJson(each)]);
    at = json['feature'];
  }
  throw const Refusal('A feature inside of it cannot be read');
}

Json _states(Map<String, num> weights) => <String, dynamic>{
  'type': 'minecraft:weighted_state_provider',
  'entries': <Json>[
    for (final MapEntry<String, num> each in weights.entries)
      if (each.value > 0) <String, dynamic>{'data': irisState(each.key), 'weight': each.value},
  ],
};

/// A state such as `minecraft:kelp[age=1]` as the game writes it.
Json irisState(String text) {
  final Json block = irisBlock(text);
  return <String, dynamic>{'id': block['block'], 'properties': ?block['data']};
}

/// [feature] without wrappers, and with the types of older versions and of mods in the words of today.
ModFeature plainFeature(ModFeature feature) {
  ModFeature at = feature;
  for (int depth = 0; depth < 16; depth++) {
    final String type = typeOfFeature(at);
    final Json config = at.config;
    if (type == 'lithostitched:placed' || patchTypes.contains(type)) {
      final (List<Json> placement, Json inner) = _open(config['feature']);
      final List<Json> steps = type == 'lithostitched:placed' ? asList(config['placement']).map(asJson).nonNulls.toList() : const <Json>[];
      // The steps of a patch end with the placement of what is inside of it.
      final List<Json> patch = patchSteps(at);
      at = _with(at, inner, <Json>[...at.placement, ...steps, ...patch.take(2), ...placement]);
      continue;
    }
    if (config['config'] case final Json inner when config.length == 1) {
      at = _with(at, <String, dynamic>{...inner, 'type': at.type}, at.placement);
      continue;
    }
    // Mods that keep a copy of the lake of the game describe it the same way.
    if (type.endsWith(':lake') && config['fluid'] != null && config['barrier'] != null) {
      return _with(at, <String, dynamic>{...config, 'type': 'minecraft:lake'}, at.placement);
    }
    ModFeature now(Json json, [List<Json> more = const <Json>[]]) => _with(at, json, <Json>[...at.placement, ...more]);
    switch (type) {
      case 'nether_forest_vegetation':
        final int wide = wholeOf(config['spread_width'], 8), high = wholeOf(config['spread_height'], 4);
        return now(<String, dynamic>{'type': 'minecraft:simple_block', 'to_place': config['state_provider']}, spread(wide * wide, wide - 1, high - 1));
      case 'twisting_vines':
        final int wide = wholeOf(config['spread_width'], 8), high = wholeOf(config['spread_height'], 4);
        return now(<String, dynamic>{
          'type': 'minecraft:block_column',
          'direction': 'up',
          'layers': <Json>[
            <String, dynamic>{
              'height': <String, dynamic>{'type': 'minecraft:uniform', 'min_inclusive': 0, 'max_inclusive': wholeOf(config['max_height'], 8) - 1},
              'provider': irisState('minecraft:twisting_vines_plant'),
            },
            <String, dynamic>{'height': 1, 'provider': irisState('minecraft:twisting_vines')},
          ],
        }, spread(wide * wide, wide, high));
      case 'kelp':
        return now(<String, dynamic>{
          'type': 'minecraft:block_column',
          'direction': 'up',
          'layers': <Json>[
            <String, dynamic>{
              'height': <String, dynamic>{'type': 'minecraft:uniform', 'min_inclusive': 1, 'max_inclusive': 10},
              'provider': irisState('minecraft:kelp_plant'),
            },
            <String, dynamic>{'height': 1, 'provider': irisState('minecraft:kelp')},
          ],
        });
      case 'seagrass':
        final double tall = numberOf(config['probability'], 0).clamp(0, 1).toDouble();
        return now(<String, dynamic>{
          'type': 'minecraft:simple_block',
          'to_place': _states(<String, num>{'minecraft:seagrass': 1 - tall, 'minecraft:tall_seagrass[half=lower]': tall}),
        });
      case 'sea_pickle':
        return now(<String, dynamic>{
          'type': 'minecraft:simple_block',
          'to_place': _states(<String, num>{for (int i = 1; i <= 4; i++) 'minecraft:sea_pickle[pickles=$i,waterlogged=true]': 1}),
        }, spread(spreadOf(config['count']).mean.round(), 8, 0));
      default:
        return at;
    }
  }
  throw const Refusal('It has too many parts');
}

/// What [feature] picks from, or null when it is no choice. The parts of a wild crop all come.
List<FeaturePart>? partsOfFeature(ModFeature feature) {
  final List<(Object?, double)>? choices = switch (typeOfFeature(feature)) {
    // Without a weight an entry is the feature itself.
    'lithostitched:weighted_selector' => choicesOf(<String, dynamic>{
      'type': feature.type,
      'features': <Json>[
        for (final Object? each in asList(feature.config['features']))
          if (asJson(each) case final Json entry) entry.containsKey('data') ? entry : <String, dynamic>{'data': entry, 'weight': 1},
      ],
    }),
    'farmersdelight:wild_crop' => _crop(feature.config),
    _ => choicesOf(wholeFeature(feature)),
  };
  if (choices == null) return null;
  final List<FeaturePart> parts = <FeaturePart>[];
  for (final (int i, (Object? holder, double share)) in choices.indexed) {
    if (share <= 0) continue;
    final (List<Json> placement, Json json) = _open(holder);
    if (typeOf(json) == 'no_op') continue;
    parts.add((feature: _with(feature, json, <Json>[...feature.placement, ...placement], '${feature.key}/${i + 1}'), share: share));
  }
  return parts;
}

/// The ground, the crop in the middle and what grows around it, each tried equally often.
List<(Object?, double)> _crop(Json config) {
  final int tries = wholeOf(config['tries'], 64), wide = wholeOf(config['xz_spread'], 4), high = wholeOf(config['y_spread'], 3);
  Json around(Object? feature, int wide) => <String, dynamic>{'feature': feature, 'placement': spread(tries, wide, high)};
  return <(Object?, double)>[
    for (final (String part, int reach) in <(String, int)>[('floor_feature', wide), ('primary_feature', wide - 2), ('secondary_feature', wide)])
      if (config[part] != null) (around(config[part], reach < 0 ? 0 : reach), 1),
  ];
}

/// Every feature inside of [feature] that holds no others.
Iterable<ModFeature> leavesOf(ModFeature feature, [int depth = 0]) sync* {
  if (depth > 16) throw const Refusal('It has too many parts');
  final ModFeature plain = plainFeature(feature);
  final List<FeaturePart>? parts = partsOfFeature(plain);
  if (parts == null) {
    yield plain;
    return;
  }
  for (final FeaturePart part in parts) {
    yield* leavesOf(part.feature, depth + 1);
  }
}
