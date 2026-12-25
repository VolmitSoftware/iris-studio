/// The ground of a biome from a datapack, as settings of an Iris biome.
library;

import 'dart:math' as math;

import 'atlas.dart' show Json;
import 'iris_values.dart';
import 'mod_climate.dart';
import 'mod_content.dart';
import 'mod_ground_land.dart';
import 'mod_ground_layers.dart';
import 'mod_ground_noise.dart';
import 'mod_ground_rules.dart';
import 'mod_ground_spread.dart';
import 'mod_ground_tree.dart';
import 'mod_json.dart';
import 'mod_values.dart';

enum GroundState { whole, partly, unknown }

/// The ground of a biome.
class ModGround {
  /// The settings of a biome that describe its ground. A biome that is copied loses all of them.
  static const Set<String> replaced = <String>{
    'layers', 'lockLayers', 'lockLayersMax', 'surfaceLayerFallback', 'seaLayers', 'caveCeilingLayers', 'slab', 'wall', //
  };
  final GroundState state;

  /// Settings out of [replaced].
  final Json settings;

  /// Decorators that cover the ground with snow.
  final List<Json> snow;

  /// Formulas that [settings] names, by their paths in the pack.
  final Map<String, Json> files;

  /// What lies below the layers in the original.
  final List<Json> rock;

  /// What differs from the original, one short fact each. For an unknown ground the only one says why.
  final List<String> notes;
  const ModGround({
    required this.state,
    this.settings = const <String, dynamic>{},
    this.snow = const <Json>[],
    this.files = const <String, Json>{},
    this.rock = const <Json>[],
    this.notes = const <String>[],
  });
  ModGround.unknown(String reason) : this(state: GroundState.unknown, notes: <String>[reason]);
}

/// Works out the ground of [biome] at a [place]. Its formulas go to `expressions/[folder]`.
ModGround groundOf(GroundLand? land, ModBiome biome, GroundPlace place, {required String folder}) {
  if (land == null) return ModGround.unknown('Its files have no dimension for it');
  try {
    return _Ground(land, biome, place, folder).build();
  } on Refusal catch (refusal) {
    return ModGround.unknown(refusal.reason);
  }
}

/// From here on it freezes, a block higher makes it so much colder, and that starts so far above the sea.
const double _freezing = .15, _colder = .00125;
const int _warm = 17;

/// The height from which it is cold enough for snow in [biome].
double frostOf(ModBiome biome, int sea) {
  final double above = (biome.temperature - _freezing) / _colder;
  return above <= 0 ? double.negativeInfinity : sea + _warm + above;
}

typedef _Part = ({List<double> from, List<double> to, GroundTest? end, GroundTree flat, GroundTree steep});

class _Ground {
  static const int _columns = 256;

  /// How deep the ground of a biome with rock of its own reaches.
  static const double _deep = 32;

  /// The blocks at the top of a dimension with a roof, where no ground lies.
  static const int _roof = 8;

  /// Iris paints no deeper into the walls of a cave.
  static const int _wall = 3;

  /// Layers that change their blocks at heights this close count as one.
  static const double _near = 6;

  static const Map<String, String> _coded = <String, String>{
    'minecraft:eroded_badlands': 'Its pillars are left out',
    'minecraft:frozen_ocean': 'Its icebergs are left out',
    'minecraft:deep_frozen_ocean': 'Its icebergs are left out',
  };
  final GroundLand land;
  final ModBiome biome;
  final GroundPlace place;
  final String folder;
  late final GroundReader reader = GroundReader(land.files, biome.key, land.limits);
  late final GroundRule rules = reader.rule(land.rules);
  late final GroundPlan plan = GroundPlan(_site(), land.noise);
  late final GroundPainter painter;
  final Set<GroundTest> _depths = <GroundTest>{};
  bool _sloped = false;

  /// Whether some layers are only for steep ground. Minecraft has them on two sides of a mountain.
  bool _cliffs = false;
  _Ground(this.land, this.biome, this.place, this.folder);

  bool get _cave => place == GroundPlace.cave;

  double get _frost => frostOf(biome, land.limits.sea);

  GroundSite _site() {
    final HeightLimits limits = land.limits;
    final int sea = limits.sea, top = limits.bottom + limits.height - _roof;
    final (int low, int high) = switch (place) {
      GroundPlace.land => (sea, math.min(top, sea + 160)),
      GroundPlace.shore => (sea - 2, sea + 6),
      GroundPlace.river => (sea - 9, sea - 1),
      GroundPlace.sea => (math.max(limits.bottom, sea - 45), sea - 1),
      GroundPlace.cave => ((math.max(0, limits.bottom) + sea) ~/ 2, (math.max(0, limits.bottom) + sea) ~/ 2),
    };
    return GroundSite(low: low, high: math.max(low, high), sea: sea, frost: _frost, cave: _cave);
  }

  void _look(GroundRule rule) {
    switch (rule) {
      case GroundList(:final List<GroundRule> rules):
        rules.forEach(_look);
      case GroundWhen(:final GroundTest test, :final GroundRule then):
        _lookAt(test);
        _look(then);
      case GroundBlock() || GroundBands():
        return;
    }
  }

  void _lookAt(GroundTest test) {
    switch (test) {
      case NotTest(test: final GroundTest inner):
        _lookAt(inner);
      case GroupTest(:final List<GroundTest> tests):
        tests.forEach(_lookAt);
      case DepthTest() || UpperTest():
        _depths.add(test);
      case SteepTest():
        _sloped = true;
      case _:
        return;
    }
  }

  ModGround build() {
    rules;
    if (!_known) return ModGround.unknown('Its mod lays the ground by code');
    painter = GroundPainter(land.noise, sea: land.limits.sea, rock: land.rock, folder: folder, solid: reader.solid);
    _look(rules);
    final Json settings = <String, dynamic>{};
    final List<_Part> parts = _parts();
    bool banded(GroundTree tree) => tree.leaves.any((GroundRule? leaf) => leaf is GroundBands);
    // Without layers the rock of the pack stays, and without the setting there would be grass.
    final bool bare = _cave && parts.every((_Part part) => _isRock(part.flat));
    settings['layers'] = <Json>[
      if (!bare)
        // Iris does not say in a layer how deep it lies, and bands would move with the layers above them.
        if (parts.any((_Part part) => banded(part.flat) || banded(part.steep))) ..._layers(parts) else for (final _Part part in parts) ..._layers(<_Part>[part]),
    ];
    if (_cave) settings.addAll(_walls());
    final List<Json> snow = <Json>[];
    final List<String> notes = <String>[..._freeze(settings, snow)];
    final List<String> missing = <String>[
      for (final String type in reader.unknown) 'Its rule $type is unknown',
      for (final String mod in land.gaps) 'Part of its dimension is code of $mod and left out',
      for (final String pool in reader.pools)
        pool.endsWith('air') ? 'Holes in its ground are left out' : 'Pools of ${pool.split(':').last} in its ground are left out',
      if (plan.cut) 'It has more rules than a formula can hold',
      ?_coded[biome.key],
    ];
    return ModGround(
      state: missing.isEmpty ? GroundState.whole : GroundState.partly,
      settings: settings,
      snow: snow,
      files: <String, Json>{for (final MapEntry<String, Json> file in painter.files.entries) 'expressions/${file.key}.json': file.value},
      rock: <String, Json>{
        for (final GroundRule? leaf in _tree(_deep * 2, const <GroundTest>{}, false).leaves) '${painter.blockOf(leaf)}': painter.blockOf(leaf),
      }.values.toList(),
      notes: <String>[...missing, if (_cliffs) 'Its cliffs look the same on all four sides', ...notes],
    );
  }

  /// Whether the files say everything about the biome.
  bool get _known {
    if (land.rules.every((Object? rules) => rules == null)) return false;
    final String mod = namespaceOf(biome.key);
    return land.complete || reader.named || mod == 'minecraft' || land.names(biome.key) || reader.namespaces.contains(mod);
  }

  GroundTree _tree(double depth, Set<GroundTest> within, bool steep, {bool ceiling = false}) => plan.of(
    rules,
    GroundBand(depth, within, upper: within.contains(const UpperTest()), ceiling: ceiling, steep: steep),
  );

  /// The depth of the ground in blocks that a test still lets through, in [_columns] columns.
  late final Map<GroundTest, List<double>> _reaches = () {
    final Rolls rolls = Rolls(3);
    double roll(String key) => land.noise(key)?.at(rolls.next()) ?? 0;

    final List<(int, double)> columns = <(int, double)>[
      for (int i = 0; i < _columns; i++) ((roll(GroundPainter.surfaceNoise) * 2.75 + 3 + rolls.next() * .25).truncate(), roll(GroundPainter.secondNoise)),
    ];
    return <GroundTest, List<double>>{
      for (final GroundTest test in _depths)
        test: <double>[
          for (final (int depth, double second) in columns)
            switch (test) {
              final DepthTest test =>
                math.max(0, 1 + test.offset + (test.surface ? depth : 0) + ((second + 1) / 2 * test.second).truncate()).toDouble(),
              _ => UpperTest.least + rolls.next() * (UpperTest.most - UpperTest.least),
            },
        ],
    };
  }();

  List<_Part> _parts() {
    double mean(List<double> values) => values.fold(0.0, (double sum, double value) => sum + value) / values.length;
    final List<GroundTest> tests = <GroundTest>[
      for (final GroundTest test in _depths)
        if (test is DepthTest ? !test.ceiling : !_cave) test,
    ]..sort((GroundTest a, GroundTest b) => mean(_reaches[a]!).compareTo(mean(_reaches[b]!)));
    final List<double> none = List<double>.filled(_columns, 0);
    final List<_Part> parts = <_Part>[];
    void add(List<double> from, List<double> to, GroundTest? end, GroundTree flat, GroundTree steep) {
      if (parts.lastOrNull case final _Part last when sameTree(last.flat, flat, near: _near) && sameTree(last.steep, steep, near: _near)) {
        parts.last = (from: last.from, to: to, end: end, flat: last.flat, steep: last.steep);
      } else {
        parts.add((from: from, to: to, end: end, flat: flat, steep: steep));
      }
    }

    List<double> from = none;
    for (int i = 0; i < tests.length; i++) {
      final List<double> to = <double>[for (int c = 0; c < _columns; c++) math.max(from[c], _reaches[tests[i]]![c])];
      final double start = mean(from), end = mean(to);
      if (end - start < .05) continue;
      final Set<GroundTest> within = tests.sublist(i).toSet();
      final double depth = (start + 1 + math.max(start + 1, end)) / 2;
      add(from, to, tests[i], _tree(depth, within, false), _tree(depth, within, true));
      from = to;
    }
    // What has no end goes on where the ground has other rock than most packs, and where nothing lies above it.
    // Deepslate and bedrock come in by chance with the depth, and every pack has them.
    final GroundTree below = _unrolled(_tree(_deep, const <GroundTest>{}, false)), belowSteep = _unrolled(_tree(_deep, const <GroundTest>{}, true));
    final bool own = below is! GroundLeaf || '${painter.blockOf(below.found)['block']}' != 'minecraft:stone';
    if (own || parts.isEmpty) add(from, List<double>.filled(_columns, own ? _cave ? _wall.toDouble() : _deep : 1), null, below, belowSteep);
    // Rock at the lower end is what lies there without a layer.
    while (parts.length > 1 && !own && _isRock(parts.last.flat) && _isRock(parts.last.steep)) {
      parts.removeLast();
    }
    return parts;
  }

  static GroundTree _unrolled(GroundTree tree) => tree is GroundRoll ? _unrolled(tree.not) : tree;

  bool _isRock(GroundTree tree) => tree is GroundLeaf && tree.found is! GroundBands && '${painter.blockOf(tree.found)}' == '${land.rock}';

  List<Json> _layers(List<_Part> parts) {
    final ({int least, int most}) thickness = thicknessOf(parts.first.from, parts.last.to);
    GroundMix mix(GroundTree Function(_Part) tree) => parts.length == 1
        ? painter.mix(tree(parts.single), thick: thickness.most)
        : painter.stack(<(GroundTest?, GroundTree)>[for (final _Part part in parts) (part.end, tree(part))]);
    Json layer(GroundMix mix, [Json? slope]) => <String, dynamic>{
      if (thickness.least != IrisBiomePaletteLayer.minHeight) 'minHeight': thickness.least,
      if (thickness.most != IrisBiomePaletteLayer.maxHeight) 'maxHeight': thickness.most,
      ..._drawn(mix, thickness.least != thickness.most),
      'slopeCondition': ?slope,
      'palette': mix.palette,
    };
    final bool cliffs = _sloped && !parts.every((_Part part) => sameTree(part.flat, part.steep));
    _cliffs |= cliffs;
    return <Json>[
      layer(mix((_Part part) => part.flat), cliffs ? const <String, dynamic>{'maximumSlope': GroundReader.steep} : null),
      if (cliffs)
        layer(mix((_Part part) => part.steep), <String, dynamic>{'minimumSlope': GroundReader.steep, 'maximumSlope': IrisSlopeClip.maximumSlopeRange.max}),
    ];
  }

  /// The style and the zoom of a layer. The zoom also stretches the noise of its thickness.
  Json _drawn(GroundMix mix, bool wavy) => <String, dynamic>{
    'style': ?mix.style,
    if (mix.solid)
      'zoom': 1
    else if (wavy)
      if (land.noise(GroundPainter.surfaceNoise) case final GameNoise surface) 'zoom': (surface.reach / IrisSpread.thickness * 10).round() / 10,
  };

  Json _walls() {
    final List<GroundTest> ceilings = <GroundTest>[for (final GroundTest test in _depths) if (test is DepthTest && test.ceiling) test];
    final GroundTree wall = _tree(_deep, const <GroundTest>{}, false);
    final GroundTree ceiling = _tree(_deep, ceilings.toSet(), false, ceiling: true);
    Json layer(GroundTree tree, [int height = 1]) {
      final GroundMix mix = painter.mix(tree);
      return <String, dynamic>{
        if (height > 1) 'minHeight': height,
        if (height > 1) 'maxHeight': height,
        ..._drawn(mix, false),
        'palette': mix.palette,
      };
    }

    return <String, dynamic>{
      if (!_isRock(wall)) 'wall': layer(wall),
      if (!_isRock(ceiling)) 'caveCeilingLayers': <Json>[layer(ceiling, _wall)],
    };
  }

  /// Snow and ice as the last step of Minecraft lays them.
  List<String> _freeze(Json settings, List<Json> snow) {
    if (_cave || !biome.precipitation || !_freezes) return const <String>[];
    final double frost = _frost;
    if (frost > plan.site.high) return const <String>[];
    if (place == GroundPlace.sea || place == GroundPlace.river) {
      if (frost > land.limits.sea) return const <String>[];
      settings['seaLayers'] = <Json>[
        <String, dynamic>{'palette': <Json>[<String, dynamic>{'block': 'minecraft:ice'}]},
      ];
      return const <String>[];
    }
    if (frost > land.limits.sea + _warm) return <String>['Snow lies only from ${(frost - land.limits.sea).round()} blocks above the sea and is left out'];
    snow.add(<String, dynamic>{'chance': 1, 'palette': <Json>[<String, dynamic>{'block': 'minecraft:snow'}]});
    return const <String>[];
  }

  bool get _freezes => biome.features.any((List<String> step) => step.any((String key) => land.files.placed(key)?['feature'] is Json &&
      typeOf(asJson(land.files.placed(key)!['feature'])) == 'freeze_top_layer'));
}
