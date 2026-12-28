import 'dart:typed_data';

import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/iris_noise.dart';
import 'package:iris_studio/iob.dart';
import 'package:iris_studio/live_region.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/pack_noise.dart';
import 'package:iris_studio/preview.dart' show Voxel;
import 'package:iris_studio/region.dart';
import 'package:iris_studio/region_grid.dart';
import 'package:iris_studio/region_steps.dart';
import 'package:iris_studio/shaped_ground.dart';
import 'package:iris_studio/sketches.dart';
import 'package:test/test.dart';

import 'smooth_iris.dart';

const String _biome = 'biomes/starter.json', _region = 'regions/starter.json';
const String _air = 'minecraft:air', _grass = 'minecraft:grass_block', _dirt = 'minecraft:dirt', _stone = 'minecraft:stone';

/// In the world of the tests the ground lies at 159. Columns with an x below 32 have a ledge from 159 to 169 over a gap
/// that goes down to 119, the next 32 end at 119.
const int _top = 169, _ledge = 159, _under = 119;

/// A world with a floor of four blocks. Where [land] says so an island lies over it.
class _Isles implements IrisWorld {
  final bool Function(int x, int z) land;
  int asked = 0;
  _Isles(this.land);

  @override
  Int32List solids(int x, int z, int width, int depth) {
    asked += width * depth;
    return Int32List.fromList(<int>[
      for (int i = 0; i < width * depth; i++)
        ...land(x + i % width, z + i ~/ width) ? const <int>[2, 0, 3, 90, 120] : const <int>[1, 0, 3],
    ]);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late SmoothIris iris;
  late PackNoise noise;
  setUp(() => noise = PackNoise(iris = SmoothIris()));
  final Pack plain = (Creation(Foundation.blank)
        ..key = 'trial'
        ..name = 'Trial'
        ..low = 96
        ..high = 96)
      .build();
  Pack edit(Pack pack, String path, Json values) => pack.write(path, <String, dynamic>{...pack.read(path), ...values});
  final Pack shaped = edit(plain, _biome, <String, dynamic>{
    'terrain3D': <String, dynamic>{'amplitude': 40},
    'layers': <Json>[
      for (final (String block, int depth) in <(String, int)>[(_grass, 1), (_dirt, 3)])
        <String, dynamic>{'minHeight': depth, 'maxHeight': depth, 'palette': <Json>[<String, dynamic>{'block': block}]},
    ],
  });
  final int floor = WorldHeight.read(shaped.read(shaped.dimension), shaped).floor;
  Json ore(String block, int min, int max, {bool surface = true, double threshold = 1}) => <String, dynamic>{
    'generateSurface': surface,
    'threshold': threshold,
    'range': <String, dynamic>{'min': min - floor, 'max': max - floor},
    'palette': <String, dynamic>{'palette': <Json>[<String, dynamic>{'block': block}]},
  };
  // Cells count from the middle, and the lowest layer lies in the ground.
  final Uint8List post = encodeFixedObject(1, 3, 1, const <Voxel>[(x: 0, y: 0, z: 0, block: 'minecraft:oak_log')]);
  RegionInput input(Pack pack) => (pack: pack, seed: 7, x: 0, z: 0);
  Future<RegionVolume> render(Pack pack, {RegionSteps? steps, void Function(RegionVolume land)? onLand}) =>
      estimateRegion(input(pack), () => true, noise: noise, steps: steps, onLand: onLand);
  String at(RegionVolume volume, int x, int z, int height) => volume.block(x, z, height).split('[').first;

  test('a column has its gaps, and every ledge has the layers of the biome', () async {
    final RegionVolume volume = await render(shaped);
    expect(at(volume, 5, 9, _top + 1), _air);
    expect(at(volume, 5, 9, _top), _grass);
    expect(at(volume, 5, 9, _top - 3), _dirt);
    expect(at(volume, 5, 9, _ledge), _stone);
    expect(at(volume, 5, 9, _ledge - 1), _air);
    expect(at(volume, 5, 9, _under + 1), _air);
    expect(at(volume, 5, 9, _under), _grass);
    expect(at(volume, 5, 9, _under - 1), _dirt);
    expect(at(volume, 5, 9, 60), _stone);
    expect(at(volume, 40, 9, _under + 1), _air);
    expect(at(volume, 40, 9, _under), _grass);
  });

  test('ground without 3D terrain asks for none', () async {
    final RegionVolume volume = await render(plain);
    expect(iris.solids, 0);
    expect(at(volume, 5, 9, _ledge), isNot(_air));
    expect(at(volume, 5, 9, _ledge + 1), _air);
  });

  test('the first look has the gaps too, and what it asked for is not asked again', () async {
    final List<RegionVolume> looks = <RegionVolume>[];
    await render(shaped, onLand: looks.add);
    expect(looks.first.outline, isTrue);
    expect(at(looks.first, 5, 9, _top), _grass);
    expect(at(looks.first, 5, 9, _ledge - 1), _air);
    expect(at(looks.first, 5, 9, _under), isNot(_air));
    expect(at(looks.first, 40, 9, _under + 1), _air);
    expect(iris.solids, 512 * 512);
  });

  test('an edit of the layers keeps the shape of the ground', () async {
    final RegionSteps steps = RegionSteps();
    await render(shaped, steps: steps);
    final int asked = iris.solids;
    final RegionVolume sand = await render(
      edit(shaped, _biome, <String, dynamic>{
        'layers': <Json>[
          <String, dynamic>{'minHeight': 1, 'maxHeight': 1, 'palette': <Json>[<String, dynamic>{'block': 'minecraft:sand'}]},
        ],
      }),
      steps: steps,
    );
    expect(iris.solids, asked);
    expect(at(sand, 5, 9, _top), 'minecraft:sand');
    expect(at(sand, 5, 9, _ledge - 1), _air);
  });

  test('ores of the surface lie on open sides, those of the biome before those of its region', () async {
    final RegionVolume volume = await render(edit(
      edit(shaped, _biome, <String, dynamic>{
        'ores': <Json>[ore('minecraft:obsidian', _top, _top), ore('minecraft:coal_ore', 100, _top, surface: false)],
      }),
      _region,
      <String, dynamic>{
        'ores': <Json>[ore('minecraft:calcite', _ledge, _top)],
      },
    ));
    expect(at(volume, 5, 9, _top), 'minecraft:obsidian');
    expect(at(volume, 5, 9, _ledge), 'minecraft:calcite');
    expect(at(volume, 5, 9, _ledge + 1), _stone, reason: 'nobody sees the inside');
    expect(at(volume, 31, 9, _ledge + 5), 'minecraft:calcite', reason: 'the side of the ledge is open');
    expect(at(volume, 5, 9, _under), _grass);
  });

  test('ores of air leave nothing where they took a whole column', () async {
    final Pack islands = edit(shaped, _biome, <String, dynamic>{
      'ores': <Json>[ore(_air, floor, _under), ore('minecraft:obsidian', _ledge, _ledge)],
      'decorators': <Json>[
        <String, dynamic>{'chance': 1, 'palette': <Json>[<String, dynamic>{'block': 'minecraft:short_grass'}]},
      ],
      'objects': <Json>[
        <String, dynamic>{'place': <String>['post'], 'chance': 1, 'density': 9},
      ],
    }).write('objects/post.iob', post);
    final RegionVolume volume = await render(islands);
    for (int height = floor; height < 240; height++) {
      expect(at(volume, 40, 9, height), _air);
    }
    expect(at(volume, 5, 9, floor), _air);
    expect(at(volume, 5, 9, _under), _air);
    expect(at(volume, 5, 9, _ledge), 'minecraft:obsidian');
    expect(at(volume, 5, 9, _top), _grass);
    int posts = 0;
    for (int x = 0; x < 512; x++) {
      for (int z = 0; z < 512; z++) {
        if (at(volume, x, z, _top + 1) == 'minecraft:oak_log') posts++;
      }
    }
    expect(posts, greaterThan(1000));
  });

  test('plants and objects only stand on the blocks they list', () async {
    Future<Set<String>> grown(String host) async {
      final RegionVolume volume = await render(edit(shaped, _biome, <String, dynamic>{
        'ores': <Json>[ore('minecraft:obsidian', _top, _top)],
        'decorators': <Json>[
          <String, dynamic>{
            'chance': 1,
            'palette': <Json>[<String, dynamic>{'block': 'minecraft:short_grass'}],
            'whitelist': <Json>[<String, dynamic>{'block': host}],
          },
        ],
        'objects': <Json>[
          <String, dynamic>{'place': <String>['post'], 'chance': 1, 'density': 4, 'groundWhitelist': <String>[host]},
        ],
      }).write('objects/post.iob', post));
      return <String>{
        for (int z = 0; z < 512; z++)
          for (int x = 0; x < 512; x++) '${x % 64 < 32} ${at(volume, x, z, (x % 64 < 32 ? _top : _under) + 1)}',
      };
    }

    expect(await grown('minecraft:obsidian'), <String>{'true minecraft:short_grass', 'true minecraft:oak_log', 'false $_air'});
    expect(await grown(_grass), <String>{'false minecraft:short_grass', 'false minecraft:oak_log', 'true $_air'});
    expect(await grown('minecraft:sand'), <String>{'false $_air', 'true $_air'});
  });

  test('the noise of a chance keeps objects out where it is zero', () async {
    Future<int> posts(Json placement) async {
      final RegionVolume volume = await render(edit(plain, _biome, <String, dynamic>{
        'objects': <Json>[<String, dynamic>{'place': <String>['post'], 'chance': 1, ...placement}],
      }).write('objects/post.iob', post));
      int count = 0;
      for (int x = 0; x < 512; x++) {
        for (int z = 0; z < 512; z++) {
          if (at(volume, x, z, _ledge + 1) == 'minecraft:oak_log') count++;
        }
      }
      return count;
    }

    final int all = await posts(const <String, dynamic>{});
    final int some = await posts(<String, dynamic>{'chanceStyle': <String, dynamic>{'style': 'SIMPLEX'}});
    expect(all, 1024);
    expect(some, inExclusiveRange(200, 900));
  });

  test('a floating object counts its height from the bottom of the world', () async {
    final RegionVolume volume = await render(edit(shaped, _biome, <String, dynamic>{
      'objects': <Json>[
        <String, dynamic>{'place': <String>['post'], 'chance': 1, 'mode': 'FLOATING', 'translate': <String, dynamic>{'y': 200 - floor, 'yRandom': 5}},
      ],
    }).write('objects/post.iob', post));
    final Set<int> heights = <int>{};
    for (int x = 0; x < 512; x++) {
      for (int z = 0; z < 512; z++) {
        for (int height = 180; height < 230; height++) {
          if (at(volume, x, z, height) == 'minecraft:oak_log') heights.add(height);
        }
      }
    }
    expect(heights, <int>{201, 202, 203, 204, 205, 206}, reason: 'its lowest layer is at 200 to 205');
  });

  group('an object at a fixed place', () {
    final Uint8List arm = encodeFixedObject(3, 3, 3, const <Voxel>[
      (x: 0, y: 0, z: 0, block: 'minecraft:gold_block'),
      (x: 1, y: 1, z: 0, block: 'minecraft:oak_stairs[facing=east]'),
    ]);
    Future<RegionVolume> placed(Json row) => render(edit(shaped, shaped.dimension, <String, dynamic>{
          'staticObjects': <Json>[<String, dynamic>{'object': 'arm', ...row}],
        }).write('objects/arm.iob', arm));

    test('has its origin there, over the ground and over the void', () async {
      final RegionVolume volume = await placed(<String, dynamic>{'position': <String, dynamic>{'x': 40, 'y': 150, 'z': 20}});
      expect(at(volume, 40, 20, 150), 'minecraft:gold_block');
      expect(volume.block(41, 20, 151), contains('facing=east'));
      final RegionVolume sunk = await placed(<String, dynamic>{'position': <String, dynamic>{'x': 5, 'y': 50, 'z': 20}});
      expect(at(sunk, 5, 20, 50), 'minecraft:gold_block');
    });

    test('turns as Iris turns it', () async {
      final RegionVolume volume = await placed(<String, dynamic>{
        'position': <String, dynamic>{'x': 40, 'y': 150, 'z': 20},
        'rotation': <String, dynamic>{'y': 90},
      });
      expect(at(volume, 40, 20, 150), 'minecraft:gold_block');
      expect(volume.block(40, 19, 151), contains('facing=north'));
    });

    test('stays away from other regions', () async {
      final Json there = <String, dynamic>{'position': <String, dynamic>{'x': 40, 'y': 150, 'z': 20}};
      expect(at(await placed(<String, dynamic>{...there, 'regions': <String>['starter']}), 40, 20, 150), 'minecraft:gold_block');
      expect(at(await placed(<String, dynamic>{...there, 'regions': <String>['other']}), 40, 20, 150), _air);
    });
  });

  group('the nearest square with land', () {
    const RegionGrid middle = RegionGrid(centered: true);
    Future<(int, int)?> from(_Isles world, int x, int z, {RegionGrid grid = middle, bool active = true}) =>
        squareWithLand(world, grid, x, z, () => active);

    test('is the own one where that has an island', () async {
      final _Isles world = _Isles((int x, int z) => x < 0);
      expect(await from(world, 0, 0), (0, 0));
      expect(world.asked, lessThan(100));
    });

    test('lies past an empty middle, and has the most land there', () async {
      expect(await from(_Isles((int x, int z) => x * x + z * z > 1200 * 1200 && z > 0), 0, 0), anyOf((2, 2), (-2, 2)));
      expect(await from(_Isles((int x, int z) => x > 1300 && z < 0), 0, 0), (3, -1));
      expect(await from(_Isles((int x, int z) => x > 1100 && z > 520), 1, 0, grid: const RegionGrid()), (2, 1));
    });

    test('is the own one in a world without islands', () async {
      expect(await from(_Isles((int x, int z) => false), 4, -2), (4, -2));
      expect(await from(_Isles((int x, int z) => true), 4, -2, active: false), isNull);
    });
  });

  test('a sketch does not say that 3D terrain is missing', () async {
    final RegionSketch sketch = await LocalSketches(() async => iris).region(input(shaped)).result;
    expect(sketch.missing, isEmpty);
    expect(noise.land(shaped, 7).world.missing, <String>['terrain3D']);
  });
}
