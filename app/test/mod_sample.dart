import 'dart:convert';
import 'dart:typed_data';

import 'package:iris_studio/mod_content.dart';
import 'package:iris_studio/pixels.dart';

/// A made-up mod with one of each kind of thing.
Uint8List plainPng(int color, {int width = 16, int height = 16}) =>
    (Pixels(width, height)..rgba.fillRange(0, width * height, color)).png();

Uint8List _json(Object value) => utf8.encode(jsonEncode(value));

const int copperRed = 0xff2040c0, tinGrey = 0xff909090, leafGrey = 0xffa0a0a0;

Map<String, Uint8List> sampleMedia() {
  final Uint8List strip = (Pixels(16, 48)
        ..rgba.fillRange(0, 256, 0xff00ff00)
        ..rgba.fillRange(256, 768, 0xff0000ff))
      .png();
  Map<String, dynamic> cube(String texture) => <String, dynamic>{
    'parent': 'minecraft:block/cube_all',
    'textures': <String, dynamic>{'all': texture},
  };
  return <String, Uint8List>{
    'assets/tinker/blockstates/tin_ore.json': _json(<String, dynamic>{
      'variants': <String, dynamic>{'': <String, dynamic>{'model': 'tinker:block/tin_ore'}},
    }),
    'assets/tinker/models/block/tin_ore.json': _json(cube('tinker:block/tin_ore')),
    'assets/tinker/textures/block/tin_ore.png': plainPng(copperRed, width: 32, height: 32),
    'assets/tinker/blockstates/tin_lamp.json': _json(<String, dynamic>{
      'variants': <String, dynamic>{
        'lit=true': <String, dynamic>{'model': 'tinker:block/tin_ore'},
        'lit=false': <String, dynamic>{'model': 'tinker:block/tin_lamp'},
      },
    }),
    'assets/tinker/models/block/tin_lamp.json': _json(cube('tinker:block/tin_lamp')),
    'assets/tinker/textures/block/tin_lamp.png': strip,
    'assets/tinker/blockstates/tin_leaves.json': _json(<String, dynamic>{
      'variants': <String, dynamic>{'': <String, dynamic>{'model': 'tinker:block/tin_leaves'}},
    }),
    'assets/tinker/models/block/tin_leaves.json': _json(<String, dynamic>{
      'parent': 'block/leaves',
      'textures': <String, dynamic>{'all': 'tinker:block/tin_leaves'},
    }),
    'assets/tinker/textures/block/tin_leaves.png': plainPng(leafGrey),
    'assets/tinker/blockstates/tin_flower.json': _json(<String, dynamic>{
      'variants': <String, dynamic>{'': <String, dynamic>{'model': 'tinker:block/tin_flower'}},
    }),
    'assets/tinker/models/block/tin_flower.json': _json(<String, dynamic>{
      'parent': 'minecraft:block/cross',
      'textures': <String, dynamic>{
        'cross': <String, dynamic>{'sprite': 'tinker:block/tin_flower', 'force_translucent': true},
      },
    }),
    'assets/tinker/textures/block/tin_flower.png': plainPng(0xff00ffff),
    // The shape of this one is in the code of the mod.
    'assets/tinker/blockstates/tin_engine.json': _json(<String, dynamic>{
      'variants': <String, dynamic>{'': <String, dynamic>{'model': 'tinker:block/tin_engine'}},
    }),
    'assets/tinker/models/block/tin_engine.json': _json(<String, dynamic>{'loader': 'neoforge:obj'}),
    'assets/tinker/blockstates/broken.json': utf8.encode('{"variants":'),
    'assets/tinker/items/tin_ingot.json': _json(<String, dynamic>{
      'model': <String, dynamic>{'type': 'minecraft:model', 'model': 'tinker:item/tin_ingot'},
    }),
    'assets/tinker/models/item/tin_ingot.json': _json(<String, dynamic>{
      'parent': 'minecraft:item/generated',
      'textures': <String, dynamic>{'layer0': 'tinker:item/tin_ingot'},
    }),
    'assets/tinker/textures/item/tin_ingot.png': plainPng(0xffff8000),
    // As it was before 1.21.4.
    'assets/tinker/models/item/tin_ore.json': _json(<String, dynamic>{'parent': 'tinker:block/tin_ore'}),
  };
}

const ModContent sampleMod = ModContent(
  id: 'tinker',
  name: 'Tinker',
  version: '1.4.0',
  source: ModSource.jar,
  blocks: <String, Map<String, List<String>>>{
    'tinker:tin_ore': <String, List<String>>{},
    'tinker:tin_lamp': <String, List<String>>{'lit': <String>['false', 'true']},
    'tinker:tin_leaves': <String, List<String>>{},
    'tinker:tin_flower': <String, List<String>>{},
    'tinker:tin_engine': <String, List<String>>{},
  },
  items: <String>['tinker:tin_ingot', 'tinker:tin_ore'],
  entities: <String>['tinker:tin_golem'],
  titles: <String, String>{
    'tinker:tin_ore': 'Tin Ore',
    'tinker:tin_lamp': 'Tin Lamp',
    'tinker:tin_ingot': 'Tin Ingot',
    'tinker:tin_golem': 'Tin Golem',
    'tinker:tin_hills': 'Tin Hills',
  },
  land: ModLand(
    biomes: <String, ModBiome>{
      'tinker:tin_hills': ModBiome(
        key: 'tinker:tin_hills',
        temperature: .5,
        downfall: .4,
        precipitation: true,
        tags: <String>{'minecraft:is_overworld', 'minecraft:is_hill'},
        features: <List<String>>[<String>['tinker:tin_ore']],
        definition: <String, dynamic>{},
      ),
    },
    features: <String, ModFeature>{
      'tinker:tin_ore': ModFeature(
        key: 'tinker:tin_ore',
        type: 'minecraft:ore',
        config: <String, dynamic>{},
        placement: <Map<String, dynamic>>[],
        kind: ModFeatureKind.ore,
        biomes: <String>['tinker:tin_hills'],
        blocks: <String>['tinker:tin_ore'],
      ),
      'tinker:tin_bloom': ModFeature(
        key: 'tinker:tin_bloom',
        type: 'minecraft:simple_block',
        config: <String, dynamic>{},
        placement: <Map<String, dynamic>>[],
        kind: ModFeatureKind.plant,
        biomes: <String>[],
        blocks: <String>['tinker:tin_flower'],
      ),
      'tinker:tin_blob': ModFeature(
        key: 'tinker:tin_blob',
        type: 'tinker:blob',
        config: <String, dynamic>{},
        placement: <Map<String, dynamic>>[],
        kind: ModFeatureKind.other,
        biomes: <String>[],
        blocks: <String>[],
      ),
    },
    structures: <String, ModStructure>{
      'tinker:tin_mine': ModStructure('tinker:tin_mine', 'minecraft:jigsaw', <String>['tinker:tin_hills'], <String, dynamic>{'type': 'minecraft:jigsaw'}),
    },
    blockTags: <String, List<String>>{},
  ),
);
