part of 'recipes.dart';

/// What a structure builds itself from its [layout]: its wall, rooms and corridors by their shape, and
/// saved objects joined at their doors.
List<(String, Model Function())> layoutSketches(Pack pack, Json layout, int seed) {
  final LayoutObjects objects = LayoutObjects(pack);
  final _LayoutSketch sketch = _LayoutSketch(
    pack,
    seed,
    <String, dynamic>{'materials': _cottage()['materials'], 'themes': <Json>[?objects.themeOf(layout, seed)]},
  );
  Json? part(String type, Object? entry) => snippetEntry(pack, 'snippet/$type', entry) ?? (entry is Json ? entry : null);
  final List<(String, Model Function())> found = <(String, Model Function())>[
    for (final String kind in const <String>['compound', 'town'])
      if (layout[kind] case final Json site)
        if (part('layout-wall', site['wall']) case final Json wall) ('wall', () => sketch.wall(wall)),
  ];
  if (layout['dungeon'] case final Json dungeon) {
    if (dungeon['route'] case final List<dynamic> route) {
      for (final stage in route.whereType<Json>()) {
        if (part('dungeon-room',stage['chamber'] ?? const <String,dynamic>{}) case final Json room) {
          found.add(('${stage['id']} · ${room['shape'] ?? IrisDungeonRoom.shape}', () => sketch.chamber(room)));
        }
      }
    }
    for (final Object? entry in <Object?>[...dungeon['chambers'] as List<dynamic>? ?? const <dynamic>[], ?dungeon['endChamber']]) {
      if (part('dungeon-room', entry) case final Json room) {
        found.add(('${room['shape'] ?? IrisDungeonRoom.shape}', () => sketch.chamber(room)));
      }
    }
    for (final Object? entry in dungeon['corridors'] as List<dynamic>? ?? const <dynamic>[]) {
      if (part('dungeon-corridor', entry) case final Json corridor) {
        found.add(('${corridor['style'] ?? IrisDungeonCorridor.style}', () => sketch.corridor(corridor)));
      }
    }
  }
  if (layout['assembly'] case final Json assembly
      when objects.keys(<String, dynamic>{'start': assembly['start']}).any((String key) => pack.files.containsKey(targetPath('objects', key)))) {
    found.add(('assembly', () {
      final List<StructureStep> joined = objects.joined(layout, seed);
      return StructureReplay(joined, '').model(joined.length - 1);
    }));
  }
  return found;
}

/// The floor of a room seen from above, with its far end first.
class _RoomPlan {
  final int width, depth;
  final Set<(int, int)> open;

  /// Blocks the ground is raised by.
  final Map<(int, int), int> raised;
  final Set<(int, int)> pillars, maze;
  final _Basin? basin;
  final _Walk? gallery;
  const _RoomPlan(
    this.width,
    this.depth,
    this.open, {
    this.basin,
    this.gallery,
    this.raised = const <(int, int), int>{},
    this.pillars = const <(int, int)>{},
    this.maze = const <(int, int)>{},
  });

  _RoomPlan.plain(int width, int depth)
    : this(width, depth, <(int, int)>{
        for (int x = 0; x < width; x++)
          for (int z = 0; z < depth; z++) (x, z),
      });

  factory _RoomPlan.of(Json room, int width, int depth, int height, math.Random random) {
    final Object shape = room['shape'] ?? IrisDungeonRoom.shape;
    final int least = math.min(width, depth), seed = random.nextInt(_seeds);
    double offX(num x) => (x - (width - 1) / 2).abs();
    double offZ(num z) => (z - (depth - 1) / 2).abs();
    double round(int x, int z, [int less = 0]) =>
        math.pow(offX(x) / (width / 2 - less), 2) + math.pow(offZ(z) / (depth / 2 - less), 2).toDouble();
    int arm(int side) {
      final int arm = math.min(side, math.max(IrisDungeonCorridor.width.round() + 2, (side * .45).round()));
      return (side - arm).isEven ? arm : arm + 1;
    }

    final int walk = math.max(3, (least * .24).round());
    bool isCore(int x, int z) => shape == 'RING' && least - 2 * walk >= 3 && round(x, z, walk) <= 1.08;
    bool isOpen(int x, int z) {
      final int corner = math.min(x, width - 1 - x) + math.min(z, depth - 1 - z);
      return switch (shape) {
        'OCTAGON' => corner >= (least * .29).round(),
        'ROUND' => round(x, z) <= 1.08,
        'RING' => round(x, z) <= 1.08 && !isCore(x, z),
        'CROSS' => offX(x) <= (arm(width) - 1) / 2 || offZ(z) <= (arm(depth) - 1) / 2,
        'APSE' when z < least / 2 => math.sqrt(math.pow(offX(x) / (width / 2), 2) + math.pow((least / 2 - z - .5) / (least / 2), 2)) <= 1.04,
        'CAVERN' => round(x, z) <= .75 + .5 * _patches(x, 0, z, 4, seed),
        'RECTANGLE' || 'HALL' || 'LABYRINTH' || _ => !flagOr(room['rough'], IrisDungeonRoom.rough) || corner > 0,
      };
    }

    final Set<(int, int)> maze = shape == 'LABYRINTH' ? _mazeOf(width, depth, random) : const <(int, int)>{};
    Set<(int, int)> open = <(int, int)>{
      for (int x = 0; x < width; x++)
        for (int z = 0; z < depth; z++)
          if (isOpen(x, z) && !maze.contains((x, z))) (x, z),
    };
    int of(String name, num usual) => recipeValue(room[name], 0, fallback: usual, random: random).round();
    final int dais = shape == 'LABYRINTH' ? 0 : of('dais', 0);
    final int platform = dais == 0 ? 0 : (depth / 3).clamp(3, 6).round() + dais - 1;
    final Map<(int, int), int> raised = <(int, int), int>{
      for (final (int x, int z) in open)
        if (z < platform)
          (x, z): math.min(dais, platform - z)
        else if (shape == 'CAVERN' && offX(x) > 1 && _patches(x, 0, z, 3, seed + 1) > .62)
          (x, z): 1,
    };
    final Set<(int, int)> core = <(int, int)>{
      for (int x = 0; x < width; x++)
        for (int z = 0; z < depth; z++)
          if (isCore(x, z)) (x, z),
    };
    final bool grown = shape == 'CAVERN';
    final int wide = maze.isEmpty && !grown && flagOr(room['gallery'], IrisDungeonRoom.gallery) ? _Walk.widthIn(width, depth, height) : 0;
    _Basin? basin;
    if (room['basin'] case final Json design when maze.isEmpty) {
      final Set<(int, int)> level = <(int, int)>{...open, ...core}..removeWhere(((int, int) at) => at.$2 < platform || !grown && raised.containsKey(at));
      basin = _Basin.of(design, level, core, least: wide == 0 ? 0 : wide + 1, grown: grown, seed: seed + 2, random: random);
      if (basin case final _Basin found) {
        open = <(int, int)>{...open, ...core};
        raised.removeWhere(((int, int) at, int _) => found.depths.containsKey(at));
      }
    }
    final Set<(int, int)> flat = <(int, int)>{
      for (final (int, int) at in open)
        if (!raised.containsKey(at) && !(basin?.depths.containsKey(at) ?? false) && !(basin?.rails.contains(at) ?? false)) at,
    };
    final _Walk? gallery = wide > 0 ? _Walk.of(width, depth, height, open, core, flat, random) : null;
    final bool hall = shape == 'HALL' || shape == 'APSE';
    final int step = room['pillars'] == null ? 4 : of('pillars', 0) + 1;
    final Set<(int, int)> pillars = <(int, int)>{};
    final int free = depth - platform;
    if (step > 1 && maze.isEmpty && (room['pillars'] != null || hall)) {
      final int first = room['pillars'] == null ? math.max(3, (width / 4).round()) : math.max((step / 2).ceil(), 2);
      for (int aside = first; aside < width / 2; aside += room['pillars'] == null ? width : step) {
        for (int along = (step / 2).floor(); along < free / 2; along += step) {
          for (final (int x, int z) in <(int, int)>[
            for (final int left in <int>[(width - 1) ~/ 2 - aside, width ~/ 2 + aside])
              for (final int back in <int>[platform + (free - 1) ~/ 2 - along, platform + free ~/ 2 + along]) (left, back),
          ]) {
            final bool clear = <(int, int)>[
              for (int nearX = -1; nearX <= 1; nearX++)
                for (int nearZ = -1; nearZ <= 1; nearZ++) (x + nearX, z + nearZ),
            ].every(open.contains);
            if (clear && !raised.containsKey((x, z)) && !(basin?.deck.contains((x, z)) ?? false)) pillars.add((x, z));
          }
        }
      }
    }
    // A pillar goes through the walk only at its edge.
    pillars.removeWhere(((int, int) at) => gallery != null && (gallery.takes(at) || gallery.deck.contains(at) && !gallery.rim.contains(at)));
    return _RoomPlan(width, depth, open, basin: basin, gallery: gallery, raised: raised, pillars: pillars, maze: maze);
  }

  /// The walls of a maze whose ways are two blocks wide, with a clearing in a large one.
  static Set<(int, int)> _mazeOf(int width, int depth, math.Random random) {
    final int across = (width + 1) ~/ 3, along = (depth + 1) ~/ 3;
    final Set<(int, int)> walls = <(int, int)>{
      for (int x = 0; x < width; x++)
        for (int z = 0; z < depth; z++)
          if (x % 3 == 2 && x < across * 3 - 1 || z % 3 == 2 && z < along * 3 - 1) (x, z),
    };
    final List<(int, int)> way = <(int, int)>[(across ~/ 2, along - 1)];
    final Set<(int, int)> seen = <(int, int)>{...way};
    while (way.isNotEmpty) {
      final (int x, int z) = way.last;
      final List<(int, int)> next = <(int, int)>[
        for (final (int toX, int toZ) in _sides)
          if (x + toX >= 0 && x + toX < across && z + toZ >= 0 && z + toZ < along && !seen.contains((x + toX, z + toZ))) (toX, toZ),
      ];
      if (next.isEmpty) {
        way.removeLast();
        continue;
      }
      final (int toX, int toZ) = next[random.nextInt(next.length)];
      for (int side = 0; side < 2; side++) {
        walls.remove((3 * x + (toX == 0 ? side : toX > 0 ? 2 : -1), 3 * z + (toZ == 0 ? side : toZ > 0 ? 2 : -1)));
      }
      seen.add((x + toX, z + toZ));
      way.add((x + toX, z + toZ));
    }
    if (across >= 7 && along >= 7) {
      walls.removeWhere(((int, int) at) => (at.$1 - (width - 1) / 2).abs() < 4 && (at.$2 - (depth - 1) / 2).abs() < 4);
    }
    return walls;
  }

  int groundAt(int x, int z) => raised[(x, z)] ?? -(basin?.depths[(x, z)] ?? 0);

  /// Whether furniture fits there.
  bool isFree(int x, int z, {bool hangs = false}) =>
      open.contains((x, z)) &&
      !pillars.contains((x, z)) &&
      (hangs ? !(gallery?.deck.contains((x, z)) ?? false) : !(basin?.isShut(x, z) ?? false) && !(gallery?.takes((x, z)) ?? false));

  /// The lowest block of the ground there, which closes the sides of a basin.
  int lowAt(int x, int z) => <int>[
    0,
    groundAt(x, z),
    if (basin != null)
      for (final (int toX, int toZ) in _sides)
        if (open.contains((x + toX, z + toZ))) groundAt(x + toX, z + toZ),
  ].reduce(math.min) - 1;

  bool isInlaid(int x, int z) => !(basin?.grown ?? true) && basin!.isRim(x, z);

  /// Whether a wall stands there that is behind or left of open floor.
  bool isWall(int x, int z) =>
      !open.contains((x, z)) &&
      !maze.contains((x, z)) &&
      (open.contains((x + 1, z)) || open.contains((x, z + 1)) || open.contains((x + 1, z + 1)));
}

/// Draws what a layout builds without an object of the pack, painted with one of its themes.
class _LayoutSketch {
  static const int _run = 8, _stretch = 15;
  final Pack pack;
  final int seed;
  final Json _paint;
  final math.Random _random;
  _LayoutSketch(this.pack, this.seed, this._paint) : _random = math.Random(seed);

  late final Json? _theme = () {
    final List<Json> themes = <Json>[
      for (final Object? theme in _paint['themes'] as List<dynamic>? ?? const <dynamic>[])
        ...snippetEntries(pack, 'snippet/procedural-theme', theme),
    ];
    return themes.isEmpty ? null : themes[_random.nextInt(themes.length)];
  }();

  late final Set<Object?> _painted = <Object?>{
    for (final Object? entry in (_theme ?? _paint)['materials'] as List<dynamic>? ?? const <dynamic>[])
      for (final Json material in snippetEntries(pack, 'snippet/procedural-material', entry)) material['role'],
  };

  bool _suits(Object? when) => when is! Json || when['theme'] == null || when['theme'] == _theme?['name'];

  /// The first of the roles that the theme paints.
  String _role(List<String> roles) => roles.firstWhere(_painted.contains, orElse: () => roles.last);

  int _whole(Object? value, num usual) => recipeValue(value, 0, fallback: usual, random: _random).round();

  Model _model(List<Json> parts, [List<Json> materials = const <Json>[]]) => Growth(
    pack,
    Recipe(Schemas.copy(<String, dynamic>{
      'materials': <Object?>[
        for (final Object? entry in _paint['materials'] as List<dynamic>? ?? const <dynamic>[])
          for (final Json material in snippetEntries(pack, 'snippet/procedural-material', entry))
            if (materials.every((Json own) => own['role'] != material['role'])) material,
        ...materials,
      ],
      'themes': <Json>[?_theme],
      'parts': parts,
    }) as Json),
    seed,
    0,
  ).model();

  static Json _block(int x, int y, int z, String role, {String? form, int turn = 0, bool upper = false}) => <String, dynamic>{
    'right': x, 'up': y, 'out': z, 'role': role, 'form': ?form, if (turn != 0) 'turn': turn, if (upper) 'upper': upper, //
  };
  static Json _fixture(int x, int y, int z, String block) => <String, dynamic>{
    'right': x, 'up': y, 'out': z, 'fixture': <String, dynamic>{'block': block}, //
  };

  /// A stretch of wall with a gate between two towers, seen from outside.
  Model wall(Json wall) {
    final bool palisade = wall['kind'] == 'PALISADE';
    final int height = wall['height'] as int? ?? IrisLayoutWall.height, thick = wall['thickness'] as int? ?? IrisLayoutWall.thickness;
    final Object tops = wall['battlements'] ?? IrisLayoutWall.battlements;
    final bool hangs = !palisade && flagOr(wall['overhang'], IrisLayoutWall.overhang);
    final Json towers = wall['towers'] as Json? ?? const <String, dynamic>{}, gates = wall['gates'] as Json? ?? const <String, dynamic>{};
    final Object plan = towers['shape'] ?? IrisWallTowers.shape;
    final int wide = plan == 'NONE' ? 1 : _whole(towers['width'], IrisWallTowers.width) ~/ 2 * 2 + 1;
    final int gate = gates['width'] as int? ?? IrisWallGates.width, end = 2 * (wide ~/ 2 + _run) + gate;
    final int gateFrom = wide ~/ 2 + _run, gateTop = math.min(height - 2, gate + 2), front = thick - 1;
    final String stone = '${wall['role'] ?? IrisLayoutWall.role}';
    final String trim = _painted.contains('$stone-trim') ? '$stone-trim' : 'wall-trim';
    final String floor = _painted.contains('$stone-floor') ? '$stone-floor' : 'wall-floor';
    bool isMerlon(int at) => (at - (at >= gateFrom ? gateFrom : 0)) % 3 != 2;
    final List<Json> blocks = <Json>[
      for (int x = 0; x < end; x++) ...<Json>[
        for (int z = 0; z < thick; z++)
          for (int y = 0; y <= height; y++)
            if (x < gateFrom || x >= gateFrom + gate || y > gateTop || y == 0)
              if (!palisade || z == front || y == height || z == 0 && x % 4 == 0)
                _block(x, y, z, y == 0 ? trim : y == height && (palisade ? z < front : thick > 1) ? floor : stone),
        if (hangs) _block(x, height, thick, trim, form: 'STAIRS', upper: true),
        if (palisade)
          for (int up = 1; up <= 2 + x % 2; up++) _block(x, height + up, front, stone, form: up == 2 + x % 2 ? 'WALL' : null)
        else ...<Json>[
          _block(x, height + 1, hangs ? thick : front, stone),
          if (tops != 'NONE' && isMerlon(x)) ...<Json>[
            _block(x, height + 2, hangs ? thick : front, stone),
            if (tops == 'POINTED') _block(x, height + 3, hangs ? thick : front, stone, form: 'STAIRS', turn: isMerlon(x + 1) ? 90 : 270),
            if (tops == 'SPIKED') _block(x, height + 3, hangs ? thick : front, _role(<String>['finial', 'fence', 'frame', trim]), form: 'FENCE'),
          ],
        ],
      ],
      for (final int side in <int>[0, 1])
        if (gate > 1) _block(gateFrom + side * (gate - 1), gateTop, front, trim, form: 'STAIRS', turn: side == 0 ? 270 : 90, upper: true),
    ];
    final List<Json> roofs = <Json>[
      for (final Json roof in (towers['roofs'] as List<dynamic>? ?? const <dynamic>[]).whereType<Json>())
        if (_suits(roof['when'])) Json.of(roof)..remove('when'),
    ];
    final int rise = _whole(towers['rise'], IrisWallTowers.rise);
    return _model(
      <Json>[
        <String, dynamic>{'blocks': blocks},
        if (plan != 'NONE')
          for (final int x in <int>[0, end - 1])
            <String, dynamic>{
              'role': stone,
              'offset': <String, dynamic>{'x': x, 'z': front ~/ 2},
              'box': <String, dynamic>{'width': wide, 'depth': wide, 'height': height + rise + 1, 'walls': 1, 'lid': true, 'round': plan == 'ROUND'},
              'children': <Json>[
                <String, dynamic>{
                  'roof': <String, dynamic>{
                    ...roofs.isEmpty ? <String, dynamic>{'shape': 'FLAT', 'battlements': tops != 'NONE'} : roofs[_random.nextInt(roofs.length)],
                    'round': plan == 'ROUND',
                  },
                },
              ],
            },
      ],
      <Json>[
        for (final String role in <String>[stone, 'wall', 'upper', 'gable'])
          <String, dynamic>{'role': role, 'takes': stone, ..._palette(wall['blocks'], palisade ? 'spruce_log' : 'stone_bricks')},
        <String, dynamic>{'role': 'wall-trim', ..._palette(wall['trim'] ?? wall['blocks'], palisade ? 'cobblestone' : 'stone_bricks')},
        <String, dynamic>{'role': 'wall-floor', ..._palette(wall['floor'] ?? wall['blocks'], palisade ? 'spruce_planks' : 'stone_bricks')},
      ],
    );
  }

  static Json _palette(Object? palette, String usual) =>
      palette == null ? <String, dynamic>{'block': 'minecraft:$usual'} : <String, dynamic>{'palette': palette};

  /// A room of a dungeon with its furniture, open to the front and the right.
  Model chamber(Json given) {
    final Json room = <String, dynamic>{
      ...given,
      'basin': snippetEntry(pack, 'snippet/dungeon-basin', given['basin']) ?? given['basin'],
    };
    int size(String name, List<num> usual) =>
        recipeValue(room[name] ?? usual, 0, fallback: usual.first, random: _random).round().clamp(3, PackLimits.MAX_DUNGEON_ROOM_SIZE);
    final int height = size('height', IrisDungeonRoom.height);
    final _RoomPlan plan = _RoomPlan.of(room, size('width', IrisDungeonRoom.width), size('length', IrisDungeonRoom.length), height, _random);
    final _Furnished shown = _Furnished(plan, height);
    final List<Json> built = <Json>[
      for (final (int x, int z) in plan.pillars)
        for (int y = plan.groundAt(x, z); y < height; y++) _block(x, y, z, _role(<String>['pillar', 'trim', 'wall'])),
      // A maze is as high as the room, which would hide its ways.
      for (final (int x, int z) in plan.maze)
        for (int y = 0; y < 2; y++) _block(x, y, z, _role(<String>['maze', 'wall'])),
      ..._ceiling(room['ceiling'], plan, height),
      if (plan.basin case final _Basin basin) ..._sunken(basin, plan),
      if (plan.gallery case final _Walk walk) ..._gallery(walk, plan),
    ];
    if (built.isNotEmpty) shown.parts.add(<String, dynamic>{'blocks': built});
    for (final Object? piece in room['furniture'] as List<dynamic>? ?? const <dynamic>[]) {
      for (final Json furniture in snippetEntries(pack, 'snippet/procedural-furniture', piece)) {
        shown.add(furniture, _random);
      }
    }
    return shown.hung(_Samples._joined(_model(shown.parts)));
  }

  /// What fills a basin and leads over and into it.
  Iterable<Json> _sunken(_Basin basin, _RoomPlan plan) sync* {
    final String boards = _role(<String>[if (!basin.isHot) ...<String>['boards', 'door'], 'trim', 'wall']);
    final String rail = _role(<String>[if (!basin.isHot) ...<String>['fence', 'frame'], 'trim', 'wall']);
    if (basin.fluid case final String fluid) {
      for (final MapEntry<(int, int), int>(key: (int x, int z), value: int deep) in basin.depths.entries) {
        for (int y = -deep; y < (basin.deck.contains((x, z)) ? -1 : 0); y++) {
          if (!plan.pillars.contains((x, z))) yield _fixture(x, y, z, fluid);
        }
      }
    }
    for (final (int x, int z) in basin.deck) {
      yield _block(x, -1, z, boards);
    }
    for (final (int x, int z) in basin.rails) {
      if (!plan.pillars.contains((x, z))) yield _block(x, 0, z, rail, form: basin.isHot ? 'WALL' : 'FENCE');
    }
    if (basin.ladder case (final int x, final int z)) {
      for (int y = plan.groundAt(x, z); y < 0; y++) {
        yield _fixture(x, y, z, 'minecraft:ladder[facing=south]');
      }
    }
  }

  /// The far part of a ceiling that is not level, so that its shape shows where it is cut.
  Iterable<Json> _ceiling(Object? ceiling, _RoomPlan plan, int height) sync* {
    if (ceiling == null || ceiling == 'FLAT') return;
    final int spring = (height * .45).round(), noise = _random.nextInt(_seeds);
    final String lining = _role(<String>['ceiling', 'wall']);
    int top(int x, int z) {
      final double aside = (x - (plan.width - 1) / 2) / (plan.width / 2), ahead = (z - (plan.depth - 1) / 2) / (plan.depth / 2);
      double curved(double off) => spring + (height - spring) * math.sqrt(math.max(0, 1 - off));
      return switch (ceiling) {
        'VAULT' => curved(aside * aside),
        'DOME' => curved(aside * aside + ahead * ahead),
        'ROCK' => height * (1 - .4 * math.max(0, _patches(x, 0, z, 3, noise) - .35) / .65),
        'FLAT' || 'BEAMS' || _ => height.toDouble(),
      }.round();
    }

    final int deep = ceiling == 'DOME' ? (plan.depth + 1) ~/ 2 : math.max(3, plan.depth ~/ 3);
    for (final (int x, int z) in plan.open) {
      if (z >= deep) continue;
      if (ceiling == 'BEAMS') {
        if ((z - plan.depth ~/ 2) % 3 == 0) yield _block(x, height - 1, z, _role(<String>['frame', 'trim', 'wall']));
        continue;
      }
      int high = top(x, z);
      for (final (int toX, int toZ) in _sides) {
        if (plan.open.contains((x + toX, z + toZ))) high = math.max(high, top(x + toX, z + toZ));
      }
      for (int y = top(x, z); y <= high; y++) {
        yield _block(x, y, z, lining);
      }
    }
  }

  /// A stretch of corridor between two rooms, open to the front.
  Model corridor(Json corridor) {
    final Object style = corridor['style'] ?? IrisDungeonCorridor.style;
    final int wide = _whole(corridor['width'], IrisDungeonCorridor.width).clamp(style == 'CANAL' ? 3 : 1, IrisDungeonCorridor.widthRange.max).toInt();
    final int height = _whole(corridor['height'], IrisDungeonCorridor.height);
    final int supports = corridor['supports'] as int? ?? IrisDungeonCorridor.supports;
    final double doors = (corridor['doors'] as num? ?? IrisDungeonCorridor.doors).toDouble();
    final double strays = style == 'CANAL' || style == 'CHASM' ? 0 : (corridor['wander'] as num? ?? IrisDungeonCorridor.wander).toDouble();
    final bool railed = strays == 0 && _random.nextDouble() < (corridor['rails'] as num? ?? IrisDungeonCorridor.rails);
    final int noise = _random.nextInt(_seeds);
    final String wall = 'wall', floor = _role(<String>['floor', 'wall']), trim = _role(<String>['trim', 'wall']);
    final String frame = _role(<String>['frame', 'trim', 'wall']), path = _role(<String>['path', 'floor', 'wall']);
    // The water of a canal and the cleft under a bridge.
    final int walk = wide >= 6 ? 2 : 1, cleftFrom = 4, cleftTo = _stretch - 5, deep = height + 3;
    int strayed(int x) => (5 * strays * math.sin(2 * math.pi * x / _stretch)).round();
    final List<Json> blocks = <Json>[];
    void put(int x, int y, int z, String role, {String? form, int turn = 0, bool upper = false}) =>
        blocks.add(_block(x, y, z + strayed(x), role, form: form, turn: turn, upper: upper));
    for (int x = 0; x < _stretch; x++) {
      final bool cleft = style == 'CHASM' && x >= cleftFrom && x < cleftTo;
      final bool framed = supports > 0 && style != 'BURROW' && x % supports == supports ~/ 2 && !cleft;
      if (cleft) {
        final String rock = _role(<String>['rock', 'wall']);
        for (int z = 0; z < wide; z++) {
          put(x, -1, z, _role(<String>['boards', 'door', 'floor', 'wall']));
        }
        for (final int z in <int>[0, wide - 1]) {
          put(x, 0, z, _role(<String>['fence', 'frame', 'wall']), form: 'FENCE');
        }
        for (int y = -deep; y < height; y++) {
          put(x, y, -3, rock);
        }
        for (int z = -2; z < wide + 2; z++) {
          put(x, -deep, z, rock);
          if (corridor['fluid'] case final String fluid) blocks.add(_fixture(x, 1 - deep, z, fluid));
        }
        continue;
      }
      for (int z = -1; z < wide; z++) {
        if (style == 'BURROW') {
          // Round, with bumps along the walls.
          final double aside = ((z + .5) - wide / 2) / (wide / 2);
          final int low = (height / 2 * (1 - math.sqrt(math.max(0, 1 - aside * aside)))).round(), bump = _patches(x, 0, z, 3, noise) > .6 ? 1 : 0;
          for (int y = -1; y < low + (z < wide ~/ 2 ? bump : 0); y++) {
            put(x, y, z, z < 0 ? wall : _painted.contains('path') ? path : floor);
          }
          for (int y = height - low - bump; y <= height && z < wide ~/ 2; y++) {
            put(x, y, z, z < 0 ? wall : _role(<String>['ceiling', 'wall']));
          }
          if (z < 0) {
            for (int y = low; y < height; y++) {
              put(x, y, z, wall);
            }
          }
          continue;
        }
        final bool water = style == 'CANAL' && z >= walk && z < wide - walk;
        final bool bridge = water && x % 8 == 4;
        if (z < 0) {
          final bool rough = style == 'TUNNEL' && !framed;
          for (int y = -1; y < height; y++) {
            put(x, y, rough && y > 0 && _patches(x, y, 0, 3, noise) > .5 ? -2 : -1, framed ? (style == 'TUNNEL' ? frame : trim) : wall);
          }
        } else if (water && !bridge) {
          put(x, -2, z, floor);
          blocks.add(_fixture(x, -1, z, '${corridor['fluid'] ?? 'minecraft:water'}'));
        } else {
          final bool beside = style == 'CANAL' && (bridge || z == walk - 1 || z == wide - walk);
          final bool trodden = style == 'TUNNEL' && _patches(x, 0, z, 3, noise) < .45;
          put(x, -1, z, beside ? trim : trodden ? path : floor);
        }
      }
      if (framed) {
        final String rib = style == 'TUNNEL' ? frame : trim;
        for (int y = 0; y < height; y++) {
          put(x, y, wide, rib);
        }
        for (int z = -1; z <= wide; z++) {
          put(x, height, z, rib);
        }
      } else {
        put(x, height, -1, style == 'TUNNEL' ? wall : _role(<String>['ceiling', 'wall']));
      }
      if (railed) blocks.add(_fixture(x, 0, wide ~/ 2, 'minecraft:rail[shape=east_west]'));
    }
    // The wall of the room it leads to.
    final int way = wide ~/ 2;
    for (int z = -1; z <= wide; z++) {
      for (int y = -1; y <= height; y++) {
        if (y < 0 || doors == 0 ? y < 0 || y == height || z < 0 || z == wide : z != way || y > 1) put(-1, y, z, y < 0 ? floor : trim);
      }
    }
    if (doors > 0) {
      for (int up = 0; up < 2; up++) {
        put(-1, up, way, _role(<String>['door', 'frame']), form: 'DOOR', turn: 90, upper: up == 1);
      }
    }
    return _Samples._joined(_model(<Json>[<String, dynamic>{'blocks': blocks}]));
  }
}
