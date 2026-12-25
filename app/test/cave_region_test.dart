import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/cave_region.dart';
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/live_region.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/pack_noise.dart';
import 'package:iris_studio/region.dart';
import 'package:test/test.dart';

import 'smooth_iris.dart';

Json _blocks(String key) => <String, dynamic>{
      'palette': <Json>[
        <String, dynamic>{'block': 'minecraft:$key'},
      ],
    };

Json _plant(String part, String block, [Json extra = const <String, dynamic>{}]) =>
    <String, dynamic>{'partOf': part, 'chance': 1, ..._blocks(block), ...extra};

void main() {
  final PackNoise noise = smoothNoise();
  final Pack hills = (Creation(Foundation.blank)
        ..key = 'hills'
        ..name = 'Hills'
        ..caves = true
        ..rivers = true)
      .build();
  Pack pack(Json den) => hills
      .write('regions/starter.json', <String, dynamic>{
        ...hills.read('regions/starter.json'),
        'caveBiomes': <String>['den'],
      })
      .write('biomes/den.json', <String, dynamic>{
        'name': 'Den',
        'wall': _blocks('moss_block'),
        'layers': <Json>[_blocks('mud')],
        'caveCeilingLayers': <Json>[_blocks('clay')],
        ...den,
      });
  Future<RegionCaves?> caves(Pack source) => RegionCaves.sample(source, 1337, 0, 0, () => true, noise: noise);

  test('the caves of a biome add to those of the dimension or replace them', () async {
    final RegionCaves halls = (await caves(pack(const <String, dynamic>{})))!;
    Pack lower(String mode) => pack(<String, dynamic>{'caves': <String>['low'], 'caveMode': mode}).write('caves/low.json', <String, dynamic>{
      'depth': <String, dynamic>{'min': -50, 'max': -30},
      'cavern': <String, dynamic>{'size': 40, 'height': 12, 'coverage': .9},
    });
    int highest(RegionCaves? caves) => <int>[
          for (final List<(int, int, String)> column in _gaps(caves!).values)
            for (final (int _, int roof, String _) in column) roof,
        ].reduce((int a, int b) => a > b ? a : b);
    expect(highest(await caves(lower('REPLACE'))), lessThanOrEqualTo(64 - 30));
    expect(highest(halls), greaterThan(64 - 30));
    expect(highest(await caves(lower('ADD'))), highest(halls));
    final int both = _gaps((await caves(lower('ADD')))!).length;
    expect(both, greaterThan(_gaps(halls).length));
    expect(await caves(lower('DISABLE')), isNull);
  });

  test('noise paints with its own biome and gives way to the shapes that cross it', () async {
    Json skinned(String wall) => <String, dynamic>{'name': wall, 'wall': _blocks(wall), 'layers': <Json>[_blocks(wall)], 'caveCeilingLayers': <Json>[_blocks(wall)]};
    Pack cut(List<String> names) => pack(<String, dynamic>{'caves': names, 'caveMode': 'REPLACE'})
        .write('biomes/family.json', skinned('packed_ice'))
        .write('caves/upper.json', <String, dynamic>{
          'biome': 'family',
          'noise': <String, dynamic>{'enabled': true, 'thresholdBias': .1, 'verticalRange': <String, dynamic>{'min': 0, 'max': 100}},
        })
        .write('caves/room.json', <String, dynamic>{
          'depth': <String, dynamic>{'min': -30, 'max': 20},
          'cavern': <String, dynamic>{'size': 60, 'height': 30, 'coverage': .5},
        });
    Future<Map<String, int>> skins(List<String> names) async {
      final Map<String, int> found = <String, int>{};
      for (final List<(int, int)> column in (await caves(cut(names)))!.runs(_ids).values) {
        for (final (int _, int block) in column) {
          if (block >= 0) found[_names[block].split(':').last] = (found[_names[block].split(':').last] ?? 0) + 1;
        }
      }
      return found;
    }

    final Map<String, int> noise = await skins(<String>['upper']), room = await skins(<String>['room']);
    expect(noise['packed_ice'], isPositive);
    expect(noise.keys, isNot(contains('moss_block')));
    expect(room['moss_block'], isPositive);
    expect(room.keys, isNot(contains('packed_ice')));
    final Map<String, int> both = await skins(<String>['upper', 'room']);
    expect(both['moss_block'], greaterThan(room['moss_block']! ~/ 2));
    expect(both['packed_ice'], inExclusiveRange(0, noise['packed_ice']!));
  });

  test('nothing is cut without carving or without a cave', () async {
    final Pack source = pack(const <String, dynamic>{});
    final Json dimension = source.read(source.dimension);
    expect(await caves(source.write(source.dimension, <String, dynamic>{...dimension, 'carvingEnabled': false})), isNull);
    expect(await caves(source.write(source.dimension, <String, dynamic>{...dimension, 'caves': <String>[]})), isNull);
  });

  test('floors, ceilings and walls wear the skin of the cave biome', () async {
    final RegionCaves halls = (await caves(pack(const <String, dynamic>{})))!;
    final Map<int, List<(int, int)>> runs = halls.runs(_ids);
    String at(int column, int y) {
      final int id = runs[column]!.lastWhere(((int, int) run) => run.$1 <= y, orElse: () => (0, -1)).$2;
      return id < 0 ? 'rock' : _names[id];
    }

    int seen = 0;
    _gaps(halls).forEach((int column, List<(int, int, String)> open) {
      for (final (int floor, int roof, String block) in open) {
        if (block != 'minecraft:air' || roof - floor < 4) continue;
        expect(at(column, floor), 'minecraft:air');
        if (at(column, floor - 1) == 'minecraft:mud') seen++;
        expect(at(column, roof), isNot('minecraft:air'));
      }
    });
    expect(seen, greaterThan(100));
    expect(runs.values.expand((List<(int, int)> column) => column).map(((int, int) run) => run.$2), contains(-1));
    expect(_names, containsAll(<String>['minecraft:moss_block', 'minecraft:clay', 'minecraft:mud']));
  });

  test('growth stands on single blocks and wall growth faces its wall', () async {
    final RegionCaves halls = (await caves(pack(<String, dynamic>{
      'decorators': <Json>[
        _plant('NONE', 'poppy', <String, dynamic>{'chance': .2}),
        _plant('WALL', 'shelf_mushroom', <String, dynamic>{'chance': .2, 'headroom': <String, dynamic>{'min': 6}}),
      ],
    })))!;
    final Map<String, int> count = <String, int>{};
    final Set<(int, int)> corners = <(int, int)>{};
    halls.contents((int x, int y, int z, String block) {
      count.update(block.split('[').first, (int n) => n + 1, ifAbsent: () => 1);
      if (block.contains('shelf_mushroom')) expect(block, contains('facing='));
      corners.add((x % 4, z % 4));
    });
    expect(count.keys, unorderedEquals(<String>['minecraft:poppy', 'minecraft:shelf_mushroom']));
    expect(corners, hasLength(16));
    final int floor = _gaps(halls).values.fold<int>(0, (int sum, List<(int, int, String)> column) => sum + column.length * 16);
    expect(count['minecraft:poppy']! / floor, closeTo(.2, .1));
  });

  test('pools take the values of the cave biome', () async {
    Future<int> area(Json pools) async => (await caves(pack(<String, dynamic>{
          'hydrologyPolicy': <String, dynamic>{'cavePools': pools},
        })))!
            .pools
            .length;
    final Json busy = <String, dynamic>{'density': 8, 'cut': 1, 'maxArea': 400, 'minArea': 16, 'radius': <int>[12, 16]};
    expect(await area(<String, dynamic>{'density': 0}), 0);
    expect(await area(busy), greaterThan(40));
  });

  test('a region shows the skin under ground and keeps wall growth off the land', () async {
    final Pack source = pack(const <String, dynamic>{});
    final Pack dressed = source.write('biomes/starter.json', <String, dynamic>{
      ...source.read('biomes/starter.json'),
      'decorators': <Json>[_plant('WALL', 'glow_lichen'), _plant('CEILING', 'hanging_roots')],
    });
    final RegionVolume volume = await estimateRegion((pack: dressed, seed: 1337, x: 0, z: 0), () => true, noise: noise);
    expect(volume.palette, containsAll(<String>['minecraft:moss_block', 'minecraft:mud']));
    expect(volume.palette.where((String block) => block.contains('glow_lichen') || block.contains('hanging_roots')), isEmpty);
  });
}

final List<String> _names = <String>['minecraft:air'];
int _ids(String block) {
  if (!_names.contains(block)) _names.add(block);
  return _names.indexOf(block);
}

/// The heights of every opening and the block that fills it.
Map<int, List<(int, int, String)>> _gaps(RegionCaves caves) => caves.runs(_ids).map((int column, List<(int, int)> runs) =>
    MapEntry<int, List<(int, int, String)>>(column, <(int, int, String)>[
      for (int i = 0; i + 1 < runs.length; i++)
        if (runs[i].$2 >= 0 && const <String>['air', 'water', 'lava'].contains(_names[runs[i].$2].split(':').last))
          (runs[i].$1, runs[i + 1].$1, _names[runs[i].$2]),
    ]));
