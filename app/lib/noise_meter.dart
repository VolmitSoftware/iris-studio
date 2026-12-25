import 'dart:collection';
import 'dart:math' as math;
import 'dart:typed_data';

import 'atlas.dart' show Json;
import 'iris_noise.dart';
import 'noise_graph.dart';
import 'pack.dart';
import 'pack_noise.dart';
import 'sketches.dart' show SketchCancelled;
import 'turn.dart';

/// The noises to measure, by the path of a file or the name of a style. [all] are those that the pack can run.
typedef CostRequest = ({List<String> wanted, List<String> all});

/// [cost] is null for a noise that cannot be measured. It comes more than once while it becomes better. [done] is the
/// part of the work that is behind.
typedef OnCost = void Function(String source, double? cost, double done);

/// Measures how much longer noises take than one layer of simplex. [now] counts microseconds.
Future<void> measureCosts(PackNoise noise, Pack pack, CostRequest request, bool Function() active, OnCost onCost,
    {double Function()? now}) async {
  final _Meter meter = _Meter(noise, pack, now ?? _clock(), active);
  await meter.start(request.all);
  final Map<String, List<double>> found = <String, List<double>>{};
  // The rounds are apart in time, so whatever slows the computer down for a moment is only in one of them.
  final Queue<String> left = Queue<String>.of(<String>[...request.wanted, ...request.wanted]);
  int done = 0;
  while (left.isNotEmpty) {
    final String source = left.removeFirst();
    final double? cost = await meter.cost(source);
    final List<double> costs = found[source] ??= <double>[];
    if (cost != null) costs.add(cost);
    costs.sort();
    // Whatever gets in the way makes a noise slower, so the two lowest are the ones to believe.
    final List<double> low = costs.take(2).toList();
    if (low.length == 2 && low.last - low.first > .1 * math.max(1, low.first) && costs.length < _mostTimes) left.add(source);
    onCost(source, low.isEmpty ? null : _middle(low), ++done / (done + left.length));
  }
}

const int _mostTimes = 5;

/// The value in the middle, or between the two in the middle.
double _middle(List<double> values) {
  final List<double> sorted = <double>[...values]..sort();
  return (sorted[(sorted.length - 1) ~/ 2] + sorted[sorted.length ~/ 2]) / 2;
}

double Function() _clock() {
  final Stopwatch watch = Stopwatch()..start();
  return () => watch.elapsedMicroseconds.toDouble();
}

/// A terrain shape that has a noise [copies] times. It is timed in short bursts, and the fastest ones had the processor
/// to themselves.
class _Timed {
  // Iris reads up to four rows on one thread, and twelve hold whole cells of every grid that it reads between.
  static const int _rows = 4, _whole = 3, _mostCalls = 8 * _whole, _best = 3, _fewest = 6;
  static const List<int> widths = <int>[16, 64, 256, 1024];
  final IrisField field;
  final int copies;
  int width = widths.last, calls = _whole, _row = 0;
  final List<double> _bursts = <double>[];
  _Timed(this.field, this.copies);

  /// Goes on to places that Iris has not read yet, because it remembers those behind.
  void run(Float32List target) {
    final Float32List row = Float32List.sublistView(target, 0, width * _rows);
    for (int i = 0; i < calls; i++, _row += _rows) {
      field.fill(row, NoiseArea(z: _row.toDouble(), width: width, height: _rows), 0, _rows);
    }
  }

  /// Keeps the time of a place in nanoseconds.
  void took(double micros) => _bursts
    ..add(micros * 1000 / (width * _rows * calls))
    ..sort();

  /// Makes a burst that took [micros] longer than [least].
  void stretch(double micros, double least) => calls = math.min(_mostCalls, calls * math.max(1, (least / math.max(1, micros)).round()));

  bool get sure => _bursts.length >= _fewest && _bursts[_best - 1] < _bursts.first * 1.04;
  double get nanos => _bursts.take(_best).fold<double>(0, (double sum, double burst) => sum + burst) / math.min(_best, _bursts.length);
  void forget() => _bursts.clear();
}

/// Reading a place takes time besides the noise, most of it on the way out of Iris. A terrain shape without layers
/// takes only that time.
class _Meter {
  static const int _simplexes = 8, _mostCopies = 64, _most = 16, _near = 5, _seed = 1;
  static const double _burst = 1500, _long = 20000, _pause = 8000;
  static const Json _simplex = <String, dynamic>{'style': <String, dynamic>{'style': 'SIMPLEX'}};
  final PackNoise _noise;
  final Pack _pack;
  final double Function() _now;
  final bool Function() _active;
  final Float32List _target = Float32List(_Timed.widths.last * _Timed._rows);
  late final _Timed _nothing, _simple;
  final List<double> _around = <double>[], _units = <double>[];
  final Map<String, int> _copies = <String, int>{};
  double _least = _burst, _rested = 0;
  _Meter(this._noise, this._pack, this._now, this._active);

  Future<void> start(List<String> all) async {
    _least = math.max(_burst, _tick() * 12);
    _rested = _now();
    _nothing = _shape(const <String, dynamic>{NoiseGraph.root: <dynamic>[]}, 1);
    _simple = _shape(<String, dynamic>{NoiseGraph.root: List<Json>.filled(_simplexes, _simplex)}, _simplexes);
    // Compiled code is fast while it has seen a single noise, and slower for good after the others.
    for (final String source in all) {
      if (_open(source, 1) case final _Timed timed?) await _widen(timed);
    }
    for (final _Timed each in <_Timed>[_nothing, _simple]) {
      double least = double.infinity;
      for (int i = 0; i < _most; i++) {
        least = math.min(least, await _run(each));
      }
      each.stretch(least, _least);
    }
  }

  /// The smallest step of the clock. Browsers make it large.
  double _tick() {
    final double start = _now();
    double next = start;
    while (next == start) {
      next = _now();
    }
    return next - start;
  }

  /// Null when Iris cannot run it. A terrain shape of the pack comes once, because some of its work is not done by its
  /// layers.
  _Timed? _open(String source, int copies) {
    final String folder = source.split('/').first;
    if (folder != source && !_pack.files.containsKey(source)) return null;
    try {
      if (folder == 'generators') return _shape(_pack.read(source), 1);
      final Json layer = <String, dynamic>{
        'style': <String, dynamic>{
          if (folder == 'expressions')
            'expression': source.substring('expressions/'.length, source.length - '.json'.length)
          else
            'style': source,
        },
      };
      return _shape(<String, dynamic>{NoiseGraph.root: List<Json>.filled(copies, layer)}, copies);
    } on FormatException {
      return null;
    }
  }

  _Timed _shape(Json shape, int copies) => _Timed(_noise.once(_pack, NoiseKind.generator, shape, _seed), copies);

  /// Reads more places at once until it takes long, and returns the last time.
  Future<double> _widen(_Timed timed) async {
    double took = 0;
    for (final int width in _Timed.widths) {
      timed.width = width;
      took = await _run(timed);
      if (took > _long) break;
    }
    return took;
  }

  Future<double> _run(_Timed timed) async {
    if (_now() - _rested >= _pause) {
      await nextTurn();
      _rested = _now();
    }
    if (!_active()) throw const SketchCancelled();
    final double start = _now();
    timed.run(_target);
    return _now() - start;
  }

  /// As many copies as fill a burst.
  Future<_Timed?> _fill(String source) async {
    if (_copies[source] case final int known?) return _open(source, known);
    final _Timed? one = _open(source, 1);
    if (one == null) return null;
    double least = await _widen(one);
    if (least > _long || source.startsWith('generators/')) return one;
    double around = double.infinity;
    for (int i = 0; i < 3; i++) {
      least = math.min(least, await _run(one));
      around = math.min(around, await _run(_nothing) / _nothing.calls * one.calls);
    }
    int copies = 1;
    while (copies < _mostCopies && copies * math.max(0, least - around) < _least) {
      copies *= 2;
    }
    _copies[source] = copies;
    return copies == 1 ? one : _open(source, copies);
  }

  Future<double?> cost(String source) async {
    final _Timed? timed = await _fill(source);
    if (timed == null) return null;
    timed.stretch(math.min(await _widen(timed), await _run(timed)), _least);
    final List<_Timed> all = <_Timed>[timed, _simple, _nothing];
    for (final _Timed each in all) {
      each.forget();
    }
    for (int i = 0; i < _most && !all.every((_Timed each) => each.sure); i++) {
      for (final _Timed each in all) {
        each.took(await _run(each));
      }
    }
    _keep(_around, _nothing.nanos);
    _keep(_units, _simple.nanos);
    final double around = _middle(_around), unit = (_middle(_units) - around) / _simplexes;
    return unit > 0 ? math.max(0, (timed.nanos - around) / timed.copies / unit) : null;
  }

  static void _keep(List<double> values, double value) {
    if (values.length == _near) values.removeAt(0);
    values.add(value);
  }
}
