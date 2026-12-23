import 'dart:typed_data';

import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/bundle_io.dart';
import 'package:iris_studio/cave_dressing.dart';
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/iris_engine.dart';
import 'package:iris_studio/materials.dart' show inlineStates;
import 'package:iris_studio/noise.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/region.dart';
import 'package:test/test.dart';


const int _size = 16;

/// A room in a block of rock: open from [low] to [high] on every axis.
CaveSpace _room({int low = 4, int high = 11, int floor = 4, int roof = 11, bool Function(int x, int y, int z)? rock}) {
  final Uint8List cells = Uint8List(_size * _size * _size);
  final Uint16List labels = Uint16List(cells.length);
  final CaveSpace space = CaveSpace(_size, _size, _size, cells, labels, <String>['', 'den', 'post']);
  for (int y = floor; y <= roof; y++) {
    for (int z = low; z <= high; z++) {
      for (int x = low; x <= high; x++) {
        final int at = space.at(x, y, z);
        if (rock?.call(x, y, z) ?? false) continue;
        cells[at] = 1;
        labels[at] = 1;
      }
    }
  }
  return space;
}

Json _blocks(List<String> keys, [Json extra = const <String, dynamic>{}]) => <String, dynamic>{
      'palette': <Json>[for (final String key in keys) <String, dynamic>{'block': key}],
      ...extra,
    };

void main() {
  final Pack blank = (Creation(Foundation.blank)
        ..key = 'hills'
        ..name = 'Hills')
      .build();

  final NoiseAtlas noise = NoiseAtlas(repositoryBundle('..', 'iris/noise'));

  CaveDressing dress(Json biome, {CaveSpace? space, Json post = const <String, dynamic>{}, Json? expression}) {
    final Pack source = expression == null ? blank : blank.write('expressions/strata.json', expression);
    final Pack pack = source.write('biomes/den.json', <String, dynamic>{'name': 'Den', ...biome}).write(
        'biomes/post.json', <String, dynamic>{'name': 'Post', ...post});
    return CaveDressing(pack, <String, dynamic>{'rockPalette': _blocks(<String>['minecraft:deepslate'])}, space ?? _room(), 5,
        noise: noise);
  }

  String name(String key) => key.split('[').first;

  test('paint reaches as deep as in Iris, and only from open cells', () {
    final CaveDressing room = dress(<String, dynamic>{
      'wall': _blocks(<String>['minecraft:blue_ice']),
      'layers': <Json>[
        _blocks(<String>['minecraft:snow_block']),
        _blocks(<String>['minecraft:packed_ice'], <String, dynamic>{'minHeight': 9, 'maxHeight': 9}),
      ],
      'caveCeilingLayers': <Json>[_blocks(<String>['minecraft:calcite'])],
    });
    expect(room.block(7, 3, 7), 'minecraft:snow_block');
    expect(room.block(7, 2, 7), 'minecraft:packed_ice');
    expect(room.block(7, 4 - IrisCarveModifier.CAVE_LAYERS, 7), 'minecraft:packed_ice');
    expect(room.block(7, 3 - IrisCarveModifier.CAVE_LAYERS, 7), 'minecraft:deepslate');
    expect(room.block(7, 12, 7), 'minecraft:calcite');
    expect(room.block(7, 13, 7), 'minecraft:deepslate');
    expect(room.block(3, 7, 7), 'minecraft:blue_ice');
    expect(room.block(2, 7, 7), 'minecraft:deepslate');
    expect(room.block(7, 7, 7), 'minecraft:air');
  });

  test('a palette follows its noise in patches, and one without a pattern does not', () {
    double alike(Json style) {
      final CaveDressing room = dress(<String, dynamic>{
        'layers': <Json>[_blocks(<String>['minecraft:tuff', 'minecraft:calcite'], <String, dynamic>{'style': style})],
      });
      int same = 0, all = 0;
      for (int z = 4; z <= 11; z++) {
        for (int x = 4; x < 11; x++, all++) {
          if (room.block(x, 3, z) == room.block(x + 1, 3, z)) same++;
        }
      }
      return same / all;
    }

    expect(alike(<String, dynamic>{'style': 'SIMPLEX'}), greaterThan(.8));
    expect(alike(<String, dynamic>{'style': 'STATIC'}), lessThan(.7));
  });

  test('an expression that reads the height lays strata', () {
    final CaveDressing room = dress(<String, dynamic>{
      'wall': <String, dynamic>{
        ..._blocks(<String>['minecraft:tuff', 'minecraft:calcite']),
        'zoom': 1,
        'style': <String, dynamic>{'expression': 'strata'},
      },
    }, expression: <String, dynamic>{'expression': '(y / 4) - floor(y / 4)'});
    final List<String> strata = <String>[for (int y = 4; y <= 11; y++) room.block(3, y, 7)];
    expect(strata.toSet(), hasLength(2));
    expect(strata.sublist(0, 4), strata.sublist(4));
    for (int y = 4; y <= 11; y++) {
      expect(room.block(12, y, 5), strata[y - 4]);
    }
  });

  test('growth with a noise style stands in patches', () {
    Set<(int, int)> grown(String style) {
      final CaveDressing room = dress(<String, dynamic>{
        'decorators': <Json>[
          _blocks(<String>['minecraft:short_grass'], <String, dynamic>{'chance': .5, 'style': <String, dynamic>{'style': style}}),
        ],
      });
      return <(int, int)>{
        for (int z = 4; z <= 11; z++)
          for (int x = 4; x <= 11; x++)
            if (room.block(x, 4, z) != 'minecraft:air') (x, z),
      };
    }

    double joined(Set<(int, int)> plants) => plants.isEmpty
        ? 0
        : plants.where(((int, int) at) => plants.contains((at.$1 + 1, at.$2)) || plants.contains((at.$1 - 1, at.$2))).length / plants.length;
    expect(joined(grown('SIMPLEX')), greaterThanOrEqualTo(joined(grown('STATIC'))));
  });

  test('a pillar takes the skin of the open cells around it', () {
    final CaveSpace space = _room(rock: (int x, int y, int z) => x == 7 && z == 7);
    for (int y = 4; y <= 11; y++) {
      space.cells[space.at(7, y, 7)] = 2;
      for (final (int x, int z) in const <(int, int)>[(6, 7), (8, 7), (7, 6), (7, 8)]) {
        space.labels[space.at(x, y, z)] = 2;
      }
    }
    final CaveDressing room = dress(<String, dynamic>{'wall': _blocks(<String>['minecraft:blue_ice'])},
        space: space, post: <String, dynamic>{
          'wall': _blocks(<String>['minecraft:basalt']),
          'layers': <Json>[_blocks(<String>['minecraft:magma_block'])],
        });
    expect(room.block(7, 7, 7), 'minecraft:basalt');
    expect(room.block(6, 3, 7), 'minecraft:magma_block');
    expect(room.block(3, 7, 7), 'minecraft:blue_ice');
  });

  test('wall growth faces away from its wall and stays in its band', () {
    final CaveDressing room = dress(<String, dynamic>{
      'decorators': <Json>[
        _blocks(<String>['minecraft:ice_crystal'], <String, dynamic>{
          'partOf': 'WALL', 'chance': 1, 'wallBand': <String, dynamic>{'from': .5, 'floorGap': 5, 'ceilingGap': 1},
        }),
      ],
    });
    expect(room.block(4, 9, 7), 'minecraft:ice_crystal[facing=east]');
    expect(room.block(11, 9, 7), 'minecraft:ice_crystal[facing=west]');
    expect(room.block(7, 9, 4), 'minecraft:ice_crystal[facing=south]');
    expect(room.block(7, 9, 11), 'minecraft:ice_crystal[facing=north]');
    expect(room.block(4, 8, 7), 'minecraft:air');
    expect(room.block(4, 11, 7), 'minecraft:air');
    expect(room.block(7, 9, 7), 'minecraft:air');
  });

  test('vines hold every wall they touch and hang down in one piece', () {
    final CaveDressing room = dress(<String, dynamic>{
      'decorators': <Json>[
        _blocks(<String>['minecraft:vine'], <String, dynamic>{'partOf': 'WALL', 'chance': 1, 'stackMin': 3, 'stackMax': 3}),
      ],
    });
    final Map<String, String> corner = inlineStates(room.block(4, 9, 4));
    expect(name(room.block(4, 9, 4)), 'minecraft:vine');
    expect(corner['west'], 'true');
    expect(corner['north'], 'true');
    expect(corner['east'], 'false');
  });

  test('headroom keeps growth out of low and high rooms', () {
    for (final (int roof, bool grows) in const <(int, bool)>[(5, false), (9, true), (12, false)]) {
      final CaveDressing room = dress(<String, dynamic>{
        'decorators': <Json>[
          _blocks(<String>['minecraft:short_grass'], <String, dynamic>{'chance': 1, 'headroom': <String, dynamic>{'min': 4, 'max': 7}}),
        ],
      }, space: _room(roof: roof));
      expect(room.block(7, 4, 7) == 'minecraft:short_grass', grows, reason: 'roof $roof');
    }
  });

  test('spikes, plants and stems are drawn in their pieces', () {
    CaveDressing grown(String part, String block, int stack) => dress(<String, dynamic>{
          'decorators': <Json>[
            _blocks(<String>[block], <String, dynamic>{'partOf': part, 'chance': 1, 'stackMin': stack, 'stackMax': stack}),
          ],
        });
    final CaveDressing icicles = grown('CEILING', 'minecraft:icicle', 4);
    expect(<String?>[for (int y = 11; y > 7; y--) inlineStates(icicles.block(7, y, 7))['thickness']], <String>['base', 'middle', 'frustum', 'tip']);
    expect(inlineStates(icicles.block(7, 8, 7))['vertical_direction'], 'down');
    final CaveDressing spikes = grown('NONE', 'minecraft:sulfur_spike', 1);
    expect(inlineStates(spikes.block(7, 4, 7)), containsPair('thickness', 'tip'));
    expect(inlineStates(spikes.block(7, 4, 7)), containsPair('vertical_direction', 'up'));
    final CaveDressing vines = grown('CEILING', 'minecraft:weeping_vines', 3);
    expect(<String>[for (int y = 11; y > 8; y--) name(vines.block(7, y, 7))],
        <String>['minecraft:weeping_vines_plant', 'minecraft:weeping_vines_plant', 'minecraft:weeping_vines']);
    final CaveDressing ferns = grown('NONE', 'minecraft:large_fern', 1);
    expect(inlineStates(ferns.block(7, 4, 7))['half'], 'lower');
    expect(inlineStates(ferns.block(7, 5, 7))['half'], 'upper');
  });

  test('an edit moves nothing that it does not change', () {
    Json biome(double chance) => <String, dynamic>{
          'layers': <Json>[_blocks(<String>['minecraft:stone', 'minecraft:andesite', 'minecraft:tuff'])],
          'decorators': <Json>[_blocks(<String>['minecraft:short_grass'], <String, dynamic>{'chance': chance})],
        };
    final CaveDressing few = dress(biome(.2)), many = dress(biome(.6));
    int more = 0;
    for (int x = 4; x < 12; x++) {
      for (int z = 4; z < 12; z++) {
        expect(many.block(x, 3, z), few.block(x, 3, z));
        if (few.block(x, 4, z) != 'minecraft:air') expect(many.block(x, 4, z), few.block(x, 4, z));
        if (many.block(x, 4, z) != few.block(x, 4, z)) more++;
      }
    }
    expect(more, greaterThan(8));
  });

  test('the volume holds the same blocks', () {
    final CaveDressing room = dress(<String, dynamic>{'wall': _blocks(<String>['minecraft:blue_ice'])});
    final RegionVolume volume = room.volume;
    expect(volume.block(3, 7, 7), room.block(3, 7, 7));
    expect(volume.block(7, 7, 7), 'minecraft:air');
    expect(volume.limits.y, (0, _size - 1));
  });
}
