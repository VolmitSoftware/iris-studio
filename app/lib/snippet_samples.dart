part of 'recipes.dart';

final Map<String, Model Function(_Samples samples)> _sampled = <String, Model Function(_Samples samples)>{
  'procedural-part': (_Samples samples) =>
      samples.grown(<Json>[for (final Json part in samples.held) Json.of(part)..remove('when')..remove('chance')]),
  'procedural-drawing': (_Samples samples) => samples.grown(<Json>[<String, dynamic>{'drawing': samples.first}]),
  'procedural-material': (_Samples samples) => samples.block(),
  'procedural-theme': (_Samples samples) => samples.themed(),
  'procedural-room': (_Samples samples) => samples.room(samples.first),
  'procedural-furniture': (_Samples samples) => samples.room(<String, dynamic>{'furniture': samples.held}),
  'dungeon-room': (_Samples samples) => samples._layout.chamber(samples.first),
  'dungeon-corridor': (_Samples samples) => samples._layout.corridor(samples.first),
  'dungeon-basin': (_Samples samples) =>
      samples._layout.chamber(<String, dynamic>{'width': 17, 'length': 17, 'basin': samples.first}),
  'dungeon-content': (_Samples samples) => samples.room(<String, dynamic>{'furniture': samples.first['furniture']}),
  'layout-piece': (_Samples samples) => samples.piece(),
  'layout-fence': (_Samples samples) => samples.fence(samples.first),
  'layout-wall': (_Samples samples) => samples._layout.wall(samples.first),
  'town-road': (_Samples samples) => samples.road(samples.first),
  'town-field': (_Samples samples) => samples.field(samples.first),
};

/// Whether [snippetSample] shows the files of this [type], also those with a list of entries.
bool isSampled(String type) => type.startsWith('snippet/') && _sampled.containsKey(type.split('/').last);

/// What the snippet file at [path] looks like in a building or structure. Null for one that is no part of them.
Model? snippetSample(Pack pack, String path, int seed) =>
    _sampled[path.split('/').take(2).last]?.call(_Samples(pack, path, seed));

/// The materials, themes and params that [snippetSample] paints the file at [path] with.
Json snippetPaint(Pack pack, String path) => _Samples(pack, path, 0)._paint;

/// A spot in a room: where a piece goes and which way it looks.
typedef _RoomSpot = ({int x, int z, int quarters});

/// A room without its front and right wall, that fills with furniture.
class _Furnished {
  final _RoomPlan plan;
  final int height;
  final Set<_BlockPoint> _taken = <_BlockPoint>{};
  final Set<(int, int)> _walked = <(int, int)>{};
  final List<Json> parts = <Json>[];
  final Set<_BlockPoint> hanging = <_BlockPoint>{};
  bool full = false;
  _Furnished(this.plan, this.height) {
    parts.add(<String, dynamic>{
      'blocks': <Json>[
        for (int x = -1; x < width; x++)
          for (int z = -1; z < depth; z++)
            if (plan.isWall(x, z))
              for (int y = -1; y < height; y++) _at(x, y, z, y < 0 ? 'floor' : 'wall')
            else if (plan.open.contains((x, z)) || plan.maze.contains((x, z)))
              for (int y = plan.lowAt(x, z); y < plan.groundAt(x, z); y++)
                _at(x, y, z, y < plan.groundAt(x, z) - 1 && y < -1 ? 'wall' : plan.isInlaid(x, z) ? 'trim' : 'floor'),
      ],
    });
  }
  int get width => plan.width;
  int get depth => plan.depth;

  static Json _at(int x, int y, int z, String role) => <String, dynamic>{'right': x, 'up': y, 'out': z, 'role': role};

  Iterable<_RoomSpot> _back() sync* {
    for (int x = 0; x < width; x++) {
      final int z = Iterable<int>.generate(depth).firstWhere((int z) => plan.open.contains((x, z)), orElse: () => -1);
      if (z >= 0) yield (x: x, z: z, quarters: 0);
    }
  }

  Iterable<_RoomSpot> _walls() sync* {
    yield* _back();
    for (int z = depth - 1; z >= 0; z--) {
      final int x = Iterable<int>.generate(width).firstWhere((int x) => plan.open.contains((x, z)), orElse: () => -1);
      if (x >= 0) yield (x: x, z: z, quarters: 3);
    }
  }

  /// The floor from the middle out.
  List<_RoomSpot> _floor(int quarters) {
    double off(_RoomSpot spot) => math.max((spot.x - (width - 1) / 2).abs(), (spot.z - (depth - 1) / 2).abs());
    return <_RoomSpot>[
      for (int z = 0; z < depth; z++)
        for (int x = 0; x < width; x++)
          if (plan.open.contains((x, z))) (x: x, z: z, quarters: quarters),
    ]..sort((_RoomSpot a, _RoomSpot b) => off(a).compareTo(off(b)));
  }

  Iterable<_RoomSpot> _spots(String at) => switch (at) {
    'CORNER' => <_RoomSpot>[_back().first, _back().last, _walls().skip(_back().length).first],
    'FAR_WALL' => _back().toList()
      ..sort((_RoomSpot a, _RoomSpot b) => (2 * a.x - width + 1).abs().compareTo((2 * b.x - width + 1).abs())),
    'MIDDLE' || 'FLOOR' || 'CEILING' => _floor(0),
    'ROWS' => _floor(2).where((_RoomSpot spot) => spot.z > 1),
    // A torch hangs clear of the corner.
    'HIGH_ON_WALL' => <_RoomSpot>[..._walls().where((_RoomSpot spot) => spot.x > 0 && spot.z.isOdd || spot.x.isOdd), ..._walls()],
    'WALL' || _ => _walls(),
  };

  static int _whole(Object? value, num usual, math.Random random) =>
      recipeValue(value, 1, fallback: usual, random: random).round().clamp(0, PackLimits.MAX_BUILDING_SIZE);

  void add(Json piece, math.Random random) {
    final List<Json> blocks = <Json>[...(piece['blocks'] as List<dynamic>? ?? const <dynamic>[]).whereType<Json>()];
    if (blocks.isEmpty) return;
    final String at = '${piece['at'] ?? RoomFurniture.at}';
    for (int left = _whole(piece['count'], RoomFurniture.count, random); left > 0; left--) {
      bool placed = false;
      for (int row = math.max(1, _whole(piece['row'], RoomFurniture.row, random)); row > 0 && !placed; row--) {
        placed = _spots(at).any((_RoomSpot spot) => _place(piece, blocks, at, spot, row));
      }
      if (!placed) {
        full = true;
        return;
      }
    }
  }

  bool _place(Json piece, List<Json> blocks, String at, _RoomSpot spot, int row) {
    int of(Json block, String name) => (block[name] as num? ?? 0).round();
    final Iterable<int> across = blocks.map((Json block) => of(block, 'right'));
    final int wide = across.reduce(math.max) - across.reduce(math.min) + 1;
    final bool hangs = at == 'CEILING';
    final int ground = plan.groundAt(spot.x, spot.z);
    final int base = hangs ? height - 1 : at == 'HIGH_ON_WALL' ? math.min(ground + 2, height - 1) : ground;
    final List<Json> copies = <Json>[
      for (int copy = 0; copy < row; copy++)
        for (final Json block in blocks)
          <String, dynamic>{
            ...block,
            'right': of(block, 'right') + copy * wide,
            'up': hangs ? -of(block, 'up') : of(block, 'up'),
            'role': block['role'] ?? 'furniture',
          },
    ];
    final Set<_BlockPoint> cells = <_BlockPoint>{};
    for (final Json block in copies) {
      final bool bed = '${block['fixture'] is Json ? (block['fixture'] as Json)['block'] : ''}'.endsWith('_bed');
      final (int aside, int away) = Growth._turned(0, 1, of(block, 'turn') ~/ 90);
      for (int half = 0; half <= (bed ? 1 : 0); half++) {
        final (int x, int z) =
            Growth._turned(of(block, 'right') + aside * half, of(block, 'out') + away * half, spot.quarters);
        cells.add((spot.x + x, base + of(block, 'up'), spot.z + z));
      }
    }
    final bool stands = at != 'CEILING' && at != 'FLOOR';
    for (final (int x, int y, int z) in cells) {
      if (!plan.isFree(x, z, hangs: hangs) || y >= height || y < plan.groundAt(x, z)) return false;
      if (_taken.contains((x, y, z)) || stands && y < ground + 2 && _walked.contains((x, z))) return false;
    }
    _taken.addAll(cells);
    if (stands) _walked.addAll(<(int, int)>[for (final (int x, int y, int z) in cells) if (y < ground + 2) (x, z)]);
    if (hangs) hanging.addAll(cells);
    parts.add(<String, dynamic>{
      'when': ?piece['when'],
      'offset': <String, dynamic>{'x': spot.x, 'y': base, 'z': spot.z},
      'turn': spot.quarters * 90,
      'blocks': copies,
    });
    return true;
  }

  /// Hangs what is under the ceiling from it.
  Model hung(Model model) =>
      _Samples._changed(model, (Voxel v) => hanging.contains((v.x, v.y, v.z)) ? _Hung(v.block).on(_Side.up).key : v.block);
}

class _Samples {
  final Pack pack;
  final String path;
  final int seed;
  final math.Random _random;
  _Samples(this.pack, this.path, this.seed) : _random = math.Random(seed);

  late final String _type = path.split('/').take(2).join('/');
  late final List<Json> held = snippetEntries(pack, _type, path.substring(0, path.length - '.json'.length));

  Json get first => held.firstOrNull ?? const <String, dynamic>{};

  static Iterable<String> _names(String path) sync* {
    final String key = path.substring(0, path.length - '.json'.length);
    yield '"$key"';
    yield '"snippet/${key.split('/').skip(2).join('/')}"';
  }

  /// The first recipe or structure that names the snippet, or a snippet with it.
  late final ({Json? recipe, Json? structure}) _user = () {
    final Set<String> seen = <String>{path};
    List<String> sought = <String>[path];
    while (sought.isNotEmpty) {
      final List<String> names = <String>[for (final String snippet in sought) ..._names(snippet)];
      bool uses(String file) => names.any(utf8.decode(pack.files[file]!, allowMalformed: true).contains);
      String? first(String folder) =>
          pack.files.keys.where((String file) => file.startsWith(folder) && uses(file)).firstOrNull;
      if (first('procedural/') case final String recipe) return (recipe: pack.read(recipe), structure: null);
      if (first('structures/') case final String structure) return (recipe: null, structure: pack.read(structure));
      sought = <String>[
        for (final String file in pack.files.keys)
          if (_nesting.any(file.startsWith) && !seen.contains(file) && uses(file)) file,
      ];
      seen.addAll(sought);
    }
    return (recipe: null, structure: null);
  }();

  static const List<String> _nesting = <String>[
    'snippet/procedural-part/', 'snippet/procedural-theme/', 'snippet/procedural-room/', 'snippet/dungeon-room/',
    'snippet/dungeon-content/', 'snippet/town-field/', //
  ];

  /// What paints the sample: the materials, themes and params of the recipe, or the themes of the structure.
  Json get _paint {
    final Json? recipe = _user.recipe, layout = _user.structure?['layout'] as Json?;
    return <String, dynamic>{
      'materials': recipe?['materials'] ?? _cottage()['materials'],
      'themes': ?(recipe?['themes'] ?? layout?['themes']),
      'params': ?recipe?['params'],
    };
  }

  late final _LayoutSketch _layout = _LayoutSketch(pack, seed, _paint);

  Model _model(Json recipe) => Growth(pack, Recipe(Schemas.copy(recipe) as Json), seed, 0).model();

  Model grown(List<Json> parts) => _model(<String, dynamic>{..._paint, 'parts': parts});

  Model block() => _model(<String, dynamic>{
    'materials': held,
    'parts': <Json>[
      for (final (int i, Json material) in held.indexed)
        <String, dynamic>{
          'role': material['role'],
          'offset': <String, dynamic>{'x': i * 11},
          'box': <String, dynamic>{'width': 9, 'depth': 9, 'height': 9},
        },
    ],
  });

  /// The building of the first recipe with the theme, or a cottage.
  Model themed() => _model(<String, dynamic>{
    ...(_user.recipe ?? _cottage()),
    'themes': held,
  }..remove('wear'));

  Model room(Json room) {
    final int least = room['smallest'] as int? ?? BuildingRoom.smallest, most = room['largest'] as int? ?? BuildingRoom.largest;
    final int area = most > 0 ? math.min(most, 2 * least) : math.max(24, 2 * least);
    final int depth = math.sqrt(area / 1.4).round().clamp(2, 14);
    return _furnished(room, (area / depth).round().clamp(2, 20), depth, PartBuilding.storeyHeight.round() - 1, grows: most == 0);
  }

  /// A room that [grows] gets larger until all of its furniture has space.
  Model _furnished(Json room, int width, int depth, int height, {bool grows = false}) {
    final List<Json> pieces = <Json>[
      for (final Object? piece in room['furniture'] as List<dynamic>? ?? const <dynamic>[])
        ...snippetEntries(pack, 'snippet/procedural-furniture', piece),
    ];
    late _Furnished shown;
    for (int step = 0; step == 0 || grows && shown.full && step < 5; step++) {
      shown = _Furnished(_RoomPlan.plain(width + step, depth + step), height);
      final math.Random random = math.Random(seed);
      for (final Json piece in pieces) {
        shown.add(piece, random);
      }
    }
    return shown.hung(grown(shown.parts));
  }

  static Model _changed(Model model, String Function(Voxel v) block) => Model()
    ..voxels.addAll(<Voxel>[for (final Voxel v in model.voxels) (x: v.x, y: v.y, z: v.z, block: block(v))]);

  /// The blocks of [cells], painted with the palettes in [paints] or the plain blocks.
  Model _land(Map<_BlockPoint, String> cells, Map<String, Object?> paints) {
    const Map<String, String> plain = <String, String>{
      'grass': 'minecraft:grass_block', 'dirt': 'minecraft:dirt', 'water': 'minecraft:water', //
    };
    return _joined(_model(<String, dynamic>{
      'materials': <Json>[
        for (final MapEntry<String, String> block in plain.entries) <String, dynamic>{'role': block.key, 'block': block.value},
        for (final MapEntry<String, Object?> paint in paints.entries) <String, dynamic>{'role': paint.key, 'palette': paint.value},
      ],
      'parts': <Json>[
        <String, dynamic>{
          'blocks': <Json>[
            for (final MapEntry<_BlockPoint, String> cell in cells.entries)
              <String, dynamic>{
                'right': cell.key.$1,
                'up': cell.key.$2,
                'out': cell.key.$3,
                'role': cell.value,
                if (cell.value == 'steps') 'turn': 90,
              },
          ],
        },
      ],
    }));
  }

  /// Turns the rails of fences, panes and walls toward what stands beside them.
  static Model _joined(Model model) {
    final Map<_BlockPoint, _Hung> blocks = <_BlockPoint, _Hung>{
      for (final Voxel v in model.voxels) (v.x, v.y, v.z): _Hung(v.block),
    };
    bool isRail(_Hung? block) => block != null && _posts.contains(block.name) && block.takes.contains(_Side.east.name);
    bool isWall(_Hung? block) => block != null && _posts.contains(block.name) && block.name.endsWith('_wall');
    return _changed(model, (Voxel v) {
      final _BlockPoint at = (v.x, v.y, v.z);
      _Hung block = blocks[at]!;
      final bool wall = isWall(block);
      if (!wall && !isRail(block)) return v.block;
      for (final _Side side in _Side.around) {
        final _Hung? beside = blocks[side.of(at)];
        if (beside == null || !(wall ? isWall(beside) : isRail(beside)) && !beside._isWhole(side.across)) continue;
        block = block._with(side.name, wall ? 'low' : 'true');
      }
      return block.key;
    });
  }

  /// A stretch of road that crosses a stream, then climbs a step.
  Model road(Json road) {
    final int width = (road['width'] as num? ?? IrisTownRoad.width).round().clamp(1, 11);
    final Map<_BlockPoint, String> cells = <_BlockPoint, String>{};
    const int stream = 5, step = 14, end = 19;
    for (int x = 0; x < end; x++) {
      final int ground = x >= step ? 1 : 0;
      final bool water = x >= 2 && x < stream;
      for (int z = -2; z < width + 2; z++) {
        final bool paved = z >= 0 && z < width;
        for (int y = -2; y < ground; y++) {
          cells[(x, y, z)] = water && y == -1 ? 'water' : 'dirt';
        }
        if (water) {
          if (paved) cells[(x, 0, z)] = 'bridge';
        } else {
          cells[(x, ground, z)] = paved ? 'surface' : 'grass';
        }
        if (x == step - 1 && paved && road['steps'] != null) cells[(x, 1, z)] = 'steps';
      }
      if (x >= 1 && x <= stream) {
        for (final int z in <int>[-1, width]) {
          cells[(x, 1, z)] = 'railing';
          if (water) cells[(x, 0, z)] = 'bridge';
        }
      }
    }
    return _land(cells, <String, Object?>{
      'surface': road['surface'] ?? IrisTownRoad.surface,
      'bridge': road['bridge'] ?? IrisTownRoad.bridge,
      'railing': road['railing'] ?? IrisTownRoad.railing,
      'steps': ?road['steps'],
    });
  }

  /// The blocks of a fence along [line], with the gate in the middle of the first [front] of them.
  void _enclose(Map<_BlockPoint, String> cells, Json fence, List<(int, int)> line, int front) {
    final int height = fence['height'] as int? ?? IrisLayoutFence.height;
    final int gate = math.min(front, fence['gate'] as int? ?? IrisLayoutFence.gate);
    final int apart = math.max(1, fence['postSpacing'] as int? ?? IrisLayoutFence.postSpacing);
    final int open = (front - gate) ~/ 2;
    for (final (int i, (int x, int z)) in line.indexed) {
      if (i >= open && i < open + gate) continue;
      final bool post = fence['posts'] != null && (i % apart == 0 || i == open - 1 || i == open + gate);
      for (int y = 1; y <= height; y++) {
        cells[(x, y, z)] = post ? 'posts' : 'rails';
      }
    }
  }

  static Map<String, Object?> _fencing(Json fence) =>
      <String, Object?>{'rails': fence['blocks'] ?? IrisLayoutFence.blocks, 'posts': ?fence['posts']};

  Model fence(Json fence) {
    const int length = 15;
    final Map<_BlockPoint, String> cells = <_BlockPoint, String>{
      for (int x = 0; x < length; x++)
        for (int z = -1; z <= 1; z++) (x, 0, z): 'grass',
    };
    _enclose(cells, fence, <(int, int)>[for (int x = 0; x < length; x++) (x, 0)], length);
    return _land(cells, _fencing(fence));
  }

  Model field(Json field) {
    int size(String name, List<num> usual) =>
        recipeValue(field[name] ?? usual, 0, fallback: usual.first, random: _random).round().clamp(3, 48);
    final int width = size('width', IrisTownField.width), depth = size('depth', IrisTownField.depth);
    final int apart = math.max(1, field['furrowSpacing'] as int? ?? IrisTownField.furrowSpacing);
    final double planted = (field['planted'] as num? ?? IrisTownField.planted).toDouble();
    final Json? fence = snippetEntry(pack, 'snippet/layout-fence', field['fence']);
    final Map<_BlockPoint, String> cells = <_BlockPoint, String>{};
    for (int x = -1; x <= width; x++) {
      for (int z = -1; z <= depth; z++) {
        final bool edge = x < 0 || z < 0 || x == width || z == depth;
        final bool furrow = !edge && field['furrow'] != null && z % (apart * 2) == apart;
        cells[(x, 0, z)] = edge || field['ground'] == null && !furrow ? 'grass' : furrow ? 'furrow' : 'ground';
        if (!edge && !furrow && field['plants'] != null && _random.nextDouble() < planted) cells[(x, 1, z)] = 'plants';
      }
    }
    if (fence != null) {
      _enclose(cells, fence, <(int, int)>[
        for (int x = -1; x <= width; x++) (x, depth),
        for (int z = depth - 1; z >= -1; z--) (width, z),
        for (int x = width - 1; x >= -1; x--) (x, -1),
        for (int z = 0; z < depth; z++) (-1, z),
      ], width + 2);
    }
    final Model model = _land(cells, <String, Object?>{
      'ground': ?field['ground'],
      'plants': ?field['plants'],
      'furrow': ?field['furrow'],
      if (fence != null) ..._fencing(fence),
    });
    return _planted(model, field, width, depth);
  }

  static Iterable<String> _places(Json piece) => (piece['place'] as List<dynamic>? ?? const <dynamic>[]).whereType<String>();

  Model _object(String key) => _model(<String, dynamic>{
    'materials': const <Json>[<String, dynamic>{'role': 'object'}],
    'parts': <Json>[
      <String, dynamic>{'object': <String, dynamic>{'place': <String>[key], 'facing': 0}},
    ],
  });

  Model piece() {
    final List<String> places = <String>[for (final Json entry in held) ..._places(entry)];
    return places.isEmpty ? Model() : _object(places[_random.nextInt(places.length)]);
  }

  /// Sets the objects of a field in rows, and takes away the plants under them.
  Model _planted(Model model, Json field, int width, int depth) {
    final List<Model> objects = <Model>[
      for (final Object? entry in field['objects'] as List<dynamic>? ?? const <dynamic>[])
        for (final Json piece in snippetEntries(pack, 'snippet/layout-piece', entry))
          for (final String key in _places(piece).take(1)) _object(key),
    ].where((Model object) => object.voxels.isNotEmpty).toList();
    if (objects.isEmpty) return model;
    final int apart = field['objectSpacing'] as int? ?? IrisTownField.objectSpacing;
    final Map<_BlockPoint, String> blocks = <_BlockPoint, String>{
      for (final Voxel v in model.voxels) (v.x, v.y, v.z): v.block,
    };
    int deep = 0;
    for (int z = 1; z < depth - 1; z += deep + apart) {
      deep = 0;
      int wide = 0;
      for (int x = 1; x < width - 1; x += wide + apart) {
        final Model object = objects[_random.nextInt(objects.length)];
        wide = object.size.width;
        if (x + wide > width || z + object.size.depth > depth) break;
        deep = math.max(deep, object.size.depth);
        final int left = object.voxels.map((Voxel v) => v.x).reduce(math.min);
        final int back = object.voxels.map((Voxel v) => v.z).reduce(math.min);
        final int low = object.voxels.map((Voxel v) => v.y).reduce(math.min);
        for (final Voxel v in object.voxels) {
          blocks[(v.x - left + x, v.y - low + 1, v.z - back + z)] = v.block;
        }
      }
      if (deep == 0) break;
    }
    return Model()
      ..voxels.addAll(<Voxel>[
        for (final MapEntry<_BlockPoint, String> at in blocks.entries) (x: at.key.$1, y: at.key.$2, z: at.key.$3, block: at.value),
      ]);
  }
}
