import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/speed_run.dart';
import 'package:test/test.dart';

Json _line(String name, List<double> millis, {double count = 100, List<double>? each}) =>
    <String, dynamic>{'name': name, 'count': count, 'millis': millis, 'each': ?each};

/// What Iris writes at the end of a test.
Json _answer({
  String dimension = 'overworld',
  List<double> total = const <double>[20, 21, 22],
  List<Json> stages = const <Json>[],
  List<Json> biomes = const <Json>[],
  List<Json> objects = const <Json>[],
}) => <String, dynamic>{
  'dimension': dimension,
  'chunks': 400,
  'total': total,
  'loading': <double>[900, 900, 900],
  'stages': stages,
  'biomes': biomes,
  'regions': <Json>[],
  'objects': objects,
  'structures': <Json>[],
};

SpeedRun _run(int minute, Json answer, {String iris = 'a'}) => SpeedRun.measured(answer, at: DateTime(2026, 1, 2, 3, minute), iris: iris);

void main() {
  test('a result reads back as it was written', () {
    final SpeedRun run = _run(4, _answer(
      stages: <Json>[_line('Caves', <double>[1, 2, 3])],
      biomes: <Json>[_line('ice/plains', <double>[5, 5, 5], count: 31.5)],
      objects: <Json>[_line('trees/oak', <double>[.25, .25, .25], count: 3, each: <double>[1, 1, 1])],
    ));
    final SpeedRun back = SpeedRun.from(run.toJson());
    expect((back.at, back.iris, back.dimension, back.chunks), (DateTime(2026, 1, 2, 3, 4), 'a', 'overworld', 400));
    expect(back.total, <double>[20, 21, 22]);
    expect(back[SpeedKind.biomes].single.file, 'biomes/ice/plains.json');
    expect(back[SpeedKind.biomes].single.count, 31.5);
    expect(back[SpeedKind.objects].single.each, 1);
    expect(back[SpeedKind.stages].single.file, isNull);
    expect(back.toJson(), run.toJson());
  });

  test('the variants of a recipe are one line', () {
    final SpeedRun run = _run(1, _answer(objects: <Json>[
      _line('procedural/rock#0', <double>[1, 1, 1], count: 1, each: <double>[4, 4, 4]),
      _line('procedural/rock#7', <double>[2, 2, 2], count: 3, each: <double>[8, 8, 8]),
      _line('rock', <double>[.5, .5, .5], count: 2, each: <double>[3, 3, 3]),
    ]));
    final List<SpeedLine> objects = run[SpeedKind.objects];
    expect(objects.map((SpeedLine line) => line.file), <String>['procedural/rock.json', 'objects/rock.iob']);
    expect((objects.first.cost, objects.first.count, objects.first.each), (3, 4, 7));
  });

  test('what costs the most comes first', () {
    final SpeedRun run = _run(1, _answer(stages: <Json>[
      _line('Biomes', <double>[1, 1, 1]),
      _line('Caves', <double>[9, 9, 9]),
      _line('Water', <double>[4, 4, 4]),
    ]));
    expect(run[SpeedKind.stages].map((SpeedLine line) => line.name), <String>['Caves', 'Water', 'Biomes']);
  });

  test('a difference within what the rounds vary is none', () {
    final SpeedRun before = _run(1, _answer(total: <double>[20, 21, 22]));
    expect(_run(2, _answer(total: <double>[21, 22, 23])).since(before).isNone, isTrue);
    final SpeedChange slower = _run(2, _answer(total: <double>[40, 41, 42])).since(before);
    expect((slower.isNone, slower.difference, slower.percent.round()), (false, 20, 95));
    expect(before.since(_run(2, _answer(total: <double>[40, 41, 42]))).difference, -20);
  });

  test('equal rounds still vary from one run to the next', () {
    final SpeedRun before = _run(1, _answer(total: <double>[100, 100, 100]));
    expect(_run(2, _answer(total: <double>[104, 104, 104])).since(before).isNone, isTrue);
    expect(_run(2, _answer(total: <double>[107, 107, 107])).since(before).isNone, isFalse);
  });

  test('an object varies more from one run to the next than a biome', () {
    SpeedRun run(double millis) {
      final List<Json> lines = <Json>[_line('a', <double>[millis, millis, millis])];
      return _run(1, _answer(biomes: lines, objects: lines));
    }

    final SpeedRun before = run(100), after = run(114);
    expect(after.rows(SpeedKind.biomes, before).single.change!.isNone, isFalse);
    expect(after.rows(SpeedKind.objects, before).single.change!.isNone, isTrue);
    expect(run(150).rows(SpeedKind.objects, before).single.change!.isNone, isFalse);
  });

  test('two results give a row for everything that one of them has', () {
    final SpeedRun before = _run(1, _answer(biomes: <Json>[_line('a', <double>[10, 10, 10]), _line('gone', <double>[30, 30, 30])]));
    final SpeedRun after = _run(2, _answer(biomes: <Json>[_line('a', <double>[20, 20, 20]), _line('new', <double>[5, 5, 5])]));
    final List<SpeedRow> rows = after.rows(SpeedKind.biomes, before);
    expect(rows.map((SpeedRow row) => (row.name, row.before?.cost, row.after?.cost)), <(String, double?, double?)>[
      ('gone', 30, null),
      ('a', 10, 20),
      ('new', null, 5),
    ]);
    expect(rows[1].change!.difference, 10);
    expect((rows[0].change, rows[2].change), (null, null));
    expect(after.rows(SpeedKind.biomes, null).map((SpeedRow row) => (row.before, row.change)), everyElement((null, null)));
  });

  group('the results of a project', () {
    test('keep the last ones and compare with the run before', () {
      SpeedLog log = SpeedLog.read(null);
      expect(log.runs, isEmpty);
      for (int minute = 0; minute < 12; minute++) {
        log = log.add(_run(minute, _answer()));
      }
      expect(log.runs, hasLength(SpeedLog.most));
      expect((log.runs.first.at.minute, log.runs.last.at.minute), (11, 12 - SpeedLog.most));
      expect(log.before(log.runs.first), log.runs[1]);
      expect(log.before(log.runs.last), isNull);
      expect(SpeedLog.read(log.write()).runs.map((SpeedRun run) => run.at), log.runs.map((SpeedRun run) => run.at));
    });

    test('compare the same dimension on the same Iris', () {
      final SpeedLog log = SpeedLog.read(null)
          .add(_run(1, _answer()))
          .add(_run(2, _answer(), iris: 'b'))
          .add(_run(3, _answer(dimension: 'nether')))
          .add(_run(4, _answer()));
      expect(log.like(log.runs.first).map((SpeedRun run) => run.at.minute), <int>[1]);
      expect(log.before(log.runs.first)!.at.minute, 1);
      expect(log.before(log.runs[1]), isNull);
    });

    test('are gone when the file is broken', () {
      expect(SpeedLog.read('{').runs, isEmpty);
      expect(SpeedLog.read('[{"at": 3}]').runs, isEmpty);
    });
  });

  test('times read with two or three digits', () {
    expect(<double>[123.4, 21.78, 4.321, .5551, .04321, .0004].map(millisText), <String>[
      '123 ms', '21.8 ms', '4.32 ms', '0.56 ms', '0.043 ms', '0 ms',
    ]);
  });
}
