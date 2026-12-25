import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/mod_jar.dart';
import 'package:iris_studio/mod_structure_doors.dart';
import 'package:iris_studio/mod_structure_pools.dart';
import 'package:test/test.dart';

import 'structure_fixture.dart';

Future<StructureDoors> doorsOf(Map<String, Object> files) async {
  final ModJar jar = await structureJar(<String, Object>{'worldgen/structure/place': jigsawJson('test:start'), ...files});
  return StructureDoors(JigsawStructure.read('test:place', StructureFiles(jar))!);
}

/// The doors of the piece from [template].
List<Json> at(StructureDoors doors, String template) => doors.of(doors.pieces.firstWhere((PoolElement piece) => piece.parts.first.key == template));

Json door(String side, Cell place, String kind, {List<String>? leadsTo, bool turns = true}) => <String, dynamic>{
  'side': side,
  'position': <String, dynamic>{'x': place.$1, 'y': place.$2, 'z': place.$3},
  'width': 1,
  'height': 1,
  'kind': kind,
  'leadsTo': ?leadsTo,
  if (!turns) 'turns': false,
  'cuts': false,
};

void main() {
  /// A square with ways to paths, whose sides lead to houses and whose ends lead to an end piece.
  final Map<String, Object> village = <String, Object>{
    'worldgen/template_pool/start': poolJson(<Json>[elementJson('test:square')]),
    'worldgen/template_pool/ways': poolJson(<Json>[elementJson('test:way', projection: 'terrain_matching', weight: 3)], fallback: 'test:ends'),
    'worldgen/template_pool/ends': poolJson(<Json>[elementJson('test:end', projection: 'terrain_matching')]),
    'worldgen/template_pool/houses': poolJson(<Json>[elementJson('test:hut', weight: 5), elementJson('test:tower'), emptyJson(weight: 2)]),
    'structure/square': templateOf(5, 2, 5, <Cell, Object>{
      (0, 0, 0): 'minecraft:stone',
      (2, 1, 0): const Joint('north_up', name: 'test:square', target: 'test:way', pool: 'test:ways'),
      (2, 1, 4): const Joint('south_up', name: 'test:square', target: 'test:way', pool: 'test:ways'),
    }),
    'structure/way': templateOf(5, 2, 3, <Cell, Object>{
      (2, 1, 0): const Joint('north_up', name: 'test:way', target: 'test:way', pool: 'test:ways'),
      (2, 1, 2): const Joint('south_up', name: 'test:way', target: 'test:way', pool: 'test:ways'),
      (0, 1, 1): const Joint('west_up', name: 'test:side', target: 'test:front', pool: 'test:houses'),
    }),
    'structure/end': templateOf(3, 2, 1, <Cell, Object>{(1, 1, 0): const Joint('north_up', name: 'test:way')}),
    'structure/hut': templateOf(3, 3, 3, <Cell, Object>{(0, 0, 0): 'minecraft:stone', (2, 1, 1): const Joint('east_up', name: 'test:front')}),
    'structure/tower': templateOf(3, 9, 3, <Cell, Object>{
      (1, 1, 0): const Joint('north_up', name: 'test:front'),
      (1, 1, 1): const Joint('up_north', name: 'test:floor', target: 'test:bed', pool: 'test:beds'),
      (1, 1, 2): const Joint('south_up', name: 'test:nobody', target: 'test:nothing', pool: 'test:missing'),
    }),
  };

  test('a door offers a kind and names the kinds it leads to', () async {
    final StructureDoors doors = await doorsOf(village);
    expect(doors.pieces.map((PoolElement piece) => piece.parts.first.key), <String>['test:square', 'test:way', 'test:end', 'test:hut', 'test:tower']);
    expect(at(doors, 'test:square'), <Json>[
      door('NORTH', (2, 1, 0), 'exit', leadsTo: <String>['way']),
      door('SOUTH', (2, 1, 4), 'exit', leadsTo: <String>['way']),
    ]);
    expect(at(doors, 'test:way'), <Json>[
      door('NORTH', (2, 1, 0), 'way'),
      door('SOUTH', (2, 1, 2), 'way'),
      door('WEST', (0, 1, 1), 'exit', leadsTo: <String>['front']),
    ]);
    expect(at(doors, 'test:end'), <Json>[door('NORTH', (1, 1, 0), 'way', leadsTo: <String>['none'])]);
    expect(at(doors, 'test:tower'), <Json>[door('NORTH', (1, 1, 0), 'front', leadsTo: <String>['none'])]);
  });

  test('pieces of fallback pools with one way end the others', () async {
    final StructureDoors doors = await doorsOf(village);
    String key(PoolElement piece) => piece.parts.first.key;
    expect(doors.starts.map(key), <String>['test:square']);
    expect(doors.goingOn.map(key), <String>['test:way', 'test:hut', 'test:tower']);
    expect(doors.ends.map(key), <String>['test:end']);
    expect(<int>[for (final PoolElement piece in doors.goingOn) piece.weight], <int>[3, 5, 1]);
  });

  test('pools that share a piece make several kinds of one name', () async {
    final StructureDoors doors = await doorsOf(<String, Object>{
      'worldgen/template_pool/start': poolJson(<Json>[elementJson('test:hall')]),
      'worldgen/template_pool/all': poolJson(<Json>[elementJson('test:red'), elementJson('test:blue')]),
      'worldgen/template_pool/one': poolJson(<Json>[elementJson('test:blue')]),
      'structure/hall': templateOf(3, 1, 3, const <Cell, Object>{
        (1, 0, 0): Joint('north_up', target: 'test:room', pool: 'test:all'),
        (1, 0, 2): Joint('south_up', target: 'test:room', pool: 'test:one'),
      }),
      'structure/red': templateOf(1, 1, 1, const <Cell, Object>{(0, 0, 0): Joint('north_up', name: 'test:room')}),
      'structure/blue': templateOf(1, 1, 1, const <Cell, Object>{(0, 0, 0): Joint('north_up', name: 'test:room')}),
    });
    final String red = '${at(doors, 'test:red').single['kind']}', blue = '${at(doors, 'test:blue').single['kind']}';
    expect(<String>{red, blue}, <String>{'room', 'room-2'});
    expect(at(doors, 'test:hall').map((Json door) => door['leadsTo']), <Object>[unorderedEquals(<String>[red, blue]), <String>[blue]]);
  });

  group('pieces on top of each other', () {
    Map<String, Object> tower(String top, {String joint = 'aligned'}) => <String, Object>{
      'worldgen/template_pool/start': poolJson(<Json>[elementJson('test:foot')]),
      'worldgen/template_pool/floors': poolJson(<Json>[elementJson('test:floor')]),
      'structure/foot': templateOf(4, 2, 3, <Cell, Object>{(1, 1, 1): Joint('up_north', target: 'test:up', pool: 'test:floors', joint: joint)}),
      'structure/floor': templateOf(4, 2, 3, <Cell, Object>{(1, 0, 1): Joint('down_$top', name: 'test:up', joint: joint), (0, 0, 0): 'minecraft:stone'}),
    };

    test('join through UP and DOWN', () async {
      final StructureDoors doors = await doorsOf(tower('north'));
      expect(at(doors, 'test:foot'), <Json>[door('UP', (1, 1, 1), 'exit', leadsTo: <String>['up'], turns: false)]);
      expect(at(doors, 'test:floor'), <Json>[door('DOWN', (1, 0, 1), 'up', leadsTo: <String>['none'], turns: false)]);
      expect(at(await doorsOf(tower('north', joint: 'rollable')), 'test:foot').single.containsKey('turns'), isFalse);
    });

    test('are saved turned, so that aligned joints face one way', () async {
      final StructureDoors doors = await doorsOf(tower('east'));
      final PoolElement floor = doors.pieces.last;
      expect(doors.turnOf(floor), 3);
      // The box of 4 x 3 blocks lies on its side now.
      expect(at(doors, 'test:floor').single['position'], <String, dynamic>{'x': 1, 'y': 0, 'z': 2});
      expect(doors.clash, isFalse);
    });
  });
}
