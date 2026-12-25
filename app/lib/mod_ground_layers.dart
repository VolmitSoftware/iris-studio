/// Layers and palettes of Iris for what the rules of a datapack lay.
library;

import 'dart:math' as math;

import 'atlas.dart' show Json;
import 'iris_values.dart';
import 'mod_ground_bands.dart';
import 'mod_ground_noise.dart';
import 'mod_ground_rules.dart';
import 'mod_ground_spread.dart';
import 'mod_ground_tree.dart';
import 'mod_values.dart';

/// Blocks with the noise that mixes them.
class GroundMix {
  final List<Json> palette;
  final Json? style;
  const GroundMix(this.palette, [this.style]);

  /// Whether every block has a place in the noise of its own, so that the noise sees how deep a block lies.
  bool get solid => style != null && style!['seed'] == null;
}

/// Writes trees as palettes. What a palette cannot say becomes a formula in [files].
class GroundPainter {
  static const int _mostWeight = 1000;

  /// How far the share of a block may lie from the original.
  static const double _close = .002;

  /// Iris moves a layer sideways by a block for each block down. This is where a noise stays in its place.
  static const String _place = '(x - y, z + y)';

  /// How many times its thickness the patches of a layer have to be wide, so that nobody sees that.
  static const double _lean = 2.5;
  final GameNoise? Function(String key) noise;
  final int sea;

  /// The block below the rules.
  final Json rock;

  /// Noises that change with the height.
  final Set<String> solid;

  /// Where the formulas go, without `expressions/`.
  final String folder;

  /// The formulas by their keys.
  final Map<String, Json> files = <String, Json>{};
  GroundPainter(this.noise, {required this.sea, required this.rock, required this.folder, this.solid = const <String>{}});

  Json blockOf(GroundRule? leaf) => leaf is GroundBlock ? leaf.block : rock;

  /// The palette for a layer of up to [thick] blocks.
  GroundMix mix(GroundTree tree, {int thick = 1}) => switch (tree) {
    GroundLeaf(:final GroundRule? found) when found is! GroundBands => GroundMix(<Json>[blockOf(found)]),
    _ => _row(tree, thick) ?? _formula(<(GroundTest?, GroundTree)>[(null, tree)]),
  };

  /// The palette for a whole ground in a single layer, whose formula can tell how deep a block lies. Each tree goes
  /// down to the end of its test, and the last one to the end of the layer.
  GroundMix stack(List<(GroundTest?, GroundTree)> trees) => _formula(trees);

  /// Without a seed, Iris samples a style for every block instead of every column. A formula samples as it says, and
  /// noises without a seed would all be the same one there.
  Json style(String key, GameNoise noise, {bool seeded = false}) {
    final int octaves = noise.octaves.length.clamp(IrisGeneratorStyle.MIN_OCTAVES, IrisSpread.mostOctaves);
    return <String, dynamic>{
      'style': IrisSpread.style,
      if (octaves != IrisGeneratorStyle.octaves) 'octaves': octaves,
      'zoom': rounded((noise.reach / IrisSpread.reach(octaves, solid: solid.contains(key)) * 1000).round() / 1000),
      // The same noise has the same patches in every layer and every biome.
      if (seeded || !solid.contains(key)) 'seed': _seed(key),
    };
  }

  static int _seed(String text) => text.codeUnits.fold(17, (int hash, int unit) => (hash * 31 + unit) & 0x3fffffff);

  /// The value of the style of Iris that is as rare as [at] is in Minecraft.
  double _value(String key, double at) {
    final GameNoise noise = this.noise(key)!;
    return IrisSpread.value(noise.share(at), noise.octaves.length.clamp(1, IrisSpread.mostOctaves), solid: solid.contains(key));
  }

  /// Blocks in the order in which a single noise passes them.
  GroundMix? _row(GroundTree tree, int thick) {
    String? key;
    final List<(double, GroundRule?)> parts = <(double, GroundRule?)>[];
    bool walk(GroundTree at, double most) {
      switch (at) {
        case GroundLeaf(found: GroundBands()):
          return false;
        case GroundLeaf(:final GroundRule? found):
          if (parts.isNotEmpty && sameTree(GroundLeaf(parts.last.$2), at)) parts.removeLast();
          parts.add((most, found));
          return true;
        case GroundSplit(:final String? noise, at: final double middle, :final GroundTree below, :final GroundTree above):
          if (noise == null || key != null && key != noise) return false;
          key = noise;
          return walk(below, middle) && walk(above, most);
        case GroundRoll() || GroundCases():
          return false;
      }
    }

    if (!walk(tree, double.infinity)) return null;
    final List<int> weights = _weights(<double>[
      for (final (double most, GroundRule? _) in parts.take(parts.length - 1)) _value(key!, most),
    ]);
    return GroundMix(<Json>[
      for (int i = 0; i < parts.length; i++)
        <String, dynamic>{...blockOf(parts[i].$2), if (weights[i] != IrisBlockData.weight) 'weight': weights[i]},
    ], _upright(key!, thick));
  }

  /// The style of a palette. In a thick layer with small patches a formula keeps them from leaning over.
  Json _upright(String key, int thick) {
    final GameNoise noise = this.noise(key)!;
    if (solid.contains(key) || thick * _lean < noise.reach) return style(key, noise);
    return _file(<String, dynamic>{
      'functions': <Json>[<String, dynamic>{'name': 'noise1', 'styleValue': style(key, noise)}],
      'expression': 'noise1$_place',
    });
  }

  /// The style that draws a formula. Equal ones share a file.
  Json _file(Json file) {
    String key = files.keys.firstWhere((String key) => '${files[key]}' == '$file', orElse: () => '');
    if (key.isEmpty) files[key = '$folder/${files.length + 1}'] = file;
    return <String, dynamic>{'style': IrisSpread.style, 'expression': key};
  }

  /// Weights for blocks that change at the values [ends]. A palette of n blocks turns from one to the next half a step
  /// before it, because its first and its last block get only half a step.
  static List<int> _weights(List<double> ends) {
    List<int> best = List<int>.filled(ends.length + 1, 1);
    double least = double.infinity;
    for (int count = ends.length + 1; count <= _mostWeight; count++) {
      double worst = 0;
      int before = 0;
      final List<int> weights = <int>[];
      for (final double end in ends) {
        final int next = math.max(before + 1, (end * (count - 1) + .5).round());
        worst = math.max(worst, ((next - .5) / (count - 1) - end).abs());
        weights.add(next - before);
        before = next;
      }
      if (before >= count || worst >= least) continue;
      best = <int>[...weights, count - before];
      least = worst;
      if (worst <= _close) break;
    }
    return best;
  }

  GroundMix _formula(List<(GroundTest?, GroundTree)> trees) {
    final List<Json> palette = <Json>[];
    final Map<String, int> places = <String, int>{};
    final int bands = terracottaBands().length;
    int count = 0;
    for (final GroundRule? leaf in trees.expand(((GroundTest?, GroundTree) each) => each.$2.leaves)) {
      final bool banded = leaf is GroundBands;
      places.putIfAbsent(banded ? _bands : '${blockOf(leaf)}', () {
        banded ? palette.addAll(bandPalette()) : palette.add(blockOf(leaf));
        return (count += banded ? bands : 1) - (banded ? bands : 1);
      });
    }
    final Map<String, Json> functions = <String, Json>{};
    bool sea = false;
    String height() {
      functions['ground'] = const <String, dynamic>{'engineStreamValue': 'HEIGHT'};
      sea = true;
      return 'ground$_place - sea';
    }

    final Map<String, String> names = <String, String>{};
    String value(String key) {
      final String name = names.putIfAbsent(key, () => 'noise${names.length + 1}');
      final bool deep = solid.contains(key);
      functions[name] = <String, dynamic>{'styleValue': style(key, noise(key)!, seeded: true), if (deep) 'args': 3};
      return deep ? '$name(x, y, z)' : '$name$_place';
    }

    // The value that a noise has in Minecraft.
    String original(String key) {
      final GameNoise noise = this.noise(key)!;
      final double low = _value(key, noise.at(.1)), high = _value(key, noise.at(.9));
      final double wide = (noise.at(.9) - noise.at(.1)) / (high - low);
      return '(${value(key)} - ${_number(low - noise.at(.1) / wide)}) * ${_number(wide)}';
    }

    String below(String? key, double at) => key == null
        // The highest water block is the height of the sea in Iris, and lies one below it in Minecraft.
        ? '${height()} < ${_number(at - this.sea + .5)}'
        : '${value(key)} < ${_number(_value(key, at))}';
    String rolled(RollTest test) {
      functions['roll'] = const <String, dynamic>{'styleValue': <String, dynamic>{'style': 'STATIC'}, 'args': 3};
      final double most = test.none - this.sea + .5, wide = math.max(1, test.none - test.sure).toDouble();
      return 'roll(x, y, z) * ${_number(wide)} < ${_number(most)} - (${height()})';
    }

    String met(GroundTest test) => switch (test) {
      Always(:final bool met) => met ? '1' : '0',
      NotTest(:final GroundTest test) => '(${met(test)}) = 0',
      GroupTest(:final List<GroundTest> tests, :final bool all) =>
        <String>[for (final GroundTest each in tests) '(${met(each)})'].join(all ? ' && ' : ' || '),
      NoiseTest(:final String noise, :final double least, :final double most) => <String>[
        if (least > double.negativeInfinity) '${value(noise)} >= ${_number(_value(noise, least))}',
        if (most < double.infinity) below(noise, most),
      ].join(' && '),
      AboveTest(:final double y) => '(${below(null, y)}) = 0',
      final RollTest roll => rolled(roll),
      _ => '0',
    };
    String leaf(GroundRule? found) {
      if (found is! GroundBands) return _number(places['${blockOf(found)}']! / math.max(1, count - 1));
      final String first = places[_bands] == 0 ? '' : '${places[_bands]} + ';
      final String moved = noise(_offset) == null ? '' : ' + floor(${original(_offset)} * 4 + 0.5)';
      return '($first(floor(${height()} - y + 0.5)$moved + ${bands * 10}) % $bands) / ${count - 1}';
    }

    String end(GroundTest? test) => switch (test) {
      DepthTest(:final int offset, :final bool surface, :final int second) => <String>[
        '${1 + offset}',
        if (surface) 'floor(${original(surfaceNoise)} * 2.75 + 3.125)',
        if (second > 0) 'floor((${original(secondNoise)} + 1) * ${_number(second / 2)})',
      ].join(' + '),
      _ => _number((UpperTest.least + UpperTest.most) / 2),
    };

    String write(GroundTree tree) => switch (tree) {
      GroundLeaf(:final GroundRule? found) => leaf(found),
      GroundSplit(:final String? noise, :final double at, below: final GroundTree under, :final GroundTree above) =>
        'if(${below(noise, at)}, ${write(under)}, ${write(above)})',
      GroundRoll(:final RollTest test, met: final GroundTree yes, :final GroundTree not) => 'if(${rolled(test)}, ${write(yes)}, ${write(not)})',
      GroundCases(:final List<(GroundTest, GroundRule?)> cases) => cases.reversed.fold(
        leaf(null),
        (String rest, (GroundTest, GroundRule?) each) => each.$1 is Always ? leaf(each.$2) : 'if(${met(each.$1)}, ${leaf(each.$2)}, $rest)',
      ),
    };

    String formula = write(trees.last.$2);
    for (final (GroundTest? test, GroundTree tree) in trees.reversed.skip(1)) {
      formula = 'if(y < ${end(test)}, ${write(tree)}, $formula)';
    }
    final Json file = <String, dynamic>{
      if (sea)
        'variables': const <Json>[<String, dynamic>{'name': 'sea', 'engineValue': 'FLUID_HEIGHT'}],
      if (functions.isNotEmpty)
        'functions': <Json>[
          for (final MapEntry<String, Json>(:String key, :Json value) in functions.entries) <String, dynamic>{'name': key, ...value},
        ],
      'expression': formula,
    };
    return GroundMix(palette, _file(file));
  }

  /// The noises that say how deep the ground is, and the one that moves the bands up and down.
  static const String surfaceNoise = 'minecraft:surface', secondNoise = 'minecraft:surface_secondary', _offset = 'minecraft:clay_bands_offset';
  static const String _bands = 'bands';

  static String _number(double value) {
    final String text = value.toStringAsFixed(4).replaceFirst(RegExp(r'\.?0+$'), '');
    return text == '-0' ? '0' : text;
  }
}

/// How many blocks a layer has, from the depths between which it lies.
({int least, int most}) thicknessOf(List<double> from, List<double> to) {
  final ({double least, double most}) span = IrisSpread.span(<double>[for (int i = 0; i < from.length; i++) math.max(0, to[i] - from[i])]);
  final int least = math.max(IrisBiomePaletteLayer.minHeightRange.min.toInt(), span.least.round());
  final int most = math.max(least, span.most.round());
  return (least: least, most: most.clamp(IrisBiomePaletteLayer.maxHeightRange.min.toInt(), IrisBiomePaletteLayer.maxHeightRange.max.toInt()));
}
