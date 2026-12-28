import 'dart:math' as math;
import 'dart:typed_data';

import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/bundle_io.dart';
import 'package:iris_studio/iris_noise.dart';
import 'package:iris_studio/noise_atlas.dart';
import 'package:iris_studio/noise_cost.dart';
import 'package:iris_studio/noise_meter.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/pack_noise.dart';
import 'package:iris_studio/resources.dart';
import 'package:iris_studio/schema.dart';
import 'package:iris_studio/sketches.dart';
import 'package:test/test.dart';

/// A computer on which each place of a noise takes a known time.
class _Computer implements IrisNoise, IrisPack {
  /// The nanoseconds of a place by the name of its noise. Simplex takes 10.
  final Map<String, double> places;

  /// What reading a place takes whatever its noise is.
  static const double _around = 25;
  final math.Random _random = math.Random(7);

  /// How often something else gets in the way.
  final double busy;

  /// The smallest step of the clock in microseconds.
  final double tick;
  double _micros = 0;
  final Map<String, int> filled = <String, int>{};
  int longest = 0;
  _Computer(this.places, {this.busy = 0, this.tick = 0});

  double now() {
    _micros += .05;
    return tick == 0 ? _micros : (_micros / tick).floor() * tick;
  }

  void spend(String name, double nanos, int cells) {
    filled[name] = (filled[name] ?? 0) + cells;
    double micros = 2 + cells * (_around + nanos) / 1000;
    if (_random.nextDouble() < busy) micros *= 1 + _random.nextDouble() * 4;
    longest = math.max(longest, micros.ceil());
    _micros += micros;
  }

  @override
  int get rows => 1;
  @override
  IrisPack pack() => this;
  @override
  void put(String path, Uint8List text) {}
  @override
  void remove(String path) {}
  @override
  IrisWorld world(String dimension, int seed) => throw UnimplementedError();
  @override
  Int32List chests(String table, int from, int to, List<int> sizes) => throw UnimplementedError();
  @override
  IrisOres ores(List<dynamic> ores, int seed) => throw UnimplementedError();
  @override
  IrisCarving cave(Json document, {required String key, required String dimension, required int seed, int offset = 0, required int ground}) =>
      throw UnimplementedError();

  @override
  IrisField open(NoiseKind kind, Object source, int seed) {
    expect(kind, NoiseKind.generator);
    double nanos = 0;
    final Set<String> names = <String>{};
    for (final dynamic layer in (source as Json)['composite']) {
      final String name = layer['style']['style'] ?? layer['style']['expression'];
      nanos += name == 'SIMPLEX' ? 10 : places[name] ?? (throw NoiseProblem(name, '', 'No $name'));
      names.add(name);
    }
    return _Field(this, names.join(), nanos);
  }
}

class _Field implements IrisField {
  final _Computer _computer;
  final String _name;
  final double _nanos;
  _Field(this._computer, this._name, this._nanos);
  @override
  bool get volume => false;
  @override
  void fill(Float32List target, NoiseArea area, int from, int to, [double? y]) {
    expect(to - from, lessThanOrEqualTo(4));
    expect(target, hasLength((to - from) * area.width));
    _computer.spend(_name, _nanos, target.length);
  }

  @override
  void read(Float32List target, Float64List places) => throw UnimplementedError();
}

final Pack _pack = Pack('test', <String, Uint8List>{
  for (final String name in <String>['hills', 'cliffs', 'broken'])
    'generators/$name.json': encodeDocument(<String, dynamic>{
      'composite': <dynamic>[
        <String, dynamic>{'style': <String, dynamic>{'style': name}},
      ],
    }),
  'expressions/wave.json': encodeDocument(<String, dynamic>{'expression': 'x'}),
});

Future<Map<String, double?>> _costs(_Computer computer, List<String> wanted, {bool Function()? active, List<String>? order}) async {
  final Map<String, double?> costs = <String, double?>{};
  await measureCosts(
    PackNoise(computer),
    _pack,
    (wanted: wanted, all: <String>[...wanted, 'SIMPLEX']),
    active ?? () => true,
    (String source, double? cost, double done) {
      costs[source] = cost;
      order?.add(source);
    },
    now: computer.now,
  );
  return costs;
}

void main() {
  test('a cost counts how often one simplex noise would fit in it', () async {
    final _Computer computer = _Computer(<String, double>{'hills': 50, 'wave': 5, 'GABOR': 320});
    final List<String> order = <String>[];
    final Map<String, double?> costs =
        await _costs(computer, <String>['GABOR', 'SIMPLEX', 'generators/hills.json', 'expressions/wave.json'], order: order);
    final List<String> round = <String>['GABOR', 'SIMPLEX', 'generators/hills.json', 'expressions/wave.json'];
    expect(order, <String>[...round, ...round]);
    expect(costs['SIMPLEX'], closeTo(1, .02));
    expect(costs['generators/hills.json'], closeTo(5, .05));
    expect(costs['GABOR'], closeTo(32, .3));
    expect(costs['expressions/wave.json'], closeTo(.5, .02));
  });

  test('other programs on the computer change a cost little', () async {
    final _Computer computer = _Computer(<String, double>{'hills': 50, 'GABOR': 320}, busy: .1);
    final Map<String, double?> costs = await _costs(computer, <String>['generators/hills.json', 'GABOR']);
    expect(costs['generators/hills.json'], closeTo(5, .4));
    expect(costs['GABOR'], closeTo(32, 2));
  });

  test('a value that came out differently is measured a third time', () async {
    final _Computer computer = _Computer(<String, double>{'hills': 100, 'cliffs': 80});
    final List<String> order = <String>[];
    final List<String> wanted = <String>['generators/hills.json', 'generators/cliffs.json'];
    final Map<String, double?> costs = <String, double?>{};
    await measureCosts(PackNoise(computer), _pack, (wanted: wanted, all: wanted), () => true, (String source, double? cost, double done) {
      costs[source] = cost;
      order.add(source);
      computer.places['hills'] = 50;
      expect(done, order.length == 5 ? 1 : lessThan(1));
    }, now: computer.now);
    expect(order, <String>[...wanted, ...wanted, 'generators/hills.json']);
    expect(costs[wanted.first], closeTo(5, .1));
    expect(costs[wanted.last], closeTo(8, .1));
  });

  test('two slow values that agree do not hide a faster one', () async {
    final _Computer computer = _Computer(<String, double>{'hills': 100});
    final List<double> next = <double>[60, 104, 61, 60];
    final List<double?> costs = <double?>[];
    await measureCosts(PackNoise(computer), _pack, (wanted: <String>['generators/hills.json'], all: <String>[]), () => true,
        (String source, double? cost, double done) {
      costs.add(cost);
      computer.places['hills'] = next.removeAt(0);
    }, now: computer.now);
    expect(costs, hasLength(4));
    expect(costs.last, closeTo(6.05, .1));
  });

  test('a clock with large steps measures longer', () async {
    final _Computer computer = _Computer(<String, double>{'hills': 50}, tick: 1000);
    expect((await _costs(computer, <String>['generators/hills.json']))['generators/hills.json'], closeTo(5, .75));
  });

  test('a very slow noise is read at fewer places at once', () async {
    final _Computer computer = _Computer(<String, double>{'hills': 200000});
    expect((await _costs(computer, <String>['generators/hills.json']))['generators/hills.json'], closeTo(20000, 1000));
    expect(computer.longest, lessThan(60000));
  });

  test('a noise that Iris cannot run has no cost and stops no other', () async {
    final _Computer computer = _Computer(<String, double>{'hills': 50});
    final Map<String, double?> costs = await _costs(computer, <String>['generators/broken.json', 'generators/hills.json']);
    expect(costs, hasLength(2));
    expect(costs['generators/broken.json'], isNull);
    expect(costs['generators/hills.json'], closeTo(5, .1));
  });

  test('measuring stops when nobody waits for it', () async {
    final _Computer computer = _Computer(<String, double>{'hills': 50, 'cliffs': 80});
    bool active = true;
    final List<String> order = <String>[];
    await expectLater(
      measureCosts(PackNoise(computer), _pack, (wanted: <String>['generators/hills.json', 'generators/cliffs.json'], all: <String>[]), () => active,
          (String source, double? cost, double done) {
        order.add(source);
        active = false;
      }, now: computer.now),
      throwsA(isA<SketchCancelled>()),
    );
    expect(order, <String>['generators/hills.json']);
    expect(computer.filled, isNot(contains('cliffs')));
  });

  group('kept costs', () {
    final PackInspector inspector = PackInspector(Schemas(repositoryBundle('..', 'iris/editor')));
    ResourceIndex index(Pack pack) => ResourceIndex(pack, inspector);

    test('stay until a file of the noise changes', () {
      final NoiseCosts costs = NoiseCosts();
      final ResourceIndex before = index(_pack);
      costs
        ..keep('generators/hills.json', before, 5)
        ..keep('generators/cliffs.json', before, 8)
        ..keep('GABOR', null, 32);
      final Pack edited = _pack.write('generators/hills.json', <String, dynamic>{'zoom': 2});
      expect(costs.of('generators/hills.json', _pack), 5);
      expect(costs.of('generators/hills.json', edited), isNull);
      expect(costs.of('generators/cliffs.json', edited), 8);
      expect(costs.of('GABOR', edited), 32);
      expect(costs.of('SIMPLEX', edited), isNull);
    });

    test('put the highest first and what was not measured last', () {
      const List<WallPicture> pictures = <WallPicture>[
        WallPicture('FLAT', 'Basic'), WallPicture('SIMPLEX', 'Basic'), WallPicture('GABOR', 'Cells'), WallPicture('IRIS', 'Iris'),
      ];
      final NoiseCosts costs = NoiseCosts()
        ..keep('SIMPLEX', null, 1)
        ..keep('GABOR', null, 3)
        ..keep('IRIS', null, 14);
      expect(<String>[for (final WallPicture each in costs.highestFirst(pictures, _pack)) each.key], <String>['IRIS', 'GABOR', 'SIMPLEX', 'FLAT']);
    });

    test('add up for a biome', () {
      Pack pack = _pack;
      void biome(String name, List<String> shapes) => pack = pack.write('biomes/$name.json', <String, dynamic>{
        'generators': <dynamic>[
          for (final String shape in shapes) <String, dynamic>{'generator': shape, 'min': 1, 'max': 2},
        ],
      });
      biome('low', <String>['hills']);
      biome('high', <String>['hills', 'cliffs']);
      biome('odd', <String>['hills', 'broken']);
      biome('empty', <String>[]);
      final ResourceIndex files = index(pack);
      final NoiseCosts costs = NoiseCosts()
        ..keep('generators/hills.json', files, 5)
        ..keep('generators/cliffs.json', files, 8)
        ..keep('generators/broken.json', files, null);
      expect(costs.ofBiomes(files), <BiomeCost>[
        (biome: 'biomes/high.json', shapes: 2, cost: 13),
        (biome: 'biomes/low.json', shapes: 1, cost: 5),
        (biome: 'biomes/odd.json', shapes: 2, cost: null),
      ]);
    });

    test('have the digits that can be trusted', () {
      expect(costText(0), '0×');
      expect(costText(.04), '0×');
      expect(costText(.3), '0.3×');
      expect(costText(.96), '1×');
      expect(costText(3.44), '3.4×');
      expect(costText(9.96), '10×');
      expect(costText(34.4), '34×');
      expect(costText(346), '350×');
      expect(costText(20449), '20000×');
    });
  });
}
