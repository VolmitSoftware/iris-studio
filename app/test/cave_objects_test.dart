import 'dart:math' as math;
import 'dart:typed_data';

import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/cave_dressing.dart';
import 'package:iris_studio/cave_scene.dart';
import 'package:iris_studio/caves.dart' show CaveCell;
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/iob.dart';
import 'package:iris_studio/iris_engine.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/pack_noise.dart';
import 'package:iris_studio/preview.dart' show Voxel;
import 'package:test/test.dart';

import 'smooth_iris.dart';

const int _size = 32, _floor = 6, _roof = 23;

/// A room as wide as four chunks, with [rock] left standing in it.
CaveSpace _room({int roof = _roof, bool Function(int x, int y, int z)? rock}) {
  final Uint8List cells = Uint8List(_size * _size * _size);
  final CaveSpace space = CaveSpace(_size, _size, _size, cells, Uint16List(cells.length), <String>['']);
  for (int y = _floor; y <= roof; y++) {
    for (int z = 0; z < _size; z++) {
      for (int x = 0; x < _size; x++) {
        if (!(rock?.call(x, y, z) ?? false)) cells[space.at(x, y, z)] = 1;
      }
    }
  }
  return space;
}

Uint8List _object(int width, int height, int depth, String? Function(int x, int y, int z) block) => encodeFixedObject(width, height, depth, <Voxel>[
      for (int y = 0; y < height; y++)
        for (int z = 0; z < depth; z++)
          for (int x = 0; x < width; x++)
            if (block(x, y, z) case final String key) (x: x - width ~/ 2, y: y - height ~/ 2, z: z - depth ~/ 2, block: 'minecraft:$key'),
    ]);

Json _row(String name, [Json extra = const <String, dynamic>{}]) => <String, dynamic>{
      'place': <String>[name],
      'chance': 1,
      'density': 1,
      'carvingSupport': 'CARVING_ONLY',
      ...extra,
    };

typedef _Cell = (int, int, int);

void main() {
  final PackNoise noise = smoothNoise();
  final Pack blank = (Creation(Foundation.blank)
        ..key = 'hills'
        ..name = 'Hills')
      .build();
  // A trunk of basalt under a cap of tuff, and a boulder.
  final Pack stocked = blank
      .write(blank.dimension, <String, dynamic>{
        ...blank.read(blank.dimension),
        'hydrology': <String, dynamic>{
          'enabled': true,
          'density': 1,
          'fluids': <Json>[
            <String, dynamic>{
              'name': 'water',
              'palette': <String, dynamic>{'palette': <Json>[<String, dynamic>{'block': 'minecraft:water'}]},
            },
          ],
        },
      })
      .write('objects/post.iob', _object(1, 6, 1, (int x, int y, int z) => y == 5 ? 'tuff' : 'basalt'))
      .write('objects/table.iob', _object(5, 3, 5, (int x, int y, int z) => y == 0 ? 'packed_ice' : 'blue_ice'))
      .write('objects/cube.iob', _object(4, 4, 4, (int x, int y, int z) => 'calcite'));

  CaveDressing dress({List<Json> recipes = const <Json>[], List<Json> objects = const <Json>[], List<Json> regional = const <Json>[],
      Json extra = const <String, dynamic>{}, CaveSpace? space, int seed = 5, bool staged = false, bool pooled = false, Pack? source}) {
    final Pack pack = (source ?? stocked).write('biomes/den.json', <String, dynamic>{
      'name': 'Den',
      'layers': <Json>[],
      'proceduralObjects': <String, dynamic>{'recipes': recipes},
      'objects': objects,
      ...extra,
    }).write('regions/deep.json', <String, dynamic>{'name': 'Deep', 'objects': regional});
    return CaveDressing(pack, pack.read(pack.dimension), space ?? _room(), seed, noise, biomeAt: (int x, int z) => 'den', regionAt: (int x, int z) => 'deep', flood: pooled ? null : (_) {}, objects: CaveObjects(pack, const <String>['biomes/den.json', 'biomes/family.json', 'regions/deep.json'], staged: staged));
  }

  List<_Cell> where(CaveDressing cave, String block) => <_Cell>[
        for (int y = 0; y < _size; y++)
          for (int z = 0; z < _size; z++)
            for (int x = 0; x < _size; x++)
              if (cave.block(x, y, z).split('[').first == 'minecraft:$block') (x, y, z),
      ];
  Set<int> heights(Iterable<_Cell> cells) => <int>{for (final (int _, int y, int _) in cells) y};

  test('a standing recipe has its foot on the floor and a hanging one its foot at the ceiling', () {
    final CaveDressing standing = dress(recipes: <Json>[_row('post')]);
    expect(where(standing, 'tuff'), hasLength(4), reason: 'one in every chunk');
    expect(heights(where(standing, 'tuff')), <int>{_floor + 5});
    expect(heights(where(standing, 'basalt')), <int>{for (int i = 0; i < 5; i++) _floor + i});
    final CaveDressing hanging = dress(recipes: <Json>[_row('post', <String, dynamic>{'mode': 'CEILING_HANG'})]);
    expect(where(hanging, 'tuff'), hasLength(4));
    expect(heights(where(hanging, 'tuff')), <int>{_roof - 5});
    expect(heights(where(hanging, 'basalt')), <int>{for (int i = 0; i < 5; i++) _roof - i});
  });

  test('chance, density, headroom and the vertical offset are those of the row', () {
    int posts(Json extra) => where(dress(recipes: <Json>[_row('post', extra)]), 'tuff').length;
    expect(posts(<String, dynamic>{'chance': 0}), 0);
    expect(posts(<String, dynamic>{'density': 4}), greaterThan(8));
    expect(posts(<String, dynamic>{'headroom': <String, dynamic>{'min': _roof - _floor + 1}}), 4);
    expect(posts(<String, dynamic>{'headroom': <String, dynamic>{'min': _roof - _floor + 2}}), 0);
    expect(posts(<String, dynamic>{'headroom': <String, dynamic>{'max': _roof - _floor}}), 0);
    final CaveDressing sunk = dress(recipes: <Json>[_row('post', <String, dynamic>{'translate': <String, dynamic>{'y': -2}, 'mode': 'ORGANIC_STILT'})]);
    expect(heights(where(sunk, 'tuff')), <int>{_floor + 3});
    expect(posts(<String, dynamic>{'carvingSupport': 'SURFACE_ONLY'}), 0);
  });

  test('the same seed gives the same picture and an edit moves only its own row', () {
    final List<Json> rows = <Json>[_row('post', <String, dynamic>{'chance': .6}), _row('cube', <String, dynamic>{'chance': .6})];
    final CaveDressing first = dress(recipes: rows);
    expect(dress(recipes: rows).blocks, first.blocks);
    expect(dress(recipes: rows, seed: 6).blocks, isNot(first.blocks));
    expect(where(dress(recipes: <Json>[rows.first]), 'tuff'), where(first, 'tuff'));
    expect(where(dress(recipes: <Json>[_row('table', <String, dynamic>{'chance': 0}), ...rows]), 'tuff'), where(first, 'tuff'));
  });

  test('an organic foot is filled down to the rock as far as the row and Iris reach', () {
    // A step of four blocks runs through the room.
    bool step(int x, int y, int z) => y < _floor + 4 && x % 8 < 4;
    CaveDressing table(int scan) => dress(
        space: _room(rock: step),
        recipes: <Json>[
          _row('table', <String, dynamic>{
            'mode': 'ORGANIC_STILT',
            'density': 3,
            'stiltSettings': <String, dynamic>{'organicMaxScan': scan, 'organicJitter': 0, 'organicScratch': 0},
          }),
        ]);
    int floating(CaveDressing cave) => where(cave, 'packed_ice').where((_Cell cell) => cave.block(cell.$1, cell.$2 - 1, cell.$3) == 'minecraft:air').length;
    final CaveDressing deep = table(8);
    expect(where(deep, 'blue_ice'), isNotEmpty);
    expect(where(deep, 'packed_ice').length, greaterThan(where(deep, 'blue_ice').length / 2));
    expect(floating(deep), 0);
    expect(floating(table(2)), isPositive);
  });

  test('objects never poke through a ceiling', () {
    expect(where(dress(space: _room(roof: _floor + 4), recipes: <Json>[_row('post')]), 'tuff'), isEmpty);
    expect(where(dress(space: _room(roof: _floor + 5), recipes: <Json>[_row('post')]), 'tuff'), hasLength(4));
  });

  test('objects stand in the water of a cave but never in that of a pool', () {
    CaveSpace flooded() {
      final CaveSpace space = _room();
      space.cells.fillRange(space.at(0, _floor, 0), space.at(0, _floor + 2, 0), CaveCell.water.index);
      return space;
    }

    int lowest(CaveDressing cave) => heights(where(cave, 'basalt')).reduce(math.min);
    expect(lowest(dress(space: flooded(), recipes: <Json>[_row('post')])), _floor);
    bool walls(int x, int y, int z) => x < 2 || z < 2 || x >= _size - 2 || z >= _size - 2;
    CaveDressing pooled(List<Json> recipes) => dress(pooled: true, space: _room(rock: walls), recipes: recipes, extra: <String, dynamic>{
          'hydrologyPolicy': <String, dynamic>{
            'fluid': 'water',
            'cavePools': <String, dynamic>{'density': 8, 'cut': 1, 'minArea': 10, 'radius': <int>[4, 6]},
          },
        });
    final List<_Cell> water = where(pooled(const <Json>[]), 'water');
    final CaveDressing wooded = pooled(<Json>[_row('post', <String, dynamic>{'density': 9})]);
    expect(water, isNotEmpty);
    expect(where(wooded, 'tuff'), isNotEmpty);
    expect(where(wooded, 'water'), water);
  });

  test('an object is placed by its middle unless it stands on its bottom', () {
    int lowest(Json extra) => heights(where(dress(objects: <Json>[_row('cube', extra)]), 'calcite')).reduce(math.min);
    expect(lowest(const <String, dynamic>{}), lessThan(_floor));
    expect(lowest(<String, dynamic>{'bottom': true}), inInclusiveRange(_floor, _floor + MantleObjectComponent.ANCHOR_REACH - 1));
    final CaveDressing small = dress(objects: <Json>[_row('cube', <String, dynamic>{'bottom': true, 'scale': <String, dynamic>{'size': .5}})]);
    expect(where(small, 'calcite'), isNotEmpty);
    expect(where(small, 'calcite').length % 8, 0);
    expect(where(small, 'calcite').length, lessThanOrEqualTo(32));
    expect(where(dress(regional: <Json>[_row('cube')]), 'calcite'), isNotEmpty);
    expect(where(dress(objects: <Json>[_row('cube', <String, dynamic>{'carvingSupport': 'ANYWHERE'})]), 'calcite'), isNotEmpty);
    expect(where(dress(recipes: <Json>[_row('cube', <String, dynamic>{'carvingSupport': 'ANYWHERE'})]), 'calcite'), isNotEmpty);
    expect(where(dress(recipes: <Json>[_row('cube', <String, dynamic>{'carvingSupport': 'SURFACE_ONLY'})]), 'calcite'), isEmpty);
  });

  test('the noise of a cave decides where objects are anchored by default', () {
    final Json noise = <String, dynamic>{'enabled': true, 'defaultObjectAnchor': 'CEILING', 'defaultObjectPlaceMode': 'CEILING_HANG'};
    final Pack named = stocked.write('caves/upper.json', <String, dynamic>{'noise': noise});
    for (final Json extra in <Json>[<String, dynamic>{'caves': <String>['upper']}, <String, dynamic>{'caveProfile': noise}]) {
      final CaveDressing cave = dress(source: named, recipes: <Json>[_row('post')], extra: extra);
      expect(heights(where(cave, 'tuff')), <int>{_roof - 5});
    }
  });

  test('a biome that only noise paints with places its objects in that noise', () {
    final CaveSpace room = _room(rock: (int x, int y, int z) => y > 12 && y < 16);
    final CaveSpace painted = CaveSpace(_size, _size, _size, room.cells, Uint16List(room.cells.length), <String>['', 'family']);
    painted.labels.fillRange(painted.at(0, 16, 0), painted.labels.length, 1);
    final Pack source = stocked.write('biomes/family.json', <String, dynamic>{
      'name': 'Family',
      'objects': <Json>[_row('cube', <String, dynamic>{'bottom': true, 'density': 4})],
    });
    final CaveDressing cave = dress(source: source, space: painted, recipes: <Json>[_row('post')]);
    expect(heights(where(cave, 'tuff')), <int>{_floor + 5});
    expect(heights(where(cave, 'calcite')).reduce(math.min), greaterThanOrEqualTo(16));
  });

  test('a grown recipe stands on its anchor, or has its middle there where no floor is asked for', () {
    final Pack grown = stocked.write('procedural/stub.json', <String, dynamic>{
      'variants': 1,
      'materials': <Json>[<String, dynamic>{'role': 'wood', 'block': 'minecraft:calcite'}],
      'parts': <Json>[
        <String, dynamic>{
          'role': 'wood',
          'stem': <String, dynamic>{'length': 3, 'radius': .4},
        },
      ],
    });
    Set<int> layers(Json extra) => heights(where(
        dress(source: grown, space: _room(roof: _floor + 2), recipes: <Json>[_row('procedural/stub', <String, dynamic>{'density': 9, ...extra})]),
        'calcite'));
    final Set<int> standing = <int>{for (int i = 0; i < 3; i++) _floor + i};
    expect(layers(const <String, dynamic>{}), standing);
    expect(layers(const <String, dynamic>{'caveAnchorMode': 'ANY'}), standing);
    expect(layers(const <String, dynamic>{'caveAnchorMode': 'ANY', 'bottom': true}), isEmpty);
  });

  test('decorators leave the objects alone', () {
    final CaveDressing cave = dress(recipes: <Json>[_row('table')], extra: <String, dynamic>{
      'decorators': <Json>[
        <String, dynamic>{
          'chance': 1,
          'palette': <Json>[<String, dynamic>{'block': 'minecraft:poppy'}],
        },
      ],
    });
    final int tables = where(cave, 'blue_ice').length ~/ 2;
    expect(tables, isPositive);
    expect(where(cave, 'poppy'), hasLength(_size * _size - 0 - tables));
  });

  test('a stage holds one of every row that has a chance and a place', () {
    int posts(Json extra, {bool staged = true}) => where(dress(recipes: <Json>[_row('post', extra)], staged: staged), 'tuff').length;
    expect(posts(<String, dynamic>{'chance': .0001}, staged: false), 0);
    expect(posts(<String, dynamic>{'chance': .0001}), 1);
    expect(posts(<String, dynamic>{'chance': 0}), 0);
    expect(posts(<String, dynamic>{'chance': .0001, 'headroom': <String, dynamic>{'min': 40}}), 0);
  });

  test('a room shows the recipes and objects of its biome', () async {
    final Pack pack = stocked.write('biomes/den.json', <String, dynamic>{
      'name': 'Den',
      'proceduralObjects': <String, dynamic>{
        'recipes': <Json>[_row('post', <String, dynamic>{'chance': .001, 'mode': 'CEILING_HANG'})],
      },
      'objects': <Json>[_row('cube', <String, dynamic>{'chance': .001})],
    });
    final CaveScene scene = (await CaveBuild.of(pack, noise, 7, null, () => true, home: (biome: 'den', region: ''))).dress();
    final Set<String> blocks = <String>{for (final int id in scene.blocks) scene.palette[id].split('[').first};
    expect(blocks, containsAll(<String>['minecraft:tuff', 'minecraft:basalt', 'minecraft:calcite']));
  });
}
