/// What a place of the ground can turn out to be, as questions about its noises and its height.
library;

import 'dart:math' as math;

import 'mod_ground_noise.dart';
import 'mod_ground_rules.dart';

sealed class GroundTree {
  const GroundTree();

  /// Every block in it, null for the rock below the rules.
  Iterable<GroundRule?> get leaves;
  int get size => 0;
}

final class GroundLeaf extends GroundTree {
  /// A [GroundBlock], [GroundBands], or null where no rule is met.
  final GroundRule? found;
  const GroundLeaf(this.found);
  @override
  Iterable<GroundRule?> get leaves => <GroundRule?>[found];
}

/// Asks whether [noise], or the height without one, lies below [at].
final class GroundSplit extends GroundTree {
  final String? noise;
  final double at;
  final GroundTree below, above;
  const GroundSplit(this.noise, this.at, this.below, this.above);
  @override
  Iterable<GroundRule?> get leaves => below.leaves.followedBy(above.leaves);
  @override
  int get size => below.size + above.size + 1;
}

/// Asks a random number of every block.
final class GroundRoll extends GroundTree {
  final RollTest test;
  final GroundTree met, not;
  const GroundRoll(this.test, this.met, this.not);
  @override
  Iterable<GroundRule?> get leaves => met.leaves.followedBy(not.leaves);
  @override
  int get size => met.size + not.size + 1;
}

/// Asks one test after the other until one is met, for rules with too many noises for a tree.
final class GroundCases extends GroundTree {
  final List<(GroundTest, GroundRule?)> cases;
  const GroundCases(this.cases);
  @override
  Iterable<GroundRule?> get leaves => <GroundRule?>[for (final (GroundTest _, GroundRule? found) in cases) found, null];
}

String _text(GroundRule? rule) => switch (rule) {
  final GroundBlock block => block.text,
  GroundBands() => 'bands',
  _ => '',
};

/// Whether two trees give the same blocks. Heights may lie [near] each other.
bool sameTree(GroundTree one, GroundTree other, {double near = 0}) => switch ((one, other)) {
  (GroundLeaf(found: final GroundRule? a), GroundLeaf(found: final GroundRule? b)) => _text(a) == _text(b),
  (final GroundSplit a, final GroundSplit b) =>
    a.noise == b.noise &&
        (a.at == b.at || a.noise == null && (a.at - b.at).abs() <= near) &&
        sameTree(a.below, b.below, near: near) &&
        sameTree(a.above, b.above, near: near),
  (final GroundRoll a, final GroundRoll b) =>
    a.test.name == b.test.name && sameTree(a.met, b.met, near: near) && sameTree(a.not, b.not, near: near),
  (GroundCases(cases: final List<(GroundTest, GroundRule?)> a), GroundCases(cases: final List<(GroundTest, GroundRule?)> b)) =>
    a.length == b.length &&
        <int>[for (int i = 0; i < a.length; i++) i].every((int i) => _text(a[i].$2) == _text(b[i].$2) && _sameTest(a[i].$1, b[i].$1, near)),
  _ => false,
};

bool _sameTest(GroundTest one, GroundTest other, double near) => switch ((one, other)) {
  (Always(met: final bool a), Always(met: final bool b)) => a == b,
  (NotTest(test: final GroundTest a), NotTest(test: final GroundTest b)) => _sameTest(a, b, near),
  (AboveTest(y: final double a), AboveTest(y: final double b)) => (a - b).abs() <= near,
  (final NoiseTest a, final NoiseTest b) => a.noise == b.noise && a.least == b.least && a.most == b.most,
  (final RollTest a, final RollTest b) => a.name == b.name,
  (final GroupTest a, final GroupTest b) =>
    a.all == b.all &&
        a.tests.length == b.tests.length &&
        <int>[for (int i = 0; i < a.tests.length; i++) i].every((int i) => _sameTest(a.tests[i], b.tests[i], near)),
  _ => false,
};

/// Where the ground is, and what is known of it.
class GroundSite {
  /// The heights of the ground, and the sea of the dimension.
  final int low, high, sea;

  /// Above this height it freezes.
  final double frost;
  final bool cave;
  const GroundSite({required this.low, required this.high, required this.sea, required this.frost, this.cave = false});
}

/// One layer of the ground: [depth] blocks from the top or the ceiling, with the tests for depth that are met there.
class GroundBand {
  final double depth;
  final Set<GroundTest> within;
  final bool upper, ceiling, steep;
  const GroundBand(this.depth, this.within, {required this.upper, this.ceiling = false, this.steep = false});
}

/// Turns the rules of a band into a tree.
class GroundPlan {
  /// The questions that a tree may ask, and the cases that a formula can hold one after the other.
  static const int _mostSplits = 60, _mostCases = 200;

  /// Smaller parts of the ground are left out.
  static const double _least = .004, _leastHeights = .025;

  /// How deep the surface depth of Minecraft reaches on average.
  static const double depths = 3;
  final GroundSite site;
  final GameNoise? Function(String key) noise;

  /// Whether some rules were left out, because there are too many of them.
  bool cut = false;
  GroundPlan(this.site, this.noise);

  late GroundBand _band;
  final Map<String?, (double, double)> _known = <String?, (double, double)>{};
  final Map<RollTest, bool> _rolled = <RollTest, bool>{};
  int _splits = 0;
  (String?, double)? _split;
  RollTest? _roll;

  /// How far below the ground a height is asked for. In a cave nobody knows how high that is.
  double get _down => site.cave ? 0 : _band.depth - 1;

  GroundTree of(GroundRule rules, GroundBand band) {
    _band = band;
    final GroundRule left = _reduce(rules);
    _known.clear();
    _rolled.clear();
    _splits = 0;
    final GroundTree tree = _grow(left);
    if (_splits <= _mostSplits) return tree;
    final List<(GroundTest, GroundRule?)> cases = <(GroundTest, GroundRule?)>[];
    _list(left, const <GroundTest>[], cases);
    cut |= cases.length > _mostCases;
    return GroundCases(cases.take(_mostCases).toList());
  }

  /// The rules without everything that is known about the band.
  GroundRule _reduce(GroundRule rule) {
    switch (rule) {
      case GroundBlock() || GroundBands():
        return rule;
      case GroundList(:final List<GroundRule> rules):
        final List<GroundRule> left = <GroundRule>[];
        for (final GroundRule each in rules) {
          final GroundRule next = _reduce(each);
          next is GroundList ? left.addAll(next.rules) : left.add(next);
          if (left.lastOrNull is GroundBlock || left.lastOrNull is GroundBands) break;
        }
        return GroundList(left);
      case GroundWhen(:final GroundTest test, :final GroundRule then):
        final GroundTest met = _test(test);
        if (met is Always) return met.met ? _reduce(then) : const GroundList(<GroundRule>[]);
        final GroundRule left = _reduce(then);
        return left is GroundList && left.rules.isEmpty ? left : GroundWhen(met, left);
    }
  }

  GroundTest _test(GroundTest test) {
    switch (test) {
      case NotTest(:final GroundTest test):
        final GroundTest inner = _test(test);
        return inner is Always ? Always(!inner.met) : NotTest(inner);
      case GroupTest(:final List<GroundTest> tests, :final bool all):
        final List<GroundTest> left = <GroundTest>[];
        for (final GroundTest each in tests) {
          final GroundTest next = _test(each);
          if (next is! Always) {
            left.add(next);
          } else if (next.met != all) {
            return next;
          }
        }
        return left.isEmpty ? Always(all) : left.length == 1 ? left.single : GroupTest(left, all: all);
      case NoiseTest(noise: final String key, :final double least, :final double most):
        final GameNoise? noise = this.noise(key);
        if (noise == null) return const Always(false);
        final double from = noise.share(least), to = noise.share(most);
        if (to - from < _least) return const Always(false);
        if (to - from > 1 - _least) return const Always(true);
        return NoiseTest(key, from < _least ? double.negativeInfinity : least, to > 1 - _least ? double.infinity : most);
      case RollTest(:final int sure, :final int none):
        if (site.high < sure + _down + 1) return const Always(true);
        return site.low >= none + _down ? const Always(false) : test;
      case HeightTest(:final int y, :final int depths, :final bool fromTop):
        return _above(y + depths * GroundPlan.depths + (fromTop ? -1 : _down));
      case WaterTest(:final int offset, :final int depths, :final bool fromTop):
        if (site.cave) return const Always(true);
        final double least = site.sea + offset + depths * GroundPlan.depths + (fromTop ? -1 : _down);
        return _above(math.min(least, site.sea - 1));
      case FrozenTest():
        return _above(site.frost);
      case AboveTest() || Always():
        return test;
      case DepthTest():
        return Always(_band.within.contains(test));
      case SteepTest():
        return Always(_band.steep);
      case HoleTest():
        return const Always(false);
      case UpperTest():
        return Always(_band.upper);
    }
  }

  GroundTest _above(double y) {
    final double all = (site.high - site.low) * _leastHeights;
    if (y <= site.low + all) return const Always(true);
    return y >= site.high - all ? const Always(false) : AboveTest(y);
  }

  static void _list(GroundRule rule, List<GroundTest> met, List<(GroundTest, GroundRule?)> into) {
    switch (rule) {
      case GroundBlock() || GroundBands():
        into.add((met.isEmpty ? const Always(true) : met.length == 1 ? met.single : GroupTest(met, all: true), rule));
      case GroundList(:final List<GroundRule> rules):
        for (final GroundRule each in rules) {
          _list(each, met, into);
        }
      case GroundWhen(:final GroundTest test, :final GroundRule then):
        _list(then, <GroundTest>[...met, test], into);
    }
  }

  GroundTree _grow(GroundRule rules) {
    _split = null;
    _roll = null;
    final GroundRule? found = _first(rules);
    if (!_open) return GroundLeaf(found);
    if (++_splits > _mostSplits) return const GroundLeaf(null);
    if (_split case (final String? noise, final double at)) {
      final (double, double)? before = _known[noise];
      final (double low, double high) = before ?? (double.negativeInfinity, double.infinity);
      _known[noise] = (low, at);
      final GroundTree below = _grow(rules);
      _known[noise] = (at, high);
      final GroundTree above = _grow(rules);
      before == null ? _known.remove(noise) : _known[noise] = before;
      return sameTree(below, above) ? below : GroundSplit(noise, at, below, above);
    }
    final RollTest roll = _roll!;
    _rolled[roll] = true;
    final GroundTree met = _grow(rules);
    _rolled[roll] = false;
    final GroundTree not = _grow(rules);
    _rolled.remove(roll);
    return sameTree(met, not) ? met : GroundRoll(roll, met, not);
  }

  bool get _open => _split != null || _roll != null;

  GroundRule? _first(GroundRule rule) {
    switch (rule) {
      case GroundBlock() || GroundBands():
        return rule;
      case GroundList(:final List<GroundRule> rules):
        for (final GroundRule each in rules) {
          final GroundRule? found = _first(each);
          if (found != null || _open) return found;
        }
        return null;
      case GroundWhen(:final GroundTest test, :final GroundRule then):
        return _met(test) == true ? _first(then) : null;
    }
  }

  /// Null where the answer needs another split.
  bool? _met(GroundTest test) {
    switch (test) {
      case NotTest(:final GroundTest test):
        final bool? met = _met(test);
        return met == null ? null : !met;
      case GroupTest(:final List<GroundTest> tests, :final bool all):
        for (final GroundTest each in tests) {
          final bool? met = _met(each);
          if (met != all) return met;
        }
        return all;
      case NoiseTest(:final String noise, :final double least, :final double most):
        final bool? enough = _atLeast(noise, least);
        if (enough != true) return enough;
        final bool? over = _atLeast(noise, most);
        return over == null ? null : !over;
      case AboveTest(:final double y):
        return _atLeast(null, y);
      case RollTest():
        final bool? known = _rolled[test];
        if (known == null) _roll = test;
        return known;
      case Always(:final bool met):
        return met;
      case _:
        return false;
    }
  }

  bool? _atLeast(String? noise, double value) {
    final (double low, double high) = _known[noise] ?? (double.negativeInfinity, double.infinity);
    if (value <= low) return true;
    if (value >= high) return false;
    _split = (noise, value);
    return null;
  }
}
