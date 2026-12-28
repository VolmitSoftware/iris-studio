import 'dart:math' as math;
import 'dart:typed_data';

import 'atlas.dart';
import 'iob.dart';
import 'iris_engine.dart' show IrisHeadroomRule;
import 'iris_values.dart';
import 'materials.dart';
import 'pack.dart';
import 'preview.dart';
import 'recipes.dart';
import 'water_config.dart' show flagOr, numberOr, objectOrEmpty;

IrisHeadroomRule headroomRule(Object? raw) {
  final Json room = objectOrEmpty(raw);
  return IrisHeadroomRule(
      min: numberOr(room['min'], IrisHeadroom.min).round(), max: numberOr(room['max'], IrisHeadroom.max).round());
}

/// One entry of the objects or recipes that a biome or region places.
class PlacementRule {
  static const String _recipe = 'procedural/';
  final Json _row;

  /// Where the document has it. A snippet that it comes from does not show here.
  final List<Object> trail;

  /// The seat settings of the row, with their snippets opened.
  final Json _seat, _size;

  /// From the list of recipes, which Iris stands on the floor of a cave by their foot.
  final bool recipe;
  final List<String> names;
  final double chance;
  final int density;
  final String mode, support, anchor;
  final IrisHeadroomRule headroom;
  final int dx, dy, dz;

  /// The most that chance adds to [dy], or takes from it.
  final int lift;

  PlacementRule._(this._row, this.trail, this._seat, this._size, this.recipe, this.names, Json shift)
      : chance = numberOr(_row['chance'], IrisObjectPlacement.chance).clamp(0, 1).toDouble(),
        density = numberOr(_row['density'], IrisObjectPlacement.density).round(),
        mode = '${_row['mode'] ?? IrisObjectPlacement.mode}',
        support = '${_row['carvingSupport'] ?? IrisObjectPlacement.carvingSupport}',
        anchor = '${_row['caveAnchorMode'] ?? IrisObjectPlacement.caveAnchorMode}',
        headroom = headroomRule(_row['headroom']),
        dx = _moved(shift['x'], IrisObjectTranslate.x, IrisObjectTranslate.xRange),
        dy = _moved(shift['y'], IrisObjectTranslate.y, IrisObjectTranslate.yRange),
        dz = _moved(shift['z'], IrisObjectTranslate.z, IrisObjectTranslate.zRange),
        lift = _moved(shift['yRandom'], IrisObjectTranslate.yRandom, IrisObjectTranslate.yRandomRange);

  static int _moved(Object? value, int usual, ({num min, num max}) range) =>
      numberOr(value, usual).round().clamp(range.min, range.max).toInt();

  /// What [doc] places, recipes last.
  static List<PlacementRule> of(Pack pack, Json doc) => <PlacementRule>[
        ...listed(pack, doc['objects'], const <Object>['objects']),
        ...listed(pack, resolveMaterial(pack, doc['proceduralObjects'])?['recipes'], const <Object>['proceduralObjects', 'recipes'], recipe: true),
      ];

  /// The placements in [rows], a list that a document has at [trail].
  static List<PlacementRule> listed(Pack pack, Object? rows, List<Object> trail, {bool recipe = false}) => <PlacementRule>[
        if (rows is List<dynamic>)
          for (final (int i, dynamic item) in rows.indexed)
            if (resolveMaterial(pack, item) case final Json row)
              if (row['place'] case final List<dynamic> place when place.isNotEmpty)
                PlacementRule._(
                  row,
                  <Object>[...trail, i],
                  resolveMaterial(pack, row['stiltSettings']) ?? const <String, dynamic>{},
                  resolveMaterial(pack, row['scale']) ?? const <String, dynamic>{},
                  recipe,
                  <String>[for (final dynamic name in place) '$name'],
                  resolveMaterial(pack, row['translate']) ?? IrisObjectPlacement.translate,
                ),
      ];

  bool get hangs => mode == 'CEILING_HANG';
  int get separation =>
      numberOr(_row['separation'], IrisObjectPlacement.separation).round().clamp(0, IrisObjectPlacement.MAX_SEPARATION);
  bool get mirrored => _row['mirror'] == 'RANDOM';
  bool get underwater => flagOr(_row['underwater'], IrisObjectPlacement.underwater);
  bool get afloat => flagOr(_row['onwater'], IrisObjectPlacement.onwater);

  /// Whether the anchor is the foot of the object and not its middle.
  bool get bottom => flagOr(_row['bottom'], IrisObjectPlacement.bottom);

  /// The noise that its [chance] is multiplied by, or null.
  Object? get chanceStyle => _row['chanceStyle'];

  /// Whether it does not stand on every block.
  bool get choosy => _row['groundWhitelist'] is List<dynamic> || _row['groundBlacklist'] is List<dynamic>;

  /// Whether it may stand on [block]. A list with a tag allows every block, because the pack does not say what is in it.
  bool standsOn(String block) {
    final String id = block.split('[').first;
    final Map<String, String> states = inlineStates(block);
    bool? listed(Object? raw) {
      if (raw is! List<dynamic> || raw.isEmpty) return null;
      final List<String> entries = <String>[for (final dynamic entry in raw) '$entry'];
      if (entries.any((String entry) => entry.startsWith('#'))) return null;
      return entries.any((String entry) =>
          _named(entry.split('[').first) == id && inlineStates(entry).entries.every((MapEntry<String, String> state) => states[state.key] == state.value));
    }

    return listed(_row['groundBlacklist']) != true && listed(_row['groundWhitelist']) != false;
  }

  static String _named(String block) => block.contains(':') ? block : 'minecraft:$block';

  bool get onSurface => !hangs && support != 'CARVING_ONLY';
  bool get inCaves => support == 'CARVING_ONLY' || support == 'ANYWHERE';

  /// How far it looks for rock to stand on or to hang from.
  int get scan => math.max(1, numberOr(_seat['organicMaxScan'], IrisStiltSettings.organicMaxScan).round());
  int get jitter => math.max(0, numberOr(_seat['organicJitter'], IrisStiltSettings.organicJitter).round());
  Set<String> get excluded => <String>{
        if (_seat['exclude'] case final List<dynamic> blocks)
          for (final dynamic block in blocks) _named('$block'),
      };
  double get scratch => numberOr(_seat['organicScratch'], IrisStiltSettings.organicScratch).clamp(0, 1).toDouble();

  /// The block files that [rules] need besides the recipes.
  static Set<String> files(Iterable<PlacementRule> rules) => <String>{
        for (final PlacementRule rule in rules)
          for (final String name in rule.names)
            if (!name.startsWith(_recipe)) 'objects/${name.split('#').first}.iob',
      };

  /// One of the sizes that the row allows.
  double size(math.Random random) {
    double of(String key, double usual) =>
        numberOr(_size[key], usual).clamp(IrisObjectScale.MINIMUM_FACTOR, IrisObjectScale.MAXIMUM_FACTOR).toDouble();
    final double fixed = of('size', IrisObjectScale.size);
    if (fixed != IrisObjectScale.size) return fixed;
    final double least = of('minimumScale', IrisObjectScale.minimumScale), most = of('maximumScale', IrisObjectScale.maximumScale);
    final int steps = numberOr(_size['variations'], IrisObjectScale.variations)
        .clamp(IrisObjectScale.variationsRange.min, IrisObjectScale.variationsRange.max)
        .round();
    return least == most ? least : least + (most - least) / steps * random.nextInt(steps);
  }
}

/// The blocks of an object or of one variant of a recipe, around its anchor.
class PlacedModel {
  final List<Voxel> voxels;
  int left = 0, right = 0, near = 0, far = 0, low = 0, high = 0;

  /// As Iris counts it, with empty layers of the file.
  final int height;

  /// Grown from a recipe, with its foot at layer 0 and not around its middle.
  final bool grown;

  /// Every block once, and the entry for each of the [voxels].
  final List<String> blocks = <String>[];
  final Int32List slots;
  late final List<bool> empty = <bool>[for (final String block in blocks) isAir(block)];

  int get _half => height ~/ 2;

  /// How far a surface object is raised to stand on its anchor.
  int get raised => grown ? 0 : _half;

  /// The layer that lies at the anchor of an object in a cave.
  int anchorLayer({required bool bottom}) => (grown ? _half - 1 : 0) - (bottom ? _half : 0);

  PlacedModel._(this.voxels, this.height, this.grown) : slots = Int32List(voxels.length) {
    final Map<String, int> ids = <String, int>{};
    left = right = voxels.first.x;
    near = far = voxels.first.z;
    low = high = voxels.first.y;
    for (final (int i, Voxel cell) in voxels.indexed) {
      slots[i] = ids.putIfAbsent(cell.block, () {
        blocks.add(cell.block);
        return ids.length;
      });
      left = math.min(left, cell.x);
      right = math.max(right, cell.x);
      near = math.min(near, cell.z);
      far = math.max(far, cell.z);
      low = math.min(low, cell.y);
      high = math.max(high, cell.y);
    }
  }

  /// The columns it covers around its tallest one, and where that one starts.
  late final ({int x, int z, int low, List<(int, int)> columns}) stand = () {
    final Map<(int, int), (int, int)> found = <(int, int), (int, int)>{};
    for (final (int i, Voxel cell) in voxels.indexed) {
      if (empty[slots[i]]) continue;
      final (int count, int least) = found[(cell.x, cell.z)] ?? (0, cell.y);
      found[(cell.x, cell.z)] = (count + 1, math.min(least, cell.y));
    }
    (int, int) tallest = (0, 0);
    int most = 0, foot = low;
    found.forEach(((int, int) column, (int, int) stats) {
      if (stats.$1 < most || stats.$1 == most && stats.$2 >= foot) return;
      tallest = column;
      (most, foot) = stats;
    });
    return (
      x: tallest.$1,
      z: tallest.$2,
      low: foot,
      columns: <(int, int)>[for (final (int x, int z) in found.keys) (x - tallest.$1, z - tallest.$2)],
    );
  }();

  static PlacedModel? _of(List<Voxel> voxels, int height, {bool grown = false}) =>
      voxels.isEmpty ? null : PlacedModel._(voxels, height, grown);

  /// The same object with its left on its right.
  PlacedModel get flipped => PlacedModel._(<Voxel>[
    for (final Voxel cell in voxels) (x: left + right - cell.x, y: cell.y, z: cell.z, block: flippedBlock(cell.block)),
  ], height, grown);

  /// The same object at another size. Each block is the one nearest to it.
  PlacedModel? scaled(double size) {
    final int middle = anchorLayer(bottom: false);
    final Map<(int, int, int), String> cells = <(int, int, int), String>{
      for (final Voxel cell in voxels) (cell.x, cell.y - middle, cell.z): cell.block,
    };
    int from(int at) => ((at + .5) / size).floor();
    Iterable<int> over(int least, int most) => Iterable<int>.generate(
        (most * size).ceil() - (least * size).floor() + 2, (int i) => (least * size).floor() + i);
    return _of(<Voxel>[
      for (final int y in over(low - middle, high - middle))
        for (final int z in over(near, far))
          for (final int x in over(left, right))
            if (cells[(from(x), from(y), from(z))] case final String block) (x: x, y: y, z: z, block: block),
    ], (height * size).ceil());
  }
}

/// Builds what the placements of a pack name, each only once.
class PlacedModels {
  final Pack pack;
  final Map<String, Uint8List> files;
  final Map<String, Recipe> _recipes = <String, Recipe>{};
  final Map<(String, int, double, bool), PlacedModel?> _made = <(String, int, double, bool), PlacedModel?>{};
  final Set<String> _broken = <String>{};
  PlacedModels(this.pack, this.files);

  /// One variant of [name], or null for an object that is not there. One that is [mirrored] is flipped half the time.
  PlacedModel? load(String name, math.Random random, {double size = 1, bool mirrored = false}) {
    if (_broken.contains(name)) return null;
    final String key = name.split('#').first, path = '$key.json';
    try {
      int variant = 0;
      if (key.startsWith(PlacementRule._recipe) && pack.files.containsKey(path)) {
        final Recipe recipe = _recipes.putIfAbsent(key, () => Recipe(pack.read(path)));
        variant = name.contains('#') ? int.tryParse(name.split('#').last) ?? -1 : random.nextInt(recipe.variants);
        if (variant < 0 || variant >= recipe.variants) return null;
      }
      return _model(key, variant, size, mirrored && random.nextBool());
    } on FormatException {
      _broken.add(name);
      return null;
    }
  }

  PlacedModel? _model(String key, int variant, double size, bool flipped) => _made.putIfAbsent(
    (key, variant, size, flipped),
    () => size != 1
        ? _model(key, variant, 1, flipped)?.scaled(size)
        : flipped
        ? _model(key, variant, 1, false)?.flipped
        : _build(key, variant),
  );

  PlacedModel? _build(String key, int variant) {
    if (_recipes[key] case final Recipe recipe?) {
      final Model model = Growth(pack, recipe, recipe.seed, variant).model();
      final Iterable<int> layers = model.voxels.map((Voxel cell) => cell.y);
      return model.voxels.isEmpty
          ? null
          : PlacedModel._of(model.voxels, layers.reduce(math.max) - layers.reduce(math.min) + 1, grown: true);
    }
    final Uint8List? bytes = files['objects/$key.iob'];
    if (bytes == null) return null;
    final FixedObject fixed = FixedObject.read(bytes);
    return PlacedModel._of(fixed.model.voxels, fixed.height);
  }
}
