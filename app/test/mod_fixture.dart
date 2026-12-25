import 'dart:convert';
import 'dart:typed_data';

import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/zip.dart';

/// A jar or datapack of [files]. Texts stay as they are, bytes too, and everything else becomes JSON.
Uint8List jarOf(Map<String, Object> files) => writeZip(<String, Uint8List>{
  for (final MapEntry<String, Object> file in files.entries)
    file.key: switch (file.value) {
      final Uint8List bytes => bytes,
      final String text => utf8.encode(text),
      final Object json => utf8.encode(jsonEncode(json)),
    },
}, modified: DateTime(2026));

/// Stands for the land of Minecraft, as `land.gz` has it.
Uint8List landOf(Map<String, Object> files) => jarOf(<String, Object>{
  'release.json': <String, Object>{'data': 129, 'resource': 104, 'features': <String>['minecraft:ore']},
  ...files,
});

Json biomeJson({
  double temperature = 0.8,
  double downfall = 0.4,
  bool rain = true,
  List<List<String>> features = const <List<String>>[],
}) => <String, dynamic>{
  'temperature': temperature,
  'downfall': downfall,
  'has_precipitation': rain,
  'effects': <String, dynamic>{},
  'features': features,
};

/// An ore of the block [block] in stone, [count] times in a chunk.
Json oreJson(String block, {int size = 8, String tag = 'minecraft:stone_ore_replaceables'}) => <String, dynamic>{
  'type': 'minecraft:ore',
  'config': <String, dynamic>{
    'size': size,
    'discard_chance_on_air_exposure': 0.0,
    'targets': <Json>[
      <String, dynamic>{
        'target': <String, dynamic>{'predicate_type': 'minecraft:tag_match', 'tag': tag},
        'state': <String, dynamic>{'Name': block},
      },
    ],
  },
};

Json placedJson(Object feature, {int count = 10, int low = -40, int high = 60}) => <String, dynamic>{
  'feature': feature,
  'placement': <Json>[
    <String, dynamic>{'type': 'minecraft:count', 'count': count},
    <String, dynamic>{'type': 'minecraft:in_square'},
    <String, dynamic>{
      'type': 'minecraft:height_range',
      'height': <String, dynamic>{
        'type': 'minecraft:uniform',
        'min_inclusive': <String, dynamic>{'absolute': low},
        'max_inclusive': <String, dynamic>{'absolute': high},
      },
    },
    <String, dynamic>{'type': 'minecraft:biome'},
  ],
};

const Json stoneTag = <String, dynamic>{
  'values': <String>['minecraft:stone', 'minecraft:granite'],
};
