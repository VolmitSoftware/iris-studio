/// The objects that an area of the world can hold: what its biomes and regions place, and by
/// which placement. This knows nothing about how it looks.
library;

import 'dart:async';

import 'atlas.dart' show Json;
import 'iris_values.dart';
import 'materials.dart' show resolveMaterial;
import 'navigation.dart' show settingTitle;
import 'pack.dart';
import 'placed_objects.dart';
import 'project_search.dart';
import 'resources.dart';
import 'turn.dart';
import 'water_config.dart' show flagOr;

/// A biome or region and the part of the area that it covers.
typedef AreaOwner = ({String file, double share});

/// The width, height and depth of an object, or null while nobody knows it.
typedef SizeOf = (int, int, int)? Function(AreaObject object);

/// One object or recipe as one placement of a biome or region names it.
class AreaObject {
  final String owner, ownerTitle;
  final double share;

  /// The place of the placement in the file of the [owner].
  final List<Object> trail;

  /// The name in the placement, and the file it stands for.
  final String key, file, title;

  /// The only variant of a recipe that the placement takes.
  final int? variant;

  /// How many different objects it can become.
  final int variants;
  final bool missing;
  final double chance;
  final int density;
  final String _order, _text;
  AreaObject._(this.owner, this.ownerTitle, this.share, PlacementRule rule, this.key, this.file, this.title, this.variant,
      this.variants, {required this.missing})
      : trail = rule.trail,
        chance = rule.chance,
        density = rule.density,
        _order = '${sortKey(title)} $key',
        _text = ProjectSearch.normalize('$title $key $ownerTitle $owner');

  static final RegExp _digits = RegExp(r'\d+');

  /// Puts "Oak 9" before "Oak 10".
  static String sortKey(String title) =>
      title.toLowerCase().replaceAllMapped(_digits, (Match match) => match[0]!.padLeft(9, '0'));
}

/// Reads what biomes and regions place, and remembers it for one revision of the pack.
class AreaReader {
  final Map<String, List<(String, PlacementRule)>> _known = <String, List<(String, PlacementRule)>>{};
  ResourceIndex? _index;

  /// The objects of [owners], in turns short enough for the UI. Null once [active] is false.
  Future<List<AreaObject>?> read(ResourceIndex index, List<AreaOwner> owners, bool Function() active) async {
    if (!identical(_index, index)) _known.clear();
    _index = index;
    final Set<String> listed = <String>{for (final AreaOwner owner in owners) owner.file};
    final List<AreaObject> found = <AreaObject>[];
    final Stopwatch turn = Stopwatch()..start();
    // The biomes of islands are not on the map, so more than one biome can bring the same one.
    final Set<String> islands = <String>{};
    for (final AreaOwner owner in owners) {
      final List<(String, PlacementRule)> rules = _known[owner.file] ??= _rulesOf(index.pack, owner.file);
      final Set<String> guests = <String>{
        for (final (String file, PlacementRule _) in rules)
          if (file != owner.file && !listed.contains(file) && islands.add(file)) file,
      };
      for (final (String file, PlacementRule rule) in rules) {
        if (file != owner.file && !guests.contains(file)) continue;
        for (final String key in <String>{...rule.names}) {
          found.add(_object(index, file, owner.share, rule, key));
        }
        if (turn.elapsedMilliseconds < 8) continue;
        await nextTurn();
        if (!active()) return null;
        turn.reset();
      }
    }
    return active() ? found : null;
  }

  /// The placements of [file], each with the file that has it. Islands also grow the objects of the biome they show.
  static List<(String, PlacementRule)> _rulesOf(Pack pack, String file) {
    final Json doc;
    try {
      doc = pack.read(file);
    } on FormatException {
      return const <(String, PlacementRule)>[];
    }
    final List<(String, PlacementRule)> rules = <(String, PlacementRule)>[
      for (final PlacementRule rule in PlacementRule.of(pack, doc)) (file, rule),
    ];
    final Object? islands = doc['floatingChildBiomes'];
    if (islands is! List<dynamic>) return rules;
    for (final (int i, dynamic item) in islands.indexed) {
      final Json? row = resolveMaterial(pack, item);
      if (row == null) continue;
      final String top = '${row['topObjectMode'] ?? IrisFloatingChildBiomes.topObjectMode}';
      final String bottom = '${row['bottomObjectMode'] ?? IrisFloatingChildBiomes.bottomObjectMode}';
      for (final String list in <String>[
        if (top != 'INHERIT_ONLY') 'topObjectOverrides',
        if (bottom != 'INHERIT_ONLY') 'bottomObjectOverrides',
        'extraObjects',
        'floatingObjects',
      ]) {
        for (final PlacementRule rule in PlacementRule.listed(pack, row[list], <Object>['floatingChildBiomes', i, list])) {
          rules.add((file, rule));
        }
      }
      final String biome = 'biomes/${row['biome']}.json';
      if (top == 'REPLACE' || biome == file || !pack.files.containsKey(biome)) continue;
      if (!flagOr(row['inheritObjects'], IrisFloatingChildBiomes.inheritObjects)) continue;
      try {
        for (final PlacementRule rule in PlacementRule.listed(pack, pack.read(biome)['objects'], const <Object>['objects'])) {
          if (rule.onSurface) rules.add((biome, rule));
        }
      } on FormatException {
        // The health report says what is wrong with it.
      }
    }
    return rules;
  }

  static AreaObject _object(ResourceIndex index, String owner, double share, PlacementRule rule, String key) {
    final String name = key.split('#').first;
    final String file = targetPath('objects', name) ?? 'objects/$name.iob';
    final int? variant = key.contains('#') ? int.tryParse(key.split('#').last) : null;
    return AreaObject._(owner, index.names.of(owner).full, share, rule, key, file, index.names.of(file).full, variant,
        variant == null && file.startsWith('procedural/') ? index.variantsOf(file) : 1,
        missing: !index.pack.files.containsKey(file));
  }
}

enum AreaOrder { object, size, owner, chance, density, share }

/// [rows] by one column, what is unknown last. Rows that are the same there go by their name.
List<AreaObject> sortArea(List<AreaObject> rows, AreaOrder order, {bool down = false, required SizeOf size}) {
  int volume(AreaObject row) => switch (size(row)) {
    (final int width, final int height, final int depth) => width * height * depth,
    null => -1,
  };
  final Map<AreaObject, num> numbers = <AreaObject, num>{
    if (order != AreaOrder.object && order != AreaOrder.owner)
      for (final AreaObject row in rows)
        row: switch (order) {
          AreaOrder.size => volume(row),
          AreaOrder.chance => row.chance,
          AreaOrder.density => row.density,
          _ => row.share,
        },
  };
  int names(AreaObject a, AreaObject b) => a._order.compareTo(b._order);
  int owners(AreaObject a, AreaObject b) {
    final int titles = a.ownerTitle.compareTo(b.ownerTitle);
    return titles == 0 ? a.owner.compareTo(b.owner) : titles;
  }

  return <AreaObject>[...rows]..sort((AreaObject a, AreaObject b) {
    if (order == AreaOrder.object) return down ? names(b, a) : names(a, b);
    final num? x = numbers[a], y = numbers[b];
    if (x != y && (x == -1 || y == -1)) return x == -1 ? 1 : -1;
    final int first = x == null || y == null ? owners(a, b) : x.compareTo(y);
    return first == 0 ? names(a, b) : down ? -first : first;
  });
}

/// The [rows] that have every word of [term] in the names or keys of the object and its owner.
List<AreaObject> findArea(List<AreaObject> rows, String term) {
  final List<String> words = <String>[
    for (final String word in term.split(' '))
      if (ProjectSearch.normalize(word) case final String text when text.isNotEmpty) text,
  ];
  if (words.isEmpty) return rows;
  return <AreaObject>[
    for (final AreaObject row in rows)
      if (words.every(row._text.contains)) row,
  ];
}

/// [rows] as a table that spreadsheets open.
String areaTable(List<AreaObject> rows, {required SizeOf size}) {
  final StringBuffer out = StringBuffer();
  void line(List<Object> cells) => out
    ..write(cells.map((Object cell) => _cell('$cell')).join(','))
    ..write('\r\n');
  line(const <Object>[
    'Object', 'Name', 'Width', 'Height', 'Depth', 'Variants', //
    'Placed by', 'Name of the owner', 'Placement', 'Chance', 'Density', 'Share of the area',
  ]);
  for (final AreaObject row in rows) {
    final (int, int, int)? known = size(row);
    line(<Object>[
      row.variant == null ? row.file : '${row.file}#${row.variant}', row.title, //
      known?.$1 ?? '', known?.$2 ?? '', known?.$3 ?? '', row.variants,
      row.owner, row.ownerTitle, settingTitle(row.trail), _number(row.chance), row.density, _number(row.share),
    ]);
  }
  return out.toString();
}

/// A browser writes whole numbers without a point, the desktop does the same here.
String _number(double value) => value == value.roundToDouble() ? '${value.round()}' : '$value';

String _cell(String text) => text.contains(RegExp(r'[",\r\n]')) ? '"${text.replaceAll('"', '""')}"' : text;
