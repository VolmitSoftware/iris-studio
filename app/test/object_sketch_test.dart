import 'dart:math' as math;
import 'dart:typed_data';

import 'package:iris_studio/iob.dart';
import 'package:iris_studio/live_region.dart';
import 'package:iris_studio/object_placement.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/pack_noise.dart';
import 'package:iris_studio/placed_objects.dart';
import 'package:iris_studio/preview.dart' show Voxel;
import 'package:iris_studio/recipes.dart';
import 'package:iris_studio/region.dart';
import 'package:iris_studio/water_config.dart';
import 'package:test/test.dart';

import 'object_fixture.dart';
import 'smooth_iris.dart';

void main() {
  final PackNoise noise = smoothNoise();
  Future<RegionVolume> render(Pack pack) =>
      estimateRegion((pack: pack, seed: 1337, x: -32, z: 0), () => true, noise: noise);
  Future<RegionDifference> diff(RegionVolume a, RegionVolume b) async =>
      (await RegionDifference.compare(a, b, () => true))!;
  test('sampling dense placements keeps the exported density intact', () async {
    const density = 1000000;
    final edit = rule(create(), density: density);
    int reports = 0;
    final area = await estimateRegion(
      (pack: edit.preview, seed: 1337, x: -32, z: 0),
      () => true,
      noise: noise,
      onSampled: () => reports++,
    );
    expect(reports, 1);
    expect(area.palette.any((id) => id.contains('oak_stairs')), isTrue);
    expect(edit.draft.read(region)['objects'].single['density'], density);
  });

  test(
    'waterlogging follows the channel profile independently of the ocean',
    () async {
      for (final liquid in ['water', 'lava']) {
        final base = create();
        final pack = base.write(base.dimension, {
          ...base.read(base.dimension),
          'fluidPalette': waterFluid(
            'ocean',
            liquid == 'water' ? 'lava' : 'water',
          )['palette'],
          'hydrologyPolicy': {'ponds': 'BLOCK', 'fluid': 'channel'},
          'hydrology': {
            'enabled': true,
            'fluids': [waterFluid('channel', liquid)],
            'drainage': {'headRelief': 0},
            'tiers': [
              {
                'name': 'major',
                'minCatchment': 0,
                'halfWidth': [16, 16],
                'depthRatio': .7,
              },
            ],
          },
        });
        final a = await render(terrainSource(pack, region));
        final b = await render(
          rule(pack, underwater: true, density: 3).preview,
        );
        final delta = await diff(a, b);
        expect(delta.columns, greaterThan(10));
        final point = delta.nearest!;
        expect(a.block(point.x + 512, point.z, point.y), 'minecraft:$liquid');
        expect(
          b.block(point.x + 512, point.z, point.y),
          'minecraft:oak_stairs[facing=east,waterlogged=${liquid == "water"}]',
        );
      }
    },
  );
  test('region anchors preserve unrelated terrain, random ground cover and signed coordinates', () async {
    final pack = create();
    final a = await render(terrainSource(pack, region));
    final b = await render(rule(pack).preview);
    final changes = await diff(a, b);
    expect(changes.blocks, 1024);
    expect(changes.columns, 1024);
    final p = changes.nearest!;
    expect(p.x, isNegative);
    expect(p.y, 161);
    expect(b.block(p.x + 512, p.z, p.y), contains('oak_stairs'));
    expect(
      (await diff(a, await render(rule(pack, chance: 0).preview))).blocks,
      0,
    );
    expect(
      (await diff(a, await render(rule(pack, separation: 48).preview))).columns,
      inInclusiveRange(1, 200),
    );
    expect(
      (await diff(a, await render(rule(pack, density: 2).preview))).columns,
      greaterThan(1900),
    );
    expect(await RegionDifference.compare(a, b, () => false), isNull);
  });

  test('turning decoration off keeps the objects and drops the ground cover', () async {
    final Pack placed = rule(create()).preview;
    final Pack covered = placed.write(biome, <String, dynamic>{
      ...placed.read(biome),
      'decorators': <Object>[
        <String, dynamic>{
          'chance': 1,
          'palette': <Object>[<String, dynamic>{'block': 'minecraft:short_grass'}],
        },
      ],
    });
    (int, int) count(RegionVolume area) {
      int objects = 0, plants = 0;
      for (int x = 0; x < 512; x++) {
        for (int z = 0; z < 512; z++) {
          if (area.block(x, z, 161).contains('oak_stairs')) objects++;
          if (area.block(x, z, 160).contains('short_grass')) plants++;
        }
      }
      return (objects, plants);
    }

    final (int objects, int plants) = count(await render(covered));
    expect(objects, 1024);
    expect(plants, greaterThan(100000));
    final Pack bare = covered.write(covered.dimension, <String, dynamic>{...covered.read(covered.dimension), 'decorate': false});
    expect(count(await render(bare)), (1024, 0));
  });

  test('a mirrored placement flips about half of its objects', () async {
    final Pack pack = create();
    final RegionVolume plain = await render(terrainSource(pack, region));
    final RegionVolume area = await render(rule(pack, mirror: 'RANDOM').preview);
    final Map<String, int> facing = <String, int>{'east': 0, 'west': 0};
    for (int x = 0; x < 512; x++) {
      for (int z = 0; z < 512; z++) {
        final String block = area.block(x, z, 161);
        for (final String side in facing.keys) {
          if (block.contains('facing=$side')) facing[side] = facing[side]! + 1;
        }
      }
    }
    expect((await diff(plain, area)).columns, 1024);
    expect(facing.values, everyElement(inInclusiveRange(400, 624)));
  });

  test('a mirror image fills the box of its object', () {
    final PlacedModels models = PlacedModels(create(), <String, Uint8List>{
      'objects/hook.iob': encodeFixedObject(4, 1, 1, <Voxel>[
        for (int x = -2; x < 2; x++) (x: x, y: 0, z: 0, block: x < 1 ? 'minecraft:stone' : 'minecraft:oak_stairs[facing=east]'),
      ]),
    });
    final math.Random random = math.Random(4);
    expect(<String>{
      for (int i = 0; i < 20; i++)
        (<Voxel>[...models.load('hook', random, mirrored: true)!.voxels]..sort((Voxel a, Voxel b) => a.x - b.x))
            .map((Voxel cell) => '${cell.x} ${cell.block.split(':').last}')
            .join(', '),
    }, <String>{
      '-2 stone, -1 stone, 0 stone, 1 oak_stairs[facing=east]',
      '-2 oak_stairs[facing=west], -1 stone, 0 stone, 1 stone',
    });
  });

  test('submerged stairs retain state and water above, onwater uses the fluid level', () async {
    final pack = create(elevation: -12);
    final a = await render(pack);
    final b = await render(rule(pack, owner: biome, underwater: true).preview);
    final changes = await diff(a, b);
    expect(changes.blocks, 1024);
    final p = changes.nearest!;
    expect(p.y, 53);
    expect(
      b.block(p.x + 512, p.z, p.y),
      'minecraft:oak_stairs[facing=east,waterlogged=true]',
    );
    expect(b.block(p.x + 512, p.z, p.y - 1), contains('water'));
    expect(b.block(p.x + 512, p.z, p.y + 1), contains('water'));
    expect((await diff(a, await render(rule(pack).preview))).blocks, 0);
    final floating = await render(rule(pack, afloat: true, shift: 1).preview);
    final ({int x, int y, int z}) above = (await diff(a, floating)).nearest!;
    expect(above.y, 64);
    expect(floating.block(above.x + 512, above.z, above.y), endsWith('waterlogged=false]'));
    final RegionVolume swimming = await render(rule(pack, afloat: true, shift: 0).preview);
    final ({int x, int y, int z}) at = (await diff(a, swimming)).nearest!;
    expect(at.y, 63);
    expect(swimming.block(at.x + 512, at.z, at.y), endsWith('waterlogged=true]'), reason: 'What stands in water holds it');
    final hot = pack.write(pack.dimension, {
      ...pack.read(pack.dimension),
      'fluidPalette': {
        'palette': [
          {'block': 'minecraft:lava'},
        ],
      },
    });
    final submerged = await render(
      rule(hot, owner: biome, underwater: true).preview,
    );
    expect(submerged.block(p.x + 512, p.z, p.y + 1), 'minecraft:lava');
    expect(
      submerged.block(p.x + 512, p.z, p.y),
      'minecraft:oak_stairs[facing=east,waterlogged=false]',
    );
  });

  test(
    'a specific recipe variant changes the terrain and matches repeat renders',
    () async {
      final pack = create().write(
        'procedural/tree.json',
        recipeTemplate('Branching oak'),
      );
      final first = rule(
        pack,
        owner: biome,
        key: 'procedural/tree#0',
        separation: 60,
      ).preview;
      final second = rule(
        pack,
        owner: biome,
        key: 'procedural/tree#2',
        separation: 60,
      ).preview;
      final b = await render(second);
      expect((await diff(await render(first), b)).blocks, isPositive);
      expect((await diff(await render(second), b)).blocks, 0);
      expect(b.palette.any((s) => s.contains('oak_leaves')), isTrue);
    },
  );

  test(
    'ceiling placements use a real opening and do not affect the surface',
    () async {
      final pack = create(caves: true);
      final a = await render(pack),
          b = await render(rule(pack, mode: 'CEILING_HANG', shift: 0).preview);
      final changes = await diff(a, b);
      expect(changes.blocks, isPositive);
      final p = changes.nearest!;
      expect(p.y, lessThan(159));
      expect(a.block(p.x + 512, p.z, p.y), contains('air'));
      expect(a.block(p.x + 512, p.z, p.y + 1), isNot(contains('air')));
    },
  );

  test('a cave placement follows the biome of the cave, its headroom and its anchor', () async {
    const String den = 'biomes/den.json';
    final Pack pack = create(caves: true);
    final Pack rooms = pack
        .write(den, <String, dynamic>{'name': 'Den'})
        .write(region, <String, dynamic>{...pack.read(region), 'caveBiomes': <String>['den']});
    Future<int> stairs(ObjectPlacement placed) async {
      final RegionVolume volume = await render(placed.draft);
      return volume.palette.any((String block) => block.contains('oak_stairs')) ? 1 : 0;
    }

    expect(await stairs(rule(rooms, owner: den, inCave: true, shift: 0)), 1);
    expect(await stairs(rule(rooms, owner: biome, inCave: true, shift: 0)), 0);
    expect(await stairs(rule(rooms, owner: den, inCave: true, shift: 0, headroomMin: 200, headroomMax: 256)), 0);
    expect(await stairs(rule(rooms, owner: den, inCave: true, shift: 0, caveAnchor: 'CEILING')), 1);
  });
}
