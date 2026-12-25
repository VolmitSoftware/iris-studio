import 'dart:math' as math;

import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/mod_jar.dart';
import 'package:iris_studio/mod_structure_growth.dart';
import 'package:iris_studio/mod_structure_pools.dart';
import 'package:iris_studio/structure_replay.dart' show GridMath, GridPoint, StructureBox;
import 'package:test/test.dart';

import 'structure_fixture.dart';

const Joint _toHalls = Joint('east_up', target: 'test:end', pool: 'test:halls');
const Joint _end = Joint('west_up', name: 'test:end');

final Map<String, Object> _files = <String, Object>{
  'worldgen/structure/keep': jigsawJson('test:start', size: 3),
  'worldgen/template_pool/start': poolJson(<Json>[elementJson('test:room')]),
  'worldgen/template_pool/halls': poolJson(<Json>[elementJson('test:hall')], fallback: 'test:ends'),
  'worldgen/template_pool/ends': poolJson(<Json>[elementJson('test:end')]),
  'structure/room': templateOf(5, 4, 5, <Cell, Object>{...shell(5, 4, 5, 'minecraft:stone'), (4, 1, 2): _toHalls}),
  'structure/hall': templateOf(6, 4, 3, <Cell, Object>{...shell(6, 4, 3, 'minecraft:stone'), (0, 1, 1): _end, (5, 1, 1): _toHalls}),
  'structure/end': templateOf(2, 4, 3, <Cell, Object>{...shell(2, 4, 3, 'minecraft:bricks'), (0, 1, 1): _end}),
};

Future<JigsawStructure> _structure(Map<String, Object> files, [String key = 'test:keep']) async {
  final ModJar jar = await structureJar(files);
  return JigsawStructure.read(key, StructureFiles(jar))!;
}

List<String> _names(StructureGrowth growth) => <String>[for (final GrownPiece piece in growth.pieces) piece.element.parts.first.key.split(':').last];

void main() {
  test('goes on to its size and ends with the fallback', () async {
    final JigsawStructure structure = await _structure(_files);
    final StructureGrowth growth = growStructure(structure, math.Random(1));
    expect(_names(growth), <String>['room', 'hall', 'hall', 'hall', 'end']);
    for (final (int i, GrownPiece piece) in growth.pieces.indexed.skip(1)) {
      final GrownPiece before = growth.pieces[i - 1];
      expect(piece.from, before);
      expect(piece.depth, i);
      expect(piece.box.min.y, -1);
      final GridPoint way = before.element.jigsaws.last.front.rotate(before.turn);
      final StructureBox moved = before.box.moved(way);
      expect(moved.meets(piece.box) && !before.box.meets(piece.box), isTrue, reason: 'Wall to wall');
    }
  });

  test('tells what only came because nothing else fits any more', () async {
    final JigsawStructure structure = await _structure(<String, Object>{
      ..._files,
      'worldgen/template_pool/halls': poolJson(<Json>[elementJson('test:hall'), elementJson('test:end')], fallback: 'test:ends'),
    });
    final List<GrownPiece> pieces = <GrownPiece>[for (int seed = 0; seed < 20; seed++) ...growStructure(structure, math.Random(seed)).pieces];
    expect(pieces.where((GrownPiece piece) => piece.closes), isNotEmpty);
    for (final GrownPiece piece in pieces) {
      expect(piece.closes, piece.depth == 4, reason: '${piece.element.id} at ${piece.depth}');
    }
  });

  test('is the same for the same seed', () async {
    final JigsawStructure structure = await _structure(_files);
    String run(int seed) => <Object>[
      for (final GrownPiece piece in growStructure(structure, math.Random(seed)).pieces) (piece.element.id, piece.corner, piece.turn),
    ].join();
    expect(run(5), run(5));
  });

  test('stays within its reach', () async {
    final JigsawStructure structure = await _structure(<String, Object>{..._files, 'worldgen/structure/keep': jigsawJson('test:start', reach: 10)});
    final StructureGrowth growth = growStructure(structure, math.Random(1));
    expect(_names(growth), <String>['room', 'hall', 'end']);
  });

  test('an empty element ends the search, and a name that does not match is passed over', () async {
    final JigsawStructure none = await _structure(<String, Object>{
      ..._files,
      'worldgen/template_pool/halls': poolJson(<Json>[emptyJson()], fallback: 'test:ends'),
    });
    expect(_names(growStructure(none, math.Random(1))), <String>['room']);
    final JigsawStructure other = await _structure(<String, Object>{
      ..._files,
      'structure/hall': templateOf(6, 4, 3, <Cell, Object>{(0, 1, 1): const Joint('west_up', name: 'test:other')}),
    });
    expect(_names(growStructure(other, math.Random(1))), <String>['room', 'end']);
  });

  test('joins above, and turns only what may roll', () async {
    Map<String, Object> tower(String joint) => <String, Object>{
      'worldgen/structure/keep': jigsawJson('test:start'),
      'worldgen/template_pool/start': poolJson(<Json>[elementJson('test:base')]),
      'worldgen/template_pool/tops': poolJson(<Json>[elementJson('test:top')]),
      'structure/base': templateOf(5, 4, 5, <Cell, Object>{(2, 3, 2): Joint('up_north', target: 'test:foot', pool: 'test:tops', joint: joint)}),
      'structure/top': templateOf(3, 6, 3, <Cell, Object>{(1, 0, 1): const Joint('down_north', name: 'test:foot')}),
    };
    final JigsawStructure rolls = await _structure(tower('rollable')), aligned = await _structure(tower('aligned'));
    final Set<int> turns = <int>{}, kept = <int>{};
    for (int seed = 0; seed < 24; seed++) {
      final GrownPiece top = growStructure(rolls, math.Random(seed)).pieces[1];
      expect(top.box.min.y, 3);
      turns.add((top.turn - top.from!.turn) % 4);
      final GrownPiece same = growStructure(aligned, math.Random(seed)).pieces[1];
      kept.add((same.turn - same.from!.turn) % 4);
    }
    expect(turns, <int>{0, 1, 2, 3});
    expect(kept, <int>{0});
  });

  test('what leads inside stays inside, and what does not fit there is left out', () async {
    final Map<String, Object> files = <String, Object>{
      'worldgen/structure/keep': jigsawJson('test:start'),
      'worldgen/template_pool/start': poolJson(<Json>[elementJson('test:hut')]),
      'worldgen/template_pool/chairs': poolJson(<Json>[elementJson('test:chair')]),
      'structure/hut': templateOf(5, 5, 5, <Cell, Object>{(2, 0, 2): const Joint('up_north', target: 'test:seat', pool: 'test:chairs')}),
      'structure/chair': templateOf(1, 2, 1, <Cell, Object>{(0, 0, 0): const Joint('down_north', name: 'test:seat')}),
    };
    final JigsawStructure fits = await _structure(files);
    final GrownPiece chair = growStructure(fits, math.Random(1)).pieces[1];
    expect(chair.inside, isTrue);
    expect(chair.box.min.y, 0);
    expect(furnishElement(fits, fits.pools().first.elements.single, math.Random(3)).pieces.map((GrownPiece p) => p.corner.y), <int>[-1, 0]);
    final JigsawStructure tall = await _structure(<String, Object>{
      ...files,
      'structure/chair': templateOf(1, 9, 1, <Cell, Object>{(0, 0, 0): const Joint('down_north', name: 'test:seat')}),
    });
    expect(growStructure(tall, math.Random(1)).pieces, hasLength(1));
  });

  test('pieces that follow the ground join at its first free block', () async {
    final JigsawStructure village = await _structure(<String, Object>{
      ..._files,
      'worldgen/template_pool/halls': poolJson(<Json>[elementJson('test:street', projection: 'terrain_matching')]),
      'structure/street': templateOf(6, 3, 3, <Cell, Object>{(0, 2, 1): _end}),
    });
    final GrownPiece street = growStructure(village, math.Random(1)).pieces[1];
    expect(street.box.min.y, -2);
    expect(street.stands.y, -1);
  });

  test('names what a pack cannot have, and gives its place to nothing else', () async {
    final JigsawStructure structure = await _structure(<String, Object>{
      ..._files,
      'worldgen/template_pool/halls': poolJson(<Json>[elementJson('minecraft:village/hall')], fallback: 'test:ends'),
    });
    final StructureGrowth growth = growStructure(structure, math.Random(1));
    expect(_names(growth), <String>['room']);
    expect(growth.leftOut, <String, int>{'minecraft:village/hall': 1});
    expect(structure.files.pool('test:halls')!.borrowed, 1);
  });

  test('draws the names of its pools', () async {
    final JigsawStructure structure = await _structure(<String, Object>{
      ..._files,
      'worldgen/structure/keep': jigsawJson('test:start', more: const <String, dynamic>{
        'pool_aliases': <Json>[
          <String, dynamic>{'type': 'minecraft:direct', 'alias': 'test:halls', 'target': 'test:ends'},
        ],
      }),
    });
    expect(structure.hasDraws, isFalse);
    expect(_names(growStructure(structure, math.Random(1), aliases: structure.aliases(math.Random(1)))), <String>['room', 'end']);
  });

  test('keeps to the most of a kind', () async {
    final JigsawStructure structure = await _structure(<String, Object>{
      ..._files,
      'worldgen/template_pool/halls': poolJson(<Json>[elementJson('test:hall', more: const <String, dynamic>{'max_count': 1})], fallback: 'test:ends'),
    });
    expect(_names(growStructure(structure, math.Random(1))), <String>['room', 'hall', 'end']);
  });
}
