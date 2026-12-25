import 'dart:convert';
import 'dart:math' as math;

import 'atlas.dart' show Json;
import 'resources.dart' show targetPath;

/// The lists of a result.
enum SpeedKind {
  stages('Stages', .1),
  biomes('Biomes', .08),
  regions('Regions', .08),
  objects('Objects', .2),
  structures('Structures', .15);

  final String title;

  /// How far a line can differ in the next run of the same pack, even when its rounds agree.
  final double between;
  const SpeedKind(this.title, this.between);
}

double _mean(List<double> rounds) => rounds.isEmpty ? 0 : rounds.reduce((double a, double b) => a + b) / rounds.length;

List<double> _sum(List<double> a, List<double> b) => <double>[for (int i = 0; i < a.length; i++) a[i] + b[i]];

/// One stage, biome, region, object or structure of a result, in milliseconds of CPU time for each round.
class SpeedLine {
  /// Its key in the pack, or what Iris calls the stage.
  final String name;

  /// Null for a stage.
  final String? file;

  /// The chunks of a biome or region, or how often an object or structure was placed.
  final double count;

  /// What a chunk of the place costs, or what the object adds to every chunk.
  final List<double> millis;

  /// What placing an object or structure once costs. 0 for the others.
  final double each;
  SpeedLine(this.name, this.file, this.count, this.millis, this.each);

  late final double cost = _mean(millis);

  static List<double> _numbers(Object? list) => <double>[
    for (final dynamic value in list as List<dynamic>) double.parse((value as num).toStringAsPrecision(4)),
  ];

  static List<SpeedLine> _read(SpeedKind kind, List<dynamic> lines) {
    final Map<String, SpeedLine> all = <String, SpeedLine>{};
    for (final dynamic each in lines) {
      final Json line = each as Json;
      final String name = (line['name'] as String).split('#').first;
      final double count = (line['count'] as num).toDouble();
      final Object? placing = line['each'];
      final SpeedLine next = SpeedLine(
        name,
        kind == SpeedKind.stages ? null : targetPath(kind.name, name),
        count,
        _numbers(line['millis']),
        placing == null ? 0 : _mean(_numbers(placing)),
      );
      all.update(name, (SpeedLine known) => known._with(next), ifAbsent: () => next);
    }
    return all.values.toList()..sort((SpeedLine a, SpeedLine b) => b.cost.compareTo(a.cost));
  }

  /// Another variant of the same recipe.
  SpeedLine _with(SpeedLine other) => SpeedLine(
    name,
    file,
    count + other.count,
    _sum(millis, other.millis),
    (each * count + other.each * other.count) / (count + other.count),
  );

  Json toJson() => <String, dynamic>{
    'name': name,
    'count': count,
    'millis': millis,
    if (each > 0) 'each': <double>[each],
  };
}

/// What changed between two results.
class SpeedChange {
  final double before, after;

  /// A smaller difference says nothing.
  final double variation;
  SpeedChange._(this.before, this.after, this.variation);

  /// [between] is the part by which two runs of the same pack differ.
  factory SpeedChange._of(List<double> before, List<double> after, double between) {
    final double from = _mean(before), to = _mean(after);
    return SpeedChange._(from, to, math.max(2.8 * _spread(<List<double>>[before, after]), between * math.max(from, to)));
  }

  /// The standard error of the difference of two means.
  static double _spread(List<List<double>> runs) {
    double sum = 0;
    for (final List<double> rounds in runs) {
      if (rounds.length < 2) continue;
      final double mean = _mean(rounds);
      for (final double round in rounds) {
        sum += (round - mean) * (round - mean) / (rounds.length - 1) / rounds.length;
      }
    }
    return math.sqrt(sum);
  }

  double get difference => after - before;
  double get percent => before == 0 ? 0 : 100 * difference / before;
  bool get isNone => difference.abs() <= variation;
}

/// A line of one result beside the same line of the other.
class SpeedRow {
  final SpeedKind kind;
  final SpeedLine? before, after;
  SpeedRow(this.kind, this.before, this.after);

  SpeedLine get _line => after ?? before!;
  String get name => _line.name;
  String? get file => _line.file;
  double get cost => math.max(before?.cost ?? 0, after?.cost ?? 0);

  late final SpeedChange? change = switch ((before, after)) {
    (final SpeedLine before?, final SpeedLine after?) => SpeedChange._of(before.millis, after.millis, kind.between),
    _ => null,
  };
}

/// What one speed test measured.
class SpeedRun {
  final DateTime at;

  /// The commit of the Iris that ran.
  final String iris;
  final String dimension;
  final int chunks;

  /// What a chunk costs, in milliseconds of CPU time for each round.
  final List<double> total;
  final Map<SpeedKind, List<SpeedLine>> _lines;
  SpeedRun._(this.at, this.iris, this.dimension, this.chunks, this.total, this._lines);

  factory SpeedRun.measured(Json answer, {required DateTime at, required String iris}) => SpeedRun._(
    at,
    iris,
    answer['dimension'] as String,
    answer['chunks'] as int,
    SpeedLine._numbers(answer['total']),
    <SpeedKind, List<SpeedLine>>{
      for (final SpeedKind kind in SpeedKind.values) kind: SpeedLine._read(kind, answer[kind.name] as List<dynamic>),
    },
  );

  factory SpeedRun.from(Json kept) =>
      SpeedRun.measured(kept, at: DateTime.fromMillisecondsSinceEpoch(kept['at'] as int), iris: kept['iris'] as String);

  Json toJson() => <String, dynamic>{
    'at': at.millisecondsSinceEpoch,
    'iris': iris,
    'dimension': dimension,
    'chunks': chunks,
    'total': total,
    for (final SpeedKind kind in SpeedKind.values)
      kind.name: <Json>[for (final SpeedLine line in _lines[kind]!) line.toJson()],
  };

  /// The dearest first.
  List<SpeedLine> operator [](SpeedKind kind) => _lines[kind]!;

  double get cost => _mean(total);

  /// How far the rounds were from their mean.
  double get spread => total.fold(0, (double most, double round) => math.max(most, (round - cost).abs()));

  SpeedChange since(SpeedRun before) => SpeedChange._of(before.total, total, .05);

  /// The lines of [kind], and those that only [before] has.
  List<SpeedRow> rows(SpeedKind kind, SpeedRun? before) {
    final Map<String, SpeedLine> known = <String, SpeedLine>{
      for (final SpeedLine line in before?[kind] ?? const <SpeedLine>[]) line.name: line,
    };
    return <SpeedRow>[
      for (final SpeedLine line in this[kind]) SpeedRow(kind, known.remove(line.name), line),
      for (final SpeedLine gone in known.values) SpeedRow(kind, gone, null),
    ]..sort((SpeedRow a, SpeedRow b) => b.cost.compareTo(a.cost));
  }
}

/// The last results of a project, the newest first.
class SpeedLog {
  static const int most = 10;
  final List<SpeedRun> runs;
  SpeedLog._(this.runs);

  factory SpeedLog.read(String? text) {
    try {
      return SpeedLog._(<SpeedRun>[
        for (final dynamic run in jsonDecode(text ?? '[]') as List<dynamic>) SpeedRun.from(run as Json),
      ]);
    } catch (_) {
      return SpeedLog._(const <SpeedRun>[]);
    }
  }

  String write() => jsonEncode(<Json>[for (final SpeedRun run in runs) run.toJson()]);

  SpeedLog add(SpeedRun run) => SpeedLog._(<SpeedRun>[run, ...runs.take(most - 1)]);

  /// The earlier results that [run] can be compared with.
  List<SpeedRun> like(SpeedRun run) => <SpeedRun>[
    for (final SpeedRun other in runs.skip(runs.indexOf(run) + 1))
      if (other.dimension == run.dimension && other.iris == run.iris) other,
  ];

  SpeedRun? before(SpeedRun run) => like(run).firstOrNull;
}

/// Two or three digits, because the next one changes from run to run.
String millisText(double millis) => '${speedNumber(millis)} ms';

String speedNumber(double millis) {
  final double size = millis.abs();
  if (size < .0005) return '0';
  return millis.toStringAsFixed(size >= 99.95 ? 0 : size >= 9.995 ? 1 : size >= .0995 ? 2 : 3);
}
