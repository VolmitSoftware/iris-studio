import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/mod_jar.dart';
import 'package:iris_studio/mod_structure_pools.dart';
import 'package:iris_studio/mod_structure_spot.dart';
import 'package:test/test.dart';

import 'structure_fixture.dart';

Future<(StructureSpot, List<String>)> spotOf(Json structure, {int? packSea, bool packNether = false, PackLand packLand = PackLand.ground, Map<String, Object> more = const <String, Object>{}}) async {
  final ModJar jar = await structureJar(<String, Object>{'worldgen/structure/place': structure, ...more});
  final List<String> notes = <String>[];
  return (StructureSpot.of('test:place', StructureFiles(jar), notes.add, packSea: packSea, packNether: packNether, packLand: packLand), notes);
}

Future<(List<Json>, List<String>)> placed(Map<String, Object> sets, {Map<String, Object> more = const <String, Object>{}}) async {
  final (StructureSpot spot, List<String> notes) = await spotOf(jigsawJson('test:start'), more: <String, Object>{
    for (final MapEntry<String, Object> set in sets.entries) 'worldgen/structure_set/${set.key}': set.value,
    ...more,
  });
  return (spot.entries, notes);
}

const Json beard = <String, dynamic>{'terrain_adaptation': 'beard_thin'};
Json ash(int least, {int? most, Json more = beard}) => jigsawJson('test:start', heightmap: null, height: most == null ? <String, dynamic>{'absolute': least} : <String, dynamic>{
  'type': 'minecraft:uniform', 'min_inclusive': <String, dynamic>{'absolute': least}, 'max_inclusive': <String, dynamic>{'absolute': most},
}, biomes: '#test:here', more: more);
const Map<String, Object> nethers = <String, Object>{
  'tags/worldgen/biome/here': <String, dynamic>{'values': <String>['test:ash']},
  'data/minecraft/tags/worldgen/biome/is_nether': <String, dynamic>{'values': <String>['test:ash']},
};

void main() {
  group('a structure stands', () {
    test('on the ground, with its lowest layers in it', () async {
      final (StructureSpot spot, List<String> notes) = await spotOf(jigsawJson('test:start', height: const <String, dynamic>{'absolute': -2}));
      expect((spot.stand, spot.floor), (StructureStand.ground, 0));
      expect(spot.entries.single['anchor'], 'SURFACE');
      expect(notes.where((String note) => note.contains('height')), isEmpty);
    });

    test('between two heights under the ground', () async {
      final (StructureSpot spot, _) = await spotOf(jigsawJson('test:start', heightmap: null, height: const <String, dynamic>{
        'type': 'minecraft:uniform', 'min_inclusive': <String, dynamic>{'absolute': -40}, 'max_inclusive': <String, dynamic>{'absolute': 40},
      }));
      expect((spot.stand, spot.floor), (StructureStand.buried, 1));
      expect(<Object?>[spot.entries.single['anchor'], spot.entries.single['minHeight'], spot.entries.single['maxHeight']], <Object?>['HEIGHT_BAND', -40, 40]);
      expect(spot.entries.single['underwater'], isTrue, reason: 'the land over it may be a sea');
    });

    test('on the ground when its height is above the sea of its land', () async {
      final (StructureSpot high, List<String> notes) = await spotOf(jigsawJson('test:start', heightmap: null, height: const <String, dynamic>{'absolute': 243}, more: beard));
      expect((high.stand, high.floor), (StructureStand.ground, 1));
      expect(notes, contains('The original stands at height 243. This one stands on the ground'));
      final (StructureSpot nether, _) = await spotOf(ash(33), more: nethers, packSea: 50);
      expect(nether.stand, StructureStand.ground);
    });

    test('at its height when the pack has only sea for it', () async {
      final Json tower = jigsawJson('test:start', heightmap: null, height: const <String, dynamic>{'absolute': 243}, more: beard);
      final (StructureSpot spot, List<String> notes) = await spotOf(tower, packSea: 50, packLand: PackLand.sea);
      expect((spot.stand, spot.floor, spot.least, spot.most), (StructureStand.free, 1, 230, 230));
      expect(<Object?>[spot.entries.single['anchor'], spot.entries.single['underwater']], <Object?>['HEIGHT_BAND', true]);
      expect(spot.entries.single['minHeight'], 229, reason: 'the game counts the first free block, Iris the ground');
      expect(notes, containsAll(<String>[
        'The original stands at height 243. This one stands 13 blocks lower, like the sea of the pack',
        'It hangs in the air, because its biomes are sea in the pack',
      ]));
    });

    test('on the islands in the sky, which stay where they are', () async {
      final Json tower = jigsawJson('test:start', heightmap: null, height: const <String, dynamic>{'absolute': 194}, more: beard);
      final (StructureSpot spot, List<String> notes) = await spotOf(tower, packSea: 50, packLand: PackLand.islands);
      expect((spot.stand, spot.least, spot.most), (StructureStand.free, 194, 194));
      expect((spot.entries.single['minHeight'], spot.entries.single['maxHeight'], spot.entries.single['underwater']), (193, 193, true));
      expect(notes.where((String note) => note.contains('height') || note.contains('air')), isEmpty);
    });

    group('in a nether', () {
      Future<(StructureSpot, List<String>)> nether(Json structure) => spotOf(structure, more: nethers, packSea: 50, packNether: true);
      const Json alone = <String, dynamic>{'terrain_adaptation': 'none'};

      test('on the ground when the land comes up to it or it starts at the lava', () async {
        for (final Json structure in <Json>[ash(33), ash(60), ash(40, most: 70), ash(33, more: alone), ash(32, more: alone)]) {
          final (StructureSpot spot, List<String> notes) = await nether(structure);
          expect((spot.stand, spot.floor), (StructureStand.ground, 1), reason: '${structure['start_height']}');
          expect(spot.entries.single['anchor'], 'SURFACE');
          expect(notes.last, endsWith('This one stands on the ground'));
        }
      });

      test('at its height above the lava when it leaves the land alone', () async {
        final (StructureSpot pipes, List<String> notes) = await nether(ash(38, most: 45, more: alone));
        expect((pipes.stand, pipes.floor, pipes.least, pipes.most), (StructureStand.free, 1, 56, 63));
        expect(notes, contains('The original stands at height 38 to 45. This one stands 18 blocks higher, like the sea of the pack'));
        final (StructureSpot high, _) = await nether(ash(90, more: alone));
        expect((high.stand, high.least), (StructureStand.free, 108));
      });

      test('in the rock when it lies below the lava, is buried or asks for a cave', () async {
        for (final (Json structure, int least) in <(Json, int)>[
          (ash(10), 28),
          (ash(60, more: const <String, dynamic>{'terrain_adaptation': 'bury'}), 78),
          (ash(60, more: const <String, dynamic>{'terrain_adaptation': 'encapsulate'}), 78),
        ]) {
          final (StructureSpot spot, _) = await nether(structure);
          expect((spot.stand, spot.least), (StructureStand.buried, least), reason: '${structure['terrain_adaptation']}');
        }
        final (StructureSpot room, _) = await spotOf(ash(60), more: <String, Object>{
          ...nethers,
          'worldgen/template_pool/start': poolJson(<Json>[elementJson('test:room', more: caveJson(2))]),
        }, packSea: 50, packNether: true);
        expect((room.stand, room.least), (StructureStand.buried, 78));
      });

      test('on the ground when its own land has a sky', () async {
        final (StructureSpot foreign, _) = await spotOf(
          jigsawJson('test:start', heightmap: null, height: const <String, dynamic>{'absolute': 70}, more: beard), packSea: 50, packNether: true);
        expect(foreign.stand, StructureStand.ground);
      });
    });

    test('at its own height when it leaves the land alone, as far from the sea as before', () async {
      final Json spire = jigsawJson('test:start', heightmap: null, height: const <String, dynamic>{'absolute': 92}, more: const <String, dynamic>{'terrain_adaptation': 'none'});
      final (StructureSpot spot, List<String> notes) = await spotOf(spire, packSea: 63);
      expect((spot.stand, spot.least, spot.most), (StructureStand.free, 92, 92));
      expect(<Object?>[spot.entriesFrom(-58).single['anchor'], spot.entriesFrom(-58).single['minHeight']], <Object?>['HEIGHT_BAND', 33]);
      expect(notes, hasLength(1));
      final (StructureSpot moved, List<String> more) = await spotOf(spire, packSea: 80);
      expect((moved.least, more.last), (109, 'The original stands at height 92. This one stands 17 blocks higher, like the sea of the pack'));
    });

    test('in water where all of its biomes are water', () async {
      final (StructureSpot spot, _) = await spotOf(jigsawJson('test:start', biomes: const <String>['test:reef']), more: const <String, Object>{
        'data/minecraft/tags/worldgen/biome/is_ocean': <String, dynamic>{'values': <String>['test:reef']},
      });
      expect(<Object?>[spot.entries.single['allowWater'], spot.entries.single['underwater']], <Object?>[true, true]);
    });
  });

  group('its set', () {
    test('gives the grid', () async {
      final (List<Json> entries, List<String> notes) = await placed(<String, Object>{'huts': setJson(<String, int>{'test:place': 1}, spacing: 30, separation: 11, salt: 5615891543)});
      expect(entries.single, <String, dynamic>{
        'placementId': 'test/place',
        'structures': <String>['test/place'],
        'distribution': 'RANDOM_SPREAD',
        'spacing': 30,
        'separation': 11,
        'salt': 1320924247,
        'anchor': 'SURFACE',
      });
      expect(notes, isEmpty);
    });

    test('is shared, so a part of its places means a wider grid', () async {
      final Json other = jigsawJson('test:start');
      final (List<Json> entries, List<String> notes) = await placed(<String, Object>{
        'huts': setJson(<String, int>{'test:other': 2, 'test:place': 1, 'test:far': 5}, spacing: 20, separation: 8, more: const <String, dynamic>{'frequency': .75}),
      }, more: <String, Object>{
        'worldgen/structure/other': other,
        'worldgen/structure/far': jigsawJson('test:start', biomes: const <String>['test:desert']),
      });
      expect((entries.single['spacing'], entries.single['separation']), (40, 16));
      expect(entries.single['salt'], 8, reason: 'two structures of a set must not start in one place');
      expect(notes, <String>['The set gives it 25 % of its places, so its grid is 40 chunks wide instead of 20']);
    });

    test('gives it all places in biomes that no other structure of the set wants', () async {
      final (List<Json> entries, List<String> notes) = await placed(<String, Object>{
        'huts': setJson(<String, int>{'test:place': 1, 'test:other': 1}, spacing: 26, separation: 8),
      }, more: <String, Object>{
        'worldgen/structure/place': jigsawJson('test:start', biomes: const <String>['test:one', 'test:two', 'test:three', 'test:four']),
        'worldgen/structure/other': jigsawJson('test:start', biomes: const <String>['test:four', 'test:five']),
      });
      expect((entries.single['spacing'], entries.single['separation']), (28, 9), reason: 'the mean of 1, 1, 1 and 1/2');
      expect(notes, <String>[
        'In test:four it comes 1.8 times as often as the original',
        'The set gives it 88 % of its places, so its grid is 28 chunks wide instead of 26',
      ]);
    });

    test('is not shared with one that needs a cave, because the game draws again when that finds none', () async {
      final Map<String, Object> others = <String, Object>{
        'worldgen/structure/other': jigsawJson('test:other'),
        'worldgen/template_pool/other': poolJson(<Json>[elementJson('test:other', more: caveJson(2))]),
      };
      final Map<String, Object> sets = <String, Object>{'huts': setJson(<String, int>{'test:place': 1, 'test:other': 9}, spacing: 11, separation: 3)};
      expect((await placed(sets, more: others)).$1.single['spacing'], 11);
      final (List<Json> free, _) = await placed(sets, more: <String, Object>{
        ...others,
        'worldgen/template_pool/other': poolJson(<Json>[elementJson('test:other', more: caveJson(2)), elementJson('test:other')]),
      });
      expect(free.single['spacing'], 35, reason: 'one of its pieces stands anywhere');
    });

    test('can be rings, and tells what Iris has no setting for', () async {
      final (List<Json> rings, List<String> ringNotes) = await placed(<String, Object>{
        'keeps': const <String, dynamic>{
          'structures': <Json>[<String, dynamic>{'structure': 'test:place', 'weight': 1}],
          'placement': <String, dynamic>{'type': 'minecraft:concentric_rings', 'distance': 32, 'spread': 3, 'count': 128, 'salt': 0},
        },
      });
      expect(rings.single['distribution'], 'CONCENTRIC_RINGS');
      expect(<Object?>[rings.single['ringDistance'], rings.single['ringSpread'], rings.single['ringCount']], <int>[192, 3, 128]);
      expect(ringNotes, hasLength(1));
      final (_, List<String> notes) = await placed(<String, Object>{
        'huts': setJson(<String, int>{'test:place': 1}, more: const <String, dynamic>{
          'exclusion_zone': <String, dynamic>{'other_set': 'minecraft:villages', 'chunk_count': 8},
        }),
      });
      expect(notes, <String>['The original keeps 8 chunks away from minecraft:villages']);
    });

    test('can be missing', () async {
      final (List<Json> entries, List<String> notes) = await placed(const <String, Object>{});
      expect(entries.single['spacing'], 32);
      expect(notes, <String>['The mod never places it. It gets one place in 32 × 32 chunks']);
    });
  });
}
