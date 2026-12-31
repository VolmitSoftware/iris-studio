import 'atlas.dart';
import 'components.dart';
import 'iris_values.dart';
import 'pack.dart';
import 'pack_kinds.dart' show words;

enum PopulationPreset {
  pasture('Grazing sheep', 'sheep', 'NORMAL', 'ANIMAL', 'white_wool', 6, 18, 4),
  forest(
    'Woodland foxes',
    'fox',
    'NORMAL',
    'ANIMAL',
    'sweet_berries',
    18,
    6,
    2,
  ),
  patrol('Night patrol', 'skeleton', 'NORMAL', 'LAND', 'arrow', 20, 5, 2),
  cave('Cave spiders', 'cave_spider', 'CAVE', 'LAND', 'string', 0, 0, 3),
  school('School of fish', 'cod', 'UNDERWATER', 'WATER', 'cod', 0, 0, 5);

  final String title, mob, group, surface, item;
  final int start, end, amount;
  const PopulationPreset(
    this.title,
    this.mob,
    this.group,
    this.surface,
    this.item,
    this.start,
    this.end,
    this.amount,
  );

  static PopulationPreset? titled(String title) =>
      values.where((PopulationPreset preset) => preset.title == title).firstOrNull;
}

/// A new spawn group with the creature in it, and with what that drops and the marker it stands on where they are wanted.
class Population {
  String key = '', entity = '', item = '', name = '', group = '', surface = '';

  /// The dimension, region or biome that gets the group. Nothing uses the group when it is empty.
  String owner;
  bool replaceDrops = false, initial = false, marker = false;
  int start = 0, end = 0, amount = 1;
  Population(this.owner);

  void preset(PopulationPreset p) {
    entity = 'minecraft:${p.mob}';
    group = p.group;
    surface = p.surface;
    item = 'minecraft:${p.item}';
    start = p.start;
    end = p.end;
    amount = p.amount;
  }

  Map<String, Json> get documents => {
    'spawners/$key.json': {
      'group': group,
      'maxEntitiesPerChunk': amount,
      if (!initial && start != end)
        'timeBlock': {'startHour': start, 'endHour': end},
      initial ? 'initialSpawns' : 'spawns': [
        {'entity': key, 'rarity': 1, 'minSpawns': 1, 'maxSpawns': amount},
      ],
    },
    'entities/$key.json': {
      'type': entity,
      'surface': surface,
      if (name.trim().isNotEmpty) 'customName': name.trim(),
      if (replaceDrops)
        'loot': {
          'tables': [key],
        },
    },
    if (replaceDrops)
      'loot/$key.json': {
        'name': '${words(key)} drops',
        'minPicked': 1,
        'maxPicked': 1,
        'maxTries': 4,
        'loot': [
          {'type': item, 'rarity': 1, 'minAmount': 1, 'maxAmount': 3},
        ],
      },
    if (marker)
      'markers/$key.json': {
        'spawners': [key],
        'removeOnChange': true,
        'emptyAbove': true,
      },
  };

  /// [pack], which has the group already, with the group in its [owner]. A marker is used by objects instead.
  Pack place(Pack pack) => marker || owner.isEmpty ? pack : pack.attach(owner, 'spawners/$key.json');
}

bool activeHour(num start, num end, num hour) {
  if (start == end) return start != -1;
  return start > end
      ? hour >= start || hour <= end
      : hour >= start && hour <= end;
}

extension MarkerPlacement on Pack {
  Pack tagPlacement(String owner, int position, String marker, Json block) {
    if (!files.containsKey('markers/$marker.json') ||
        marker == 'cave_floor' ||
        marker == 'cave_ceiling') {
      throw const FormatException('Choose an existing non-reserved marker.');
    }
    final root = read(owner);
    final placements = root['objects'];
    if (placements is! List ||
        position < 0 ||
        position >= placements.length ||
        placements[position] is! Json) {
      throw const FormatException('Choose an inline object placement.');
    }
    final entries = placements[position].putIfAbsent(
      'markers',
      () => <dynamic>[],
    );
    if (entries is! List) {
      throw const FormatException('Expected a marker list.');
    }
    entries.add({
      'mark': [block],
      'marker': marker,
      'maximumMarkers': 1,
    });
    return write(owner, root);
  }
}

/// The ranges of [doc] that end below their start.
Iterable<({List<Object> trail, String text})> populationErrors(String type, Json doc) sync* {
  ({List<Object> trail, String text})? bounds(List<Object> at, Json data, String a, String b, num min, num max) {
    final low = data[a] ?? min, high = data[b] ?? max;
    if (low is num && high is num && low > high) return (trail: <Object>[...at, a], text: '${words(a)} exceeds ${words(b).toLowerCase()}');
    return null;
  }

  if (type == 'loot') {
    final issue = bounds(
      const <Object>[],
      doc,
      'minPicked',
      'maxPicked',
      IrisLootTable.minPicked,
      IrisLootTable.maxPicked,
    );
    if (issue != null) yield issue;
  }
  final light = doc['allowedLightLevels'];
  if (type == 'spawners' && light is Json) {
    final issue = bounds(const <Object>['allowedLightLevels'], light, 'min', 'max', IrisRange.min, IrisRange.max);
    if (issue != null) yield issue;
  }
  for (final key in type == 'loot' ? ['loot'] : ['spawns', 'initialSpawns']) {
    final rows = doc[key];
    if (rows is! List) continue;
    for (final (i, row) in rows.indexed) {
      if (row is! Json) continue;
      final issue = type == 'loot'
          ? bounds(
              <Object>[key, i],
              row,
              'minAmount',
              'maxAmount',
              IrisLoot.minAmount,
              IrisLoot.maxAmount,
            )
          : bounds(
              <Object>[key, i],
              row,
              'minSpawns',
              'maxSpawns',
              IrisEntitySpawn.minSpawns,
              IrisEntitySpawn.maxSpawns,
            );
      if (issue != null) yield issue;
    }
  }
}
