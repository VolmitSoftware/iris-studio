import 'dart:math' as math;
import 'dart:typed_data';

import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/cave_dressing.dart';
import 'package:iris_studio/cave_pools.dart';
import 'package:iris_studio/cave_styles.dart';
import 'package:iris_studio/cave_water_style.dart';
import 'package:iris_studio/caves.dart' show CaveCell;
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/iris_engine.dart';
import 'package:iris_studio/iris_values.dart';
import 'package:iris_studio/materials.dart' show inlineStates;
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/pack_noise.dart';
import 'package:test/test.dart';

import 'smooth_iris.dart';

const int _size = 48;

/// A hall whose floor block at each place lies at [floor].
CaveSpace _hall(int Function(int x, int z) floor) {
  final Uint8List cells = Uint8List(_size * _size * _size);
  final CaveSpace space = CaveSpace(_size, _size, _size, cells, Uint16List(cells.length), <String>['', 'den']);
  for (int z = 2; z < _size - 2; z++) {
    for (int x = 2; x < _size - 2; x++) {
      for (int y = floor(x, z) + 1; y < _size - 4; y++) {
        cells[space.at(x, y, z)] = CaveCell.open.index;
        space.labels[space.at(x, y, z)] = 1;
      }
    }
  }
  return space;
}

Json _blocks(String key) => <String, dynamic>{
      'palette': <Json>[
        <String, dynamic>{'block': 'minecraft:$key'},
      ],
    };

Json _plant(String part, String block, [Json extra = const <String, dynamic>{}]) =>
    <String, dynamic>{'partOf': part, 'chance': 1, ..._blocks(block), ...extra};

void main() {
  final PackNoise noise = smoothNoise();
  final Pack blank = (Creation(Foundation.blank)
        ..key = 'hills'
        ..name = 'Hills')
      .build();
  final Json dimension = <String, dynamic>{
    ...blank.read('dimensions/hills.json'),
    'hydrology': <String, dynamic>{
      'enabled': true,
      'density': 1,
      'fluids': <Json>[
        <String, dynamic>{'name': 'water', ..._fluid('water')},
        <String, dynamic>{'name': 'lava', ..._fluid('lava')},
      ],
    },
  };
  Pack pack({Json den = const <String, dynamic>{}, Json region = const <String, dynamic>{}, Json world = const <String, dynamic>{}}) => blank
      .write('dimensions/hills.json', <String, dynamic>{...dimension, 'hydrologyPolicy': world})
      .write('regions/deep.json', <String, dynamic>{'hydrologyPolicy': region})
      .write('biomes/den.json', <String, dynamic>{
        'wall': _blocks('moss_block'),
        'layers': <Json>[_blocks('stone')],
        'hydrologyPolicy': den,
      });
  CaveDressing flooded(CaveSpace space, Json policy, void Function(CaveWaterworks works) flood) {
    final Pack source = pack(den: policy);
    return CaveDressing(source, source.read('dimensions/hills.json'), space, 7, noise, regionAt: (int x, int z) => 'deep', flood: flood);
  }

  CaveDressing pool(CaveSpace space, Json pools, {int x = 24, int y = 12, int z = 24}) =>
      flooded(space, <String, dynamic>{'cavePools': pools}, (CaveWaterworks works) => works.pool(x, y, z, works.styleAt(x, y, z)!.pools!));

  Iterable<(int, int, int)> found(CaveDressing cave, String block) sync* {
    for (int y = 0; y < _size; y++) {
      for (int z = 0; z < _size; z++) {
        for (int x = 0; x < _size; x++) {
          if (cave.block(x, y, z).split('[').first == 'minecraft:$block') yield (x, y, z);
        }
      }
    }
  }

  test('pool values are inherited one by one and crevasses whole', () {
    final Pack source = pack(
      den: <String, dynamic>{
        'cavePools': <String, dynamic>{'cut': 2},
      },
      region: <String, dynamic>{
        'cavePools': <String, dynamic>{'cut': 4, 'steps': 3},
        'crevasses': <String, dynamic>{'chance': .5},
      },
      world: <String, dynamic>{
        'cavePools': <String, dynamic>{'rimWidth': 5},
        'crevasses': <String, dynamic>{'chance': 1, 'lidCover': .1},
      },
    );
    final CaveWaterScopes scopes = CaveWaterScopes(source, <String>['biomes/den.json', 'regions/deep.json', 'dimensions/hills.json']);
    expect(scopes.pool('cut'), (2, 'biomes/den.json'));
    expect(scopes.pool('steps'), (3, 'regions/deep.json'));
    expect(scopes.pool('rimWidth'), (5, 'dimensions/hills.json'));
    expect(scopes.pool('bed'), isNull);
    expect(scopes.crevasses!.$2, 'regions/deep.json');
    final CaveDressing cave = CaveDressing(source, dimension, _hall((int x, int z) => 11), 7, noise, flood: (_) {});
    final CavePoolStyle style = CavePoolStyle(cave.materials, scopes);
    expect((style.cut, style.steps, style.rimWidth), (2, 3, 5));
    expect((style.maxArea, style.crustCover), (IrisCavePools.maxArea, CavePoolUnset.crustCover));
    expect(CrevasseStyle(cave.materials, scopes.crevasses!.$1).lidCover, IrisCrevasses.lidCover);
  });

  test('without a cut only the dip in the floor fills', () {
    int floor(int x, int z) => 11 - (x > 18 && x < 30 && z > 18 && z < 30 ? 3 : 0);
    final CaveDressing cave = pool(_hall(floor), const <String, dynamic>{'freeboard': <int>[0, 0], 'maxDepth': 6, 'minArea': 1}, y: 9);
    final Set<(int, int, int)> water = found(cave, 'water').toSet();
    expect(water, hasLength(11 * 11 * 3));
    expect(water.every(((int, int, int) at) => at.$2 >= 9 && at.$2 <= 11), isTrue);
  });

  test('a cut pool has a bed under the water, a rim beside it and a crust on its share', () {
    final CaveDressing cave = pool(_hall((int x, int z) => 11), <String, dynamic>{
      'cut': 1, 'maxDepth': 4, 'maxArea': 300, 'minArea': 20, 'radius': <int>[14, 14],
      'bed': _blocks('clay'), 'rim': _blocks('mud'), 'rimWidth': 2, 'crust': _blocks('ice'), 'crustCover': .5,
    });
    final Set<(int, int, int)> water = found(cave, 'water').toSet(), ice = found(cave, 'ice').toSet();
    final Set<(int, int)> surface = <(int, int)>{
      for (final (int x, int y, int z) in <(int, int, int)>[...water, ...ice]) if (y == 11) (x, z),
    };
    expect(surface.length, inInclusiveRange(150, 300));
    expect(ice, hasLength(closeTo(surface.length / 2, 1)));
    expect(ice.every(((int, int, int) at) => at.$2 == 11), isTrue);
    expect(water.map(((int, int, int) at) => at.$2).toSet().length, greaterThan(2), reason: 'the bed slopes in');
    for (final (int x, int y, int z) in water) {
      if (y == 11) continue;
      for (final (int dx, int dy, int dz) in const <(int, int, int)>[(1, 0, 0), (-1, 0, 0), (0, 0, 1), (0, 0, -1), (0, -1, 0)]) {
        expect(cave.block(x + dx, y + dy, z + dz), anyOf('minecraft:water', 'minecraft:clay'));
      }
    }
    final Iterable<(int, int, int)> rim = found(cave, 'mud');
    expect(rim.every(((int, int, int) at) => at.$2 == 11 && !surface.contains((at.$1, at.$3))), isTrue);
    expect(rim.length, greaterThan(surface.length ~/ 5));
  });

  test('a flight of pools climbs the slope of the floor', () {
    final CaveDressing cave = pool(_hall((int x, int z) => 11 + x ~/ 7), const <String, dynamic>{
      'cut': 1, 'steps': 4, 'maxDepth': 2, 'minArea': 8, 'maxArea': 90, 'radius': <int>[18, 18],
    }, x: 10, y: 13);
    final Set<int> levels = <int>{
      for (final (int x, int y, int z) in found(cave, 'water')) if (cave.space.open(x, y + 1, z) && !cave.block(x, y + 1, z).contains('water')) y,
    };
    expect(levels, hasLength(greaterThan(2)));
  });

  test('plants grow from the bed, on open water and on the shore', () {
    final Json pools = <String, dynamic>{
      'cut': 1, 'maxDepth': 1, 'minArea': 20, 'maxArea': 120, 'radius': <int>[8, 8],
      'decorators': <Json>[
        _plant('SEA_SURFACE', 'lily_pad'),
        _plant('SHORE_LINE', 'fern'),
      ],
    };
    final CaveDressing cave = pool(_hall((int x, int z) => 11), pools);
    expect(found(cave, 'lily_pad').length, found(cave, 'water').length);
    expect(found(cave, 'fern'), isNotEmpty);
    expect(found(cave, 'fern').every(((int, int, int) at) => at.$2 == 12), isTrue);

    final CaveDressing leaves = pool(_hall((int x, int z) => 11), <String, dynamic>{
      ...pools,
      'decorators': <Json>[
        <String, dynamic>{
          'partOf': 'SEA_FLOOR',
          'chance': 1,
          'palette': <Json>[
            <String, dynamic>{'block': 'minecraft:small_dripleaf', 'data': <String, dynamic>{'half': 'lower', 'waterlogged': true}},
          ],
        },
      ],
    });
    final List<(int, int, int)> halves = found(leaves, 'small_dripleaf').toList();
    expect(halves, isNotEmpty);
    for (final (int x, int y, int z) in halves) {
      expect(inlineStates(leaves.block(x, y, z))['waterlogged'], '${y == 11}');
      expect(inlineStates(leaves.block(x, y, z))['half'], y == 11 ? 'lower' : 'upper');
    }
  });

  test('a crevasse opens under its lid, above its fill and between its walls', () {
    final Json policy = <String, dynamic>{
      'crevasses': <String, dynamic>{
        'chance': 1, 'length': <int>[24, 24], 'width': <int>[4, 4], 'depth': <int>[8, 8], 'forkChance': 0,
        'lid': _blocks('ice'), 'lidCover': 1, 'walls': _blocks('blue_ice'),
        'bottom': <String, dynamic>{'fill': _blocks('powder_snow'), 'depth': <int>[2, 2], 'floor': _blocks('clay')},
      },
    };
    late bool opened;
    final CaveDressing cave = flooded(_hall((int x, int z) => 20), policy,
        (CaveWaterworks works) => opened = works.crevasse(24, 20, 24, works.styleAt(24, 21, 24)!.crevasses!));
    expect(opened, isTrue);
    final Set<(int, int, int)> lid = found(cave, 'ice').toSet();
    expect(lid.length, greaterThan(40));
    expect(lid.every(((int, int, int) at) => at.$2 == 20), isTrue, reason: 'level with the floor');
    final Iterable<(int, int, int)> fill = found(cave, 'powder_snow');
    expect(fill, isNotEmpty);
    for (final (int _, int y, int _) in fill) {
      expect(y, lessThanOrEqualTo(20 - CaveCrevasses.OPEN_ABOVE_FILL));
    }
    final Set<(int, int, int)> open = <(int, int, int)>{
      for (final (int x, int y, int z) in found(cave, 'air')) if (y < 20) (x, y, z),
    };
    expect(open.length, greaterThan(100));
    for (final (int x, int y, int z) in open) {
      for (final (int dx, int dz) in const <(int, int)>[(1, 0), (-1, 0), (0, 1), (0, -1)]) {
        expect(cave.block(x + dx, y, z + dz), anyOf('minecraft:air', 'minecraft:blue_ice', 'minecraft:powder_snow', 'minecraft:clay'));
      }
    }
    expect(found(cave, 'clay'), isNotEmpty);
  });

  test('lidCover leaves open patches and water stands level at the bottom', () {
    final CaveDressing cave = flooded(_hall((int x, int z) => 20), <String, dynamic>{
      'crevasses': <String, dynamic>{
        'chance': 1, 'length': <int>[24, 24], 'width': <int>[4, 4], 'depth': <int>[8, 8], 'forkChance': 0,
        'lid': _blocks('ice'), 'lidCover': .5,
        'bottom': <String, dynamic>{'fluid': 'lava', 'depth': <int>[2, 2]},
      },
    }, (CaveWaterworks works) => works.crevasse(24, 20, 24, works.styleAt(24, 21, 24)!.crevasses!));
    final Set<int> levels = <int>{for (final (int _, int y, int _) in found(cave, 'lava')) y};
    expect(levels, hasLength(inInclusiveRange(1, 2)));
    final int open = found(cave, 'air').where(((int, int, int) at) => at.$2 == 20).length;
    expect(open, greaterThan(10));
    expect(cave.space.counts[CaveCell.lava.index], found(cave, 'lava').length);
  });

  test('a cave with its own biome keeps the fluid of the biome under it', () {
    final Pack source = pack(den: const <String, dynamic>{'fluid': 'lava'}).write('biomes/paint.json', <String, dynamic>{
      'hydrologyPolicy': <String, dynamic>{
        'fluid': 'water',
        'cavePools': <String, dynamic>{'cut': 2},
      },
    });
    final CaveWaterStyles water = CaveWaterStyles(CaveMaterials(source, CaveStyles(source, noise, const CaveRolls(1)), (_) => 0));
    expect(water.at('paint', 'deep').pools!.fluid, 'water');
    final CavePoolStyle painted = water.at('paint', 'deep', under: 'den').pools!;
    expect((painted.fluid, painted.cut), ('lava', 2));
  });

  test('a density of zero leaves the cave dry', () {
    final Pack source = pack(den: const <String, dynamic>{
      'cavePools': <String, dynamic>{'density': 0},
    });
    final CaveDressing cave = CaveDressing(source, dimension, _hall((int x, int z) => 11), 7, noise, regionAt: (int x, int z) => 'deep');
    expect(found(cave, 'water'), isEmpty);
    final Pack wet = pack(den: const <String, dynamic>{
      'cavePools': <String, dynamic>{'density': 8, 'cut': 1, 'minArea': 10, 'radius': <int>[6, 9]},
    });
    expect(found(CaveDressing(wet, dimension, _hall((int x, int z) => 11), 7, noise, regionAt: (int x, int z) => 'deep'), 'water'), isNotEmpty);
  });

  test('a site takes every floor of a place with its own pools and one floor elsewhere', () {
    // Four storeys, each with a bowl in every chunk.
    CaveSpace storeys() {
      final CaveSpace space = _hall((int x, int z) => _size);
      for (int z = 1; z < _size - 1; z++) {
        for (int x = 1; x < _size - 1; x++) {
          final int dx = x % 16 - 8, dz = z % 16 - 8, floor = math.min(4, (dx * dx + dz * dz) ~/ 12);
          for (int storey = 0; storey < 4; storey++) {
            for (int y = 2 + storey * 11 + floor; y < 11 + storey * 11; y++) {
              space.cells[space.at(x, y, z)] = CaveCell.open.index;
              space.labels[space.at(x, y, z)] = 1;
            }
          }
        }
      }
      return space;
    }

    Set<(int, int, int)> pools(Json base, Json own) {
      final Json hydrology = dimension['hydrology'] as Json;
      final Pack source = pack(den: own).write('dimensions/hills.json', <String, dynamic>{
        ...dimension,
        'hydrology': <String, dynamic>{
          ...hydrology,
          'underground': <String, dynamic>{'cavePools': base},
        },
      });
      final CaveDressing cave = CaveDressing(source, source.read('dimensions/hills.json'), storeys(), 7, noise, regionAt: (int x, int z) => 'deep');
      return <(int, int, int)>{for (final (int x, int y, int z) in found(cave, 'water')) (x ~/ 16, y ~/ 11, z ~/ 16)};
    }

    const Json one = <String, dynamic>{
      'density': 1,
      'streamChance': 0,
      'minArea': 1,
      'freeboard': <int>[0, 0],
    };
    // Two of the nine chunks may share a bowl on their border.
    expect(pools(const <String, dynamic>{...one, 'radius': 9}, const <String, dynamic>{}), hasLength(inInclusiveRange(1, 9)));
    final Set<(int, int, int)> every = pools(const <String, dynamic>{}, const <String, dynamic>{
      'cavePools': <String, dynamic>{...one, 'radius': <int>[9, 9]},
    });
    for (int storey = 0; storey < 4; storey++) {
      expect(every.where(((int, int, int) at) => at.$2 == storey), hasLength(greaterThan(5)), reason: 'storey $storey');
    }
  });

  test('nothing fills or cracks in a dimension without mantle water', () {
    const Json den = <String, dynamic>{
      'cavePools': <String, dynamic>{'density': 8, 'cut': 1, 'minArea': 10, 'radius': <int>[6, 9]},
      'crevasses': <String, dynamic>{'chance': 1},
    };
    for (final Json off in <Json>[
      <String, dynamic>{'useMantle': false},
      <String, dynamic>{'disabledComponents': <String>['RIVER_HYDROLOGY']},
      <String, dynamic>{'hydrology': <String, dynamic>{'enabled': false}},
    ]) {
      final Pack source = pack(den: den);
      final Pack dry = source.write('dimensions/hills.json', <String, dynamic>{...source.read('dimensions/hills.json'), ...off});
      final CaveWaterStyle style = CaveWaterStyles(CaveMaterials(dry, CaveStyles(dry, noise, const CaveRolls(1)), (_) => 0)).at('den', 'deep');
      expect((style.pools, style.crevasses), (null, null), reason: '$off');
    }
  });

  test('deep pools take the deep fluid up to its height unless a policy names one', () {
    final Json hydrology = dimension['hydrology'] as Json;
    final Pack source = pack().write('dimensions/hills.json', <String, dynamic>{
      ...dimension,
      'hydrology': <String, dynamic>{
        ...hydrology,
        'underground': <String, dynamic>{
          'cavePools': <String, dynamic>{'deepFluid': 'lava', 'deepFluidMaxY': -20},
        },
      },
    });
    final CaveDressing cave = CaveDressing(source, source.read('dimensions/hills.json'), _hall((int x, int z) => 11), 7, noise, flood: (_) {});
    final CaveWaterStyles water = CaveWaterStyles(cave.materials);
    expect(water.fluid(null, -20), cave.id('minecraft:lava'));
    expect(water.fluid(null, -19), cave.id('minecraft:water'));
    expect(water.fluid('water', -40), cave.id('minecraft:water'));
  });
}

Json _fluid(String block) => <String, dynamic>{'palette': _blocks(block)};
