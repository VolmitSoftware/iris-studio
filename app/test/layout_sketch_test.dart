import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:iris_studio/atlas.dart';
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/preview.dart';
import 'package:iris_studio/recipes.dart';
import 'package:test/test.dart';

const List<String> _roles = <String>[
  'wall', 'floor', 'ceiling', 'trim', 'pillar', 'frame', 'door', 'path', 'maze', 'rock', 'boards', 'fence', 'roof', 'finial', 'rampart', //
];

void main() {
  final Json options = jsonDecode(File('../build/iris/options.json').readAsStringSync()) as Json;
  List<String> values(String name) => <String>[
    for (final Json item in ((options['enums'] as Json)[name] as List<Object?>).cast<Json>()) item['id'] as String,
  ];
  final Pack pack = (Creation(Foundation.overworld)
        ..key = 'sample'
        ..name = 'Sample')
      .build();
  final Json theme = <String, dynamic>{
    'name': 'plain',
    'materials': <Json>[for (final String role in _roles) <String, dynamic>{'role': role, 'block': 'minecraft:$role'}],
  };
  List<(String, Model Function())> sketches(Json layout, [Pack? source]) => layoutSketches(source ?? pack, <String, dynamic>{
    'themes': <Json>[theme],
    ...layout,
  }, 7);
  Set<Voxel> only(Json layout) => sketches(layout).single.$2().voxels.toSet();
  Set<Voxel> room(Json settings) => only(<String, dynamic>{
    'dungeon': <String, dynamic>{
      'chambers': <Json>[<String, dynamic>{'width': 17, 'length': 19, 'height': 8, ...settings}],
    },
  });
  Set<Voxel> corridor(Json settings) => only(<String, dynamic>{
    'dungeon': <String, dynamic>{'corridors': <Json>[settings]},
  });
  Set<Voxel> wall(Json settings) => only(<String, dynamic>{
    'town': <String, dynamic>{'wall': settings},
  });
  Set<int> heights(Set<Voxel> model, String role) =>
      <int>{for (final Voxel v in model) if (v.block.split('[').first == 'minecraft:$role') v.y};
  bool differs(Set<Voxel> one, Set<Voxel> other) => one.length != other.length || !one.containsAll(other);

  void distinct(String name, Set<Voxel> Function(String value) draw) {
    final Map<String, Set<Voxel>> drawn = <String, Set<Voxel>>{for (final String value in values(name)) value: draw(value)};
    for (final String one in drawn.keys) {
      expect(drawn[one], isNotEmpty, reason: '$name $one');
      for (final String other in drawn.keys) {
        if (one != other) expect(differs(drawn[one]!, drawn[other]!), isTrue, reason: '$name $one looks like $other');
      }
    }
  }

  test('every shape, ceiling, corridor and wall looks its own way', () {
    distinct('DungeonRoomShape', (String shape) => room(<String, dynamic>{'shape': shape}));
    distinct('DungeonCeiling', (String ceiling) => room(<String, dynamic>{'ceiling': ceiling}));
    distinct('DungeonCorridorStyle', (String style) => corridor(<String, dynamic>{'style': style}));
    distinct('WallBattlements', (String tops) => wall(<String, dynamic>{'battlements': tops}));
    distinct('WallKind', (String kind) => wall(<String, dynamic>{'kind': kind}));
    distinct('WallTowerShape', (String shape) => wall(<String, dynamic>{'towers': <String, dynamic>{'shape': shape}}));
  });

  test('a layout shows its wall, rooms and corridors in their order', () {
    expect(sketches(<String, dynamic>{'dungeon': <String, dynamic>{'levels': 2}}), isEmpty);
    expect(sketches(<String, dynamic>{'town': <String, dynamic>{'blocks': 3}}), isEmpty);
    final Pack held = pack
        .write('snippet/dungeon-corridor/water.json', <String, dynamic>{'style': 'CANAL'})
        .write('snippet/layout-wall/fort.json', <String, dynamic>{'height': 5});
    List<String> names(Json layout) => <String>[for (final (String name, _) in sketches(layout, held)) name];
    expect(names(<String, dynamic>{'compound': <String, dynamic>{'wall': 'snippet/layout-wall/fort'}}), <String>['wall']);
    expect(names(<String, dynamic>{
      'dungeon': <String, dynamic>{
        'chambers': <Json>[const <String, dynamic>{}, const <String, dynamic>{'shape': 'RING'}],
        'endChamber': const <String, dynamic>{'shape': 'APSE'},
        'corridors': <Object>[const <String, dynamic>{}, 'snippet/dungeon-corridor/water'],
      },
    }), <String>['RECTANGLE', 'RING', 'APSE', 'VAULT', 'CANAL']);
  });

  test('a room has its pillars, its dais and the walls of its maze', () {
    final Set<Voxel> plain = room(const <String, dynamic>{});
    expect(heights(plain, 'pillar'), isEmpty);
    expect(heights(room(<String, dynamic>{'pillars': 4}), 'pillar'), hasLength(8));
    final int floor = heights(plain, 'floor').reduce(math.max);
    expect(heights(room(<String, dynamic>{'dais': 3}), 'floor').reduce(math.max), floor + 3);
    expect(heights(room(<String, dynamic>{'shape': 'LABYRINTH'}), 'maze'), isNotEmpty);
  });

  test('a high room has a walk around its walls with a way up', () {
    const Json high = <String, dynamic>{'height': 10};
    final int floor = heights(room(high), 'floor').reduce(math.max);
    expect(heights(room(high), 'boards'), isEmpty);
    for (final String shape in values('DungeonRoomShape')) {
      final Set<Voxel> model = room(<String, dynamic>{...high, 'shape': shape, 'gallery': true});
      final bool walled = shape != 'CAVERN' && shape != 'LABYRINTH';
      expect(heights(model, 'boards'), walled ? <int>{floor + 5} : isEmpty, reason: shape);
      expect(heights(model, 'fence'), walled ? <int>{floor + 6} : isEmpty, reason: shape);
    }
    expect(heights(room(<String, dynamic>{'height': 7, 'gallery': true}), 'boards'), isEmpty);
    final Set<Voxel> pool = room(<String, dynamic>{...high, 'gallery': true, 'basin': <String, dynamic>{'depth': 2, 'fluid': 'minecraft:water', 'bridge': false}});
    expect(heights(pool, 'boards'), <int>{floor + 5});
    expect(heights(pool, 'water'), isNotEmpty);
  });

  test('a room has a pit with steps, a deep one with a railing or a pool with a bridge and islands', () {
    int columns(Set<Voxel> model, String role) =>
        <(int, int)>{for (final Voxel v in model) if (v.block.split('[').first == 'minecraft:$role') (v.x, v.z)}.length;
    final int floor = heights(room(const <String, dynamic>{}), 'floor').reduce(math.max);
    Set<Voxel> basin(Json settings) => room(<String, dynamic>{'basin': settings});
    final Set<Voxel> steps = basin(<String, dynamic>{'depth': 3});
    expect(heights(steps, 'floor').reduce(math.min), floor - 3);
    expect(heights(steps, 'fence'), isEmpty);
    final Set<Voxel> pit = basin(<String, dynamic>{'depth': 7});
    expect(heights(pit, 'floor').reduce(math.min), floor - 7);
    expect(heights(pit, 'fence'), <int>{floor + 1});
    expect(heights(pit, 'boards'), <int>{floor});
    expect(heights(pit, 'ladder'), hasLength(7));
    final Set<Voxel> pool = basin(<String, dynamic>{'depth': 4, 'fluid': 'minecraft:water'});
    expect(heights(pool, 'water'), <int>{for (int down = 0; down < 4; down++) floor - down});
    expect(columns(basin(<String, dynamic>{'fluid': 'minecraft:water', 'bridge': false}), 'boards'), 0);
    final int whole = columns(basin(<String, dynamic>{'fluid': 'minecraft:water', 'bridge': false}), 'water');
    expect(columns(basin(<String, dynamic>{'fluid': 'minecraft:water', 'bridge': false, 'islands': .5}), 'water'), lessThan(whole));
    expect(columns(basin(<String, dynamic>{'fluid': 'minecraft:water', 'bridge': false, 'edge': 1}), 'water'), greaterThan(whole));
    expect(differs(basin(const <String, dynamic>{}), room(const <String, dynamic>{})), isTrue);
    for (final String shape in values('DungeonRoomShape')) {
      final Json shaped = <String, dynamic>{'shape': shape, 'width': 21, 'length': 21, 'fluid': 'minecraft:water'};
      expect(
        heights(room(<String, dynamic>{...shaped, 'basin': <String, dynamic>{'fluid': 'minecraft:water'}}), 'water'),
        shape == 'LABYRINTH' ? isEmpty : isNotEmpty,
        reason: shape,
      );
    }
  });

  test('a corridor holds its fluid', () {
    expect(heights(corridor(<String, dynamic>{'style': 'CANAL', 'width': 5}), 'water'), hasLength(1));
    expect(heights(corridor(<String, dynamic>{'style': 'CANAL', 'width': 5, 'fluid': 'minecraft:lava'}), 'lava'), hasLength(1));
    expect(heights(corridor(<String, dynamic>{'style': 'CHASM'}), 'water'), isEmpty);
    expect(heights(corridor(<String, dynamic>{'style': 'CHASM', 'fluid': 'minecraft:lava'}), 'lava'), isNotEmpty);
  });

  test('the towers of a wall take a roof that suits the theme', () {
    Set<Voxel> towers(List<Json> roofs) => wall(<String, dynamic>{'towers': <String, dynamic>{'width': 7, 'rise': 4, 'roofs': roofs}});
    Json roof(String shape, String name) => <String, dynamic>{'shape': shape, 'pitch': 2, 'when': <String, dynamic>{'theme': name}};
    expect(heights(towers(const <Json>[]), 'roof'), isEmpty);
    final Set<Voxel> pointed = towers(<Json>[roof('FLAT', 'other'), roof('CONE', 'plain')]);
    expect(heights(pointed, 'roof').length, greaterThan(5));
    expect(heights(wall(<String, dynamic>{'battlements': 'SPIKED', 'towers': <String, dynamic>{'shape': 'NONE'}}), 'finial'), hasLength(1));
  });
}
