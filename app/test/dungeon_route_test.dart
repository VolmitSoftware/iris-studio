import 'dart:convert';

import 'package:iris_studio/recipes.dart';
import 'package:test/test.dart';

void main() {
  final stages = jsonDecode('''[
    {"id":"entry"},
    {"id":"guard","chamber":{"furniture":[{"at":"MIDDLE"}]}},
    {"id":"cells"},
    {"id":"library","from":"guard"},
    {"id":"vault"}
  ]''') as List<dynamic>;
  DungeonRoute graph() => DungeonRoute(jsonDecode(jsonEncode(stages)));
  test('rewiring maintains an ordered route and cannot create a cycle', () {
    final route = graph();
    expect(route.valid, isTrue);
    expect(route.path, {0, 1, 3, 4});
    expect(route.depth, [0, 1, 2, 2, 3]);
    expect(() => route.connect(1, 4), throwsStateError);
    expect(() => route.connect(2, 2), throwsStateError);
    route.connect(4, 2);
    final changed = DungeonRoute(route.stages);
    expect(changed.path, {0, 1, 2, 4});
    expect(changed.order, [0, 1, 2, 4, 3]);
    changed.stages[3]['id'] = 'cells';
    expect(DungeonRoute(changed.stages).valid, isFalse);
  });

  test('the budget preserves furniture, targets the main path and favors deeper rooms', () {
    final route = graph();
    expect(route.allocation(6, false), {1: 1, 3: 2, 4: 3});
    expect(route.allocation(8, true), {1: 1, 2: 2, 3: 2, 4: 3});
    route.addSpawners(6, false);
    expect(route.stages.first.containsKey('chamber'), isFalse);
    expect(route.stages[2].containsKey('chamber'), isFalse);
    final furniture = route.stages[1]['chamber']['furniture'];
    expect(furniture, hasLength(2));
    expect(furniture.last['blocks'][0]['fixture']['spawner'], 'minecraft:skeleton');
    expect(route.stages[4]['chamber']['furniture'][0]['count'], 3);
  });

  test('linked rooms are never changed', () {
    final route = graph();
    for (final stage in route.stages) {
      stage['chamber'] = 'snippet/dungeon-room/library';
    }
    expect(route.allocation(5, true), isEmpty);
    expect(() => route.addSpawners(5, false), throwsStateError);
  });
}
