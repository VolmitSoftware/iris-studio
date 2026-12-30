part of 'recipes.dart';

/// A route only points to earlier rooms. Its last room is the destination.
/// Keeping the path to it separate lets the designer budget encounters that
/// the player should meet even if they skip all side rooms.
class DungeonRoute {
  final List<String> ids = [];
  final List<int> parents = [], depth = [], order = [];
  final Set<int> path = {};
  final List<dynamic> stages;
  bool valid = false;

  DungeonRoute(this.stages) {
    if (stages.length < 2 || stages.length > PackLimits.MAX_DUNGEON_ROOMS) return;
    for (final item in stages) {
      if (item is! Json || item['id'] is! String) return;
      final String id = item['id'];
      final from = item['from'] ?? IrisDungeonStage.from;
      final parent = from is String && from.trim().isEmpty ? ids.length - 1 : ids.indexOf(from);
      if (id.trim().isEmpty ||
          ids.contains(id) ||
          (ids.isNotEmpty && parent < 0) ||
          (ids.isEmpty && from != IrisDungeonStage.from)) {
        return;
      }
      ids.add(id);
      parents.add(parent);
      depth.add(parent < 0 ? 0 : depth[parent] + 1);
    }
    for (int i = ids.length - 1; i >= 0; i = parents[i]) {
      path.add(i);
    }
    void append(int i) {
      order.add(i);
      for (int j = i + 1; j < ids.length; j++) {
        if (parents[j] == i) append(j);
      }
    }

    append(0);
    valid = true;
  }

  bool canConnect(int child, int parent) => valid && parent >= 0 && parent < child && child < ids.length;
  void connect(int child, int parent) {
    if (!canConnect(child, parent)) throw StateError('Choose an earlier room.');
    stages[child]['from'] = ids[parent];
  }

  /// Distribute a whole number of spawners in proportion to distance from the
  /// start. Reserve the entrance and leave linked room snippets unchanged.
  Map<int, int> allocation(int budget, bool sideRooms) {
    final rooms = [
      if (valid)
        for (final i in order.skip(1))
          if ((sideRooms || path.contains(i)) && (stages[i]['chamber'] == null || stages[i]['chamber'] is Json)) i,
    ];
    final result = <int, int>{};
    for (int n = 0; n < budget && rooms.isNotEmpty; n++) {
      final chosen = rooms.reduce((a, b) {
        final aa = depth[a] * (2 * (result[b] ?? 0) + 1);
        final bb = depth[b] * (2 * (result[a] ?? 0) + 1);
        return aa > bb || (aa == bb && (depth[a] > depth[b] || a > b)) ? a : b;
      });
      result[chosen] = (result[chosen] ?? 0) + 1;
      if (result[chosen] == PackLimits.MAX_BUILDING_SIZE) rooms.remove(chosen);
    }
    return result;
  }

  void addSpawners(int budget, bool sideRooms) {
    final plan = allocation(budget, sideRooms);
    if (plan.values.fold(0, (n, i) => n + i) != budget) throw StateError('No editable room for this budget.');
    for (final entry in plan.entries) {
      final Json room = stages[entry.key].putIfAbsent('chamber', () => <String, dynamic>{});
      final List<dynamic> items = room.putIfAbsent('furniture', () => <dynamic>[]);
      items.add(
        _piece(
          'WALL',
          [
            {
              'fixture': {'block': 'minecraft:spawner', 'spawner': 'minecraft:skeleton'},
            },
          ],
          {'count': entry.value},
        ),
      );
    }
  }
}
