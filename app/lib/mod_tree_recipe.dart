/// Writes trees of a mod as recipes of Iris, whole ones where they come out alike.
library;

import 'dart:math' as math;

import 'atlas.dart' show Json;
import 'mod_json.dart';
import 'mod_tree_bake.dart';
import 'mod_tree_trunks.dart';
import 'mod_tree_world.dart';
import 'mod_values.dart';

const String _wood = 'wood', _leaves = 'leaves', _soil = 'soil';

/// How often a tree is grown to learn the shapes of its crown, and how many of them a recipe may have.
const int _grown = 320, _mostShapes = 6;

/// The patches of [litter] as decorations of a recipe. Null when their blocks depend on more than a chance.
List<Json>? groundCover(List<Json> litter) {
  try {
    final List<Json> covers = <Json>[
      for (final Json trim in litter)
        if (_cover(trim) case final Json cover) cover,
    ]..sort((Json a, Json b) => (a['radius'] as double).compareTo(b['radius'] as double));
    // Iris measures from everything on the ground, so from the patch before too.
    double before = 0;
    for (final Json each in covers) {
      final double radius = each['radius'] as double;
      each['radius'] = _short(math.max(1, radius - before));
      before = radius.floorToDouble();
    }
    return covers;
  } on Refusal {
    return null;
  }
}

Json? _cover(Json trim) {
  final int radius = wholeOf(trim['radius'], 2), height = wholeOf(trim['height'], 1), tries = wholeOf(trim['tries'], 128);
  if (height < 1 || tries < 1) return null;
  final int across = radius * 2 + 1;
  // A try hits a column of flat ground at one height out of all that it rolls.
  final double once = 1 / (across * across * (height * 2 + 1));
  return <String, dynamic>{
    'at': 'GROUND',
    'palette': <String, dynamic>{'palette': irisPalette(trim['block_state_provider'])},
    // The circle that is as large as the square of Minecraft.
    'radius': _short(math.sqrt(across * across / math.pi)),
    'chance': _short(1 - math.pow(1 - once, tries).toDouble()),
  };
}

double _short(double value) => (value * 1000).round() / 1000;

/// A recipe that sets one of the finished [trees] with [cover] around it.
Json coveredTrees(List<String> keys, List<GrownTree> trees, List<Json> cover, int seed) {
  final Map<int, List<int>> byDepth = <int, List<int>>{};
  for (final (int i, GrownTree each) in trees.indexed) {
    (byDepth[each.lowest] ??= <int>[]).add(i);
  }
  final (String wood, int wide) = _foot(trees);
  final String tree = wide == 0 ? _wood : 'tree';
  Json part(int lowest, List<int> which) => <String, dynamic>{
    'role': tree,
    'object': <String, dynamic>{'place': <String>[for (final int i in which) keys[i]]},
    if (lowest != 0) 'offset': <String, dynamic>{'y': lowest},
  };
  return <String, dynamic>{
    'seed': seed % 1000000,
    'variants': math.min(32, trees.length * 2),
    'rootRole': _wood,
    'materials': <Json>[
      <String, dynamic>{'role': tree, 'block': wood},
      if (wide > 0) <String, dynamic>{'role': _wood, 'block': wood},
    ],
    'parts': <Json>[
      if (byDepth.length == 1)
        part(byDepth.keys.single, byDepth.values.single)
      else
        <String, dynamic>{
          'choose': <Json>[
            for (final MapEntry<int, List<int>> each in byDepth.entries)
              <String, dynamic>{'weight': each.value.length, 'part': part(each.key, each.value)},
          ],
        },
      if (wide > 0)
        <String, dynamic>{
          'role': _wood,
          if (wide > 1) 'offset': <String, dynamic>{'x': 1, 'z': 1},
          'box': _box(wide, 1),
        },
    ],
    'decorations': cover,
  };
}

Json _box(int wide, Object high) => <String, dynamic>{'width': wide, 'depth': wide, 'height': high};

/// The log at the foot of all [trees] and how wide their trunk is there, 0 when they differ.
(String, int) _foot(List<GrownTree> trees) {
  String? wood;
  int? wide;
  for (final GrownTree tree in trees) {
    final Map<Spot, String> foot = <Spot, String>{
      for (final MapEntry<Spot, String> each in tree.blocks.entries)
        if (each.key.y == 0 && isTreeLog(each.value)) each.key: each.value,
    };
    final String? log = foot[Spot.origin];
    final int across = foot.length == 1 ? 1 : foot.length == 4 && foot.containsKey(Spot(1, 0, 1)) ? 2 : 0;
    if (log == null || across == 0 || foot.values.any((String each) => each != log) || (wood ?? log) != log || (wide ?? across) != across) {
      return (wood ?? log ?? tree.blocks.values.first, 0);
    }
    wood = log;
    wide = across;
  }
  return (wood!, wide!);
}

/// One layer of a crown: how far its disc reaches, and how often each corner past it is there.
typedef _Row = ({double disc, int corner, double chance});

/// [source] as a recipe of its own shapes, or null when Iris would draw something else.
Json? plainRecipe(TreeSource source, List<Json> cover, int seed) {
  final Json tree = source.tree;
  if (source.extras.isNotEmpty || typeOf(tree) != 'tree' || trunkName(tree['trunk_placer']) != 'straight' || tree['root_placer'] != null) return null;
  final List<Json>? wood = _blocks(tree['trunk_provider']), foliage = _blocks(tree['foliage_provider']);
  final List<Json>? hung = _vines(tree, wood ?? const <Json>[], foliage ?? const <Json>[]);
  if (hung == null || wood == null || foliage == null) return null;
  // Leaves of wood look like more trunk.
  if (foliage.any((Json each) => isTreeLog('${each['block']}'))) return null;
  final TreeSource bare = TreeSource(<String, dynamic>{...tree, 'decorators': const <Object?>[]}, ground: source.ground, tags: source.tags);
  final Map<String, List<Map<Spot, String>>> shapes = <String, List<Map<Spot, String>>>{};
  final Map<int, Map<String, int>> byHeight = <int, Map<String, int>>{};
  final Map<String, int> soils = <String, int>{};
  for (int i = 0; i < _grown; i++) {
    final GrownTree? grown = bare.grow(seed, i);
    if (grown == null) return null;
    int height = 0;
    while (isTreeLog(grown.blocks[Spot(0, height, 0)] ?? '')) {
      height++;
    }
    if (height == 0 || height > 60) return null;
    final Map<Spot, String> crown = <Spot, String>{};
    for (final MapEntry<Spot, String> each in grown.blocks.entries) {
      if (each.key.y < 0) {
        if (each.key != Spot(0, -1, 0)) return null;
        soils[each.value] = (soils[each.value] ?? 0) + 1;
      } else if (each.key.x != 0 || each.key.z != 0 || each.key.y >= height) {
        crown[each.key.by(0, -height, 0)] = each.value;
      }
    }
    final String shape = _outline(crown);
    (shapes[shape] ??= <Map<Spot, String>>[]).add(crown);
    if (shapes.length > _mostShapes) return null;
    final Map<String, int> here = byHeight[height] ??= <String, int>{};
    here[shape] = (here[shape] ?? 0) + 1;
  }
  // A crown that goes with the height of its trunk needs both from one roll.
  for (final Map<String, int> here in byHeight.values) {
    final int all = here.values.fold(0, (int sum, int each) => sum + each);
    if (all < 12) continue;
    double off = 0;
    for (final MapEntry<String, List<Map<Spot, String>>> each in shapes.entries) {
      off += ((here[each.key] ?? 0) / all - each.value.length / _grown).abs() / 2;
    }
    if (off > .2) return null;
  }
  final List<(int, List<Json>)> crowns = <(int, List<Json>)>[];
  for (final List<Map<Spot, String>> alike in shapes.values) {
    final List<Json>? parts = _crown(alike);
    if (parts == null) return null;
    crowns.add((math.max(1, (alike.length * 50 / _grown).round()), parts));
  }
  final int shared = crowns.fold<int>(0, (int all, (int, List<Json>) each) => all.gcd(each.$1));
  final Json placer = tree['trunk_placer'] as Json;
  final int least = wholeOf(placer['base_height']), first = wholeOf(placer['height_rand_a'], 0), second = wholeOf(placer['height_rand_b'], 0);
  final int most = math.max(first, second), more = math.min(first, second);
  final List<Json> crownParts = crowns.length == 1
      ? crowns.single.$2
      : <Json>[
          <String, dynamic>{
            'choose': <Json>[
              for (final (int weight, List<Json> parts) in crowns)
                <String, dynamic>{
                  'weight': weight ~/ shared,
                  'part': parts.length == 1 ? parts.single : <String, dynamic>{'children': parts},
                },
            ],
          },
        ];
  return <String, dynamic>{
    'seed': seed % 1000000,
    'variants': 16,
    'rootRole': _wood,
    if (crownParts.any((Json each) => each.isNotEmpty)) 'canopyRole': _leaves,
    if (most > 0)
      'params': <Json>[
        <String, dynamic>{'name': 'height', 'whole': true, 'value': <int>[least, least + most]},
      ],
    'materials': <Json>[
      _material(_wood, wood),
      if (crownParts.isNotEmpty) _material(_leaves, foliage),
      if (soils.isNotEmpty)
        _material(_soil, <Json>[
          for (final MapEntry<String, int> each in soils.entries) <String, dynamic>{'block': each.key, 'weight': each.value},
        ]),
    ],
    'parts': <Json>[
      if (soils.isNotEmpty)
        <String, dynamic>{'role': _soil, 'offset': <String, dynamic>{'y': -1}, 'box': _box(1, 1)},
      <String, dynamic>{
        'role': _wood,
        'box': _box(1, most == 0 ? least : <String, dynamic>{'param': 'height', if (more > 0) 'plus': <double>[-.49, more + .49]}),
        if (crownParts.isNotEmpty) 'children': crownParts,
      },
    ],
    if (hung.isNotEmpty || cover.isNotEmpty)
      'decorations': <Json>[
        for (final Json each in hung)
          if (each['length'] == null)
            each
          else
            <String, dynamic>{...each, 'chance': _besideChance(shapes.values.first.first, numberOf(each['chance']))},
        ...cover,
      ],
  };
}

/// The [chance] of a block beside [crown]. Minecraft rolls for every leaf that it touches, Iris once.
double _besideChance(Map<Spot, String> crown, double chance) {
  final Map<Spot, double> left = <Spot, double>{};
  for (final Spot leaf in crown.keys) {
    for (final Way way in Way.around) {
      final Spot at = leaf.to(way);
      if (!crown.containsKey(at)) left[at] = (left[at] ?? 1) * (1 - chance);
    }
  }
  return left.isEmpty ? chance : _short(1 - left.values.reduce((double sum, double each) => sum + each) / left.length);
}

Json _material(String role, List<Json> blocks) => <String, dynamic>{
  'role': role,
  if (blocks.length == 1)
    'block': stateText('${blocks.single['block']}', <String, String>{...?blocks.single['data'] as Map<String, String>?})
  else
    'palette': <String, dynamic>{'palette': blocks},
};

/// The blocks of a provider that only rolls dice. Leaves lose what Iris reckons for them.
List<Json>? _blocks(Object? provider) {
  if (!const <String>{'', 'simple', 'weighted'}.contains(providerType(provider))) return null;
  final List<Json> palette = irisPalette(provider);
  return <Json>[
    for (final Json entry in palette)
      <String, dynamic>{
        ...entry,
        if (entry['data'] case final Map<String, String> data)
          'data': <String, String>{
            for (final MapEntry<String, String> each in data.entries)
              if (!data.containsKey('distance') || !_reckoned.contains(each.key)) each.key: each.value,
          },
      }..removeWhere((String key, Object? value) => value is Map && value.isEmpty),
  ];
}

const Set<String> _reckoned = <String>{'distance', 'persistent', 'waterlogged'};

/// The vines of [tree] as decorations. Null when it has anything else on it.
List<Json>? _vines(Json tree, List<Json> wood, List<Json> foliage) {
  final List<Json> hung = <Json>[];
  for (final Object? trim in asList(tree['decorators'])) {
    final double chance = numberOf(asJson(trim)?['probability'], 1);
    switch (typeOf(trim)) {
      case 'trunk_vine':
        // Studio does not know whether vines hold on to the wood of a mod.
        if (wood.any((Json each) => namespaceOf('${each['block']}') != 'minecraft')) return null;
        hung.add(<String, dynamic>{'on': <String>[_wood], 'at': 'SIDE', 'block': 'minecraft:vine', 'chance': .667});
      case 'leave_vine':
        if (foliage.any((Json each) => !'${each['block']}'.endsWith('_leaves'))) return null;
        hung.add(<String, dynamic>{'on': <String>[_leaves], 'at': 'SIDE', 'block': 'minecraft:vine', 'chance': chance, 'length': 5});
      default:
        if (chance > 0) return null;
    }
  }
  return hung;
}

Map<int, List<Spot>> _layers(Iterable<Spot> crown) {
  final Map<int, List<Spot>> layers = <int, List<Spot>>{};
  for (final Spot at in crown) {
    (layers[at.y] ??= <Spot>[]).add(at);
  }
  return layers;
}

int _reach(List<Spot> layer) => layer.fold<int>(0, (int most, Spot at) => math.max(most, math.max(at.x.abs(), at.z.abs())));

/// The layers of a crown without their corners, which are often left to chance.
String _outline(Map<Spot, String> crown) {
  final Map<int, List<Spot>> layers = _layers(crown.keys);
  final List<int> heights = layers.keys.toList()..sort();
  return <String>[
    for (final int y in heights)
      if (_reach(layers[y]!) case final int reach)
        '$y:${(<int>[
          for (final Spot at in layers[y]!)
            if (reach == 0 || at.x.abs() != reach || at.z.abs() != reach) at.x * 64 + at.z,
        ]..sort()).join(',')}',
  ].join(' ');
}

/// The parts that draw what all of [alike] have in common, and their corners as often. Null when discs do not fit.
List<Json>? _crown(List<Map<Spot, String>> alike) {
  final Map<int, _Row> rows = <int, _Row>{};
  final Map<Spot, int> times = <Spot, int>{};
  for (final Map<Spot, String> each in alike) {
    for (final Spot at in each.keys) {
      times[at] = (times[at] ?? 0) + 1;
    }
  }
  _layers(times.keys).forEach((int y, List<Spot> layer) => rows[y] = _row(layer, times, alike.length));
  if (rows.isEmpty) return const <Json>[];
  if (rows.values.any((_Row row) => row.disc < 0)) return null;
  final int low = rows.keys.reduce(math.min), high = rows.keys.reduce(math.max);
  Json blob(double Function(_Row row) wide, {String? section, double density = 1}) {
    final List<double> widths = <double>[for (int y = low; y <= high; y++) rows.containsKey(y) ? wide(rows[y]!) : 0];
    final double most = widths.reduce(math.max);
    return <String, dynamic>{
      'role': _leaves,
      'at': 1,
      'mode': 'FILL',
      if (low != 0) 'offset': <String, dynamic>{'y': low},
      if (density < 1) 'density': density,
      'blob': <String, dynamic>{
        'radius': most,
        'height': high - low,
        'depth': 0,
        'section': ?section,
        if (widths.any((double each) => each != most))
          'profile': <List<double>>[
            for (final (int i, double each) in widths.indexed) <double>[_short((i + .5) / widths.length), _short(each / most)],
          ],
      },
    };
  }

  final Set<double> chances = <double>{for (final _Row row in rows.values) if (row.corner > 0) row.chance};
  return <Json>[
    if (rows.values.any((_Row row) => row.chance < 1)) blob((_Row row) => row.chance < 1 ? row.disc : 0),
    for (final double chance in chances) blob((_Row row) => row.chance == chance ? row.corner + .5 : 0, section: 'SQUARE', density: chance),
  ];
}

/// What [layer] looks like. A disc of -1 when it is none.
_Row _row(List<Spot> layer, Map<Spot, int> times, int all) {
  const _Row none = (disc: -1, corner: 0, chance: 0);
  final int reach = _reach(layer);
  bool corner(Spot at) => reach > 0 && at.x.abs() == reach && at.z.abs() == reach;
  final List<Spot> corners = layer.where(corner).toList(), disc = layer.where((Spot at) => !corner(at)).toList();
  // The trunk stands in the middle of the layers below its top.
  final bool trunk = layer.isNotEmpty && layer.first.y < 0;
  if (disc.any((Spot at) => times[at]! < all)) return none;
  int far = 0;
  for (final Spot at in disc) {
    far = math.max(far, at.x * at.x + at.z * at.z);
  }
  int inside = 0, next = 1 << 20;
  for (int x = -reach - 1; x <= reach + 1; x++) {
    for (int z = -reach - 1; z <= reach + 1; z++) {
      final int away = x * x + z * z;
      if (away <= far) {
        if (!trunk || away > 0) inside++;
      } else {
        next = math.min(next, away);
      }
    }
  }
  if (inside != disc.length) return none;
  double chance = 0;
  if (corners.isNotEmpty) {
    if (corners.length != 4) return none;
    final double seen = corners.fold<int>(0, (int sum, Spot at) => sum + times[at]!) / (4 * all);
    chance = seen > .97 ? 1 : seen > .3 && seen < .7 ? .5 : -1;
    if (chance < 0) return none;
  }
  return (disc: ((math.sqrt(far) + math.sqrt(next)) / 2 * 10).round() / 10, corner: corners.isEmpty ? 0 : reach, chance: chance);
}
