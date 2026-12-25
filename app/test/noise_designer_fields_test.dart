import 'dart:math' as math;
import 'dart:typed_data';

import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/bundle_io.dart';
import 'package:iris_studio/expression.dart';
import 'package:iris_studio/host.dart' show NoiseRequest;
import 'package:iris_studio/noise.dart';
import 'package:iris_studio/noise_grid.dart';
import 'package:iris_studio/noise_designer.dart';
import 'package:iris_studio/noise_designer_fields.dart';
import 'package:iris_studio/noise_designer_layout.dart';
import 'package:iris_studio/noise_designer_mixes.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/schema.dart';
import 'package:test/test.dart';

import 'noise_designer_test.dart' show randomDesign;

const String path = 'expressions/mix.json';
const DesignArea area = (x: 40, z: -90, span: 700);
Object constant(Object? style) => 0;

Pack packOf(Json doc) => Pack('field', const <String, Uint8List>{}).write(path, doc);

void main() {
  final NoiseAtlas atlas = NoiseAtlas(repositoryBundle('..', 'iris/noise'));
  DesignFields fieldsOf(Pack pack, [void Function()? read]) => DesignFields((Object? style) {
    read?.call();
    return NoiseSketch.style(pack, atlas, 1337, style);
  });
  NoiseGrid drawn(Json doc, int size) => NoiseSketch(packOf(doc), atlas, 1337).sample(
    NoiseRequest(path, x: area.x, z: area.z, span: area.span, size: size),
  );

  void finish(DesignFields fields) {
    int turns = 0;
    while (fields.busy) {
      fields.work(20);
      expect(turns++, lessThan(5000));
    }
  }

  void compare(NoiseGrid grid, NoiseGrid wanted, String reason) {
    for (int i = 0; i < wanted.data.length; i++) {
      final double a = grid.data[i], b = wanted.data[i];
      if (a.isNaN && b.isNaN || a == b) continue;
      expect(a, closeTo(b, 2e-3 * (1 + b.abs())), reason: '$reason at $i');
    }
  }

  test('noises in an expression are drawn like the same style alone', () {
    const Json style = <String, dynamic>{'style': 'SIMPLEX', 'zoom': 2.5, 'seed': 8};
    final Sample alone = NoiseSketch.style(packOf(const <String, dynamic>{'expression': '0'}), atlas, 1337, style);
    for (final Json doc in <Json>[
      <String, dynamic>{
        'expression': 'hills',
        'variables': <dynamic>[<String, dynamic>{'name': 'hills', 'styleValue': style}],
      },
      <String, dynamic>{
        'expression': 'hills(x, y)',
        'functions': <dynamic>[<String, dynamic>{'name': 'hills', 'styleValue': style}],
      },
    ]) {
      final Sample sample = NoiseSketch(packOf(doc), atlas, 1337).sampler(path);
      for (int i = 0; i < 50; i++) {
        expect(sample(i * 17.5, i * -31), alone(i * 17.5, i * -31));
      }
    }
    final Sample moved = NoiseSketch(packOf(<String, dynamic>{
      'expression': 'hills(x + 20, y * 2)',
      'functions': <dynamic>[<String, dynamic>{'name': 'hills', 'styleValue': style}],
    }), atlas, 1337).sampler(path);
    expect(moved(12, 34), alone(32, 68));
  });

  test('an engine value is only missed where the formula needs it', () {
    const Json sea = <String, dynamic>{'name': 'sea', 'engineValue': 'FLUID_HEIGHT'};
    Json doc(String expression) => <String, dynamic>{'expression': expression, 'variables': <dynamic>[sea]};
    expect(NoiseSketch(packOf(doc('0.25')), atlas, 1).sampler(path)(1, 2), .25);
    expect(() => NoiseSketch(packOf(doc('sea / 256')), atlas, 1).sampler(path)(1, 2), throwsFormatException);
    final Design design = Design.read(doc('sea / 256'));
    expect(needsWorld(design, design.nodes.keys.last), isTrue);
    final DesignFields fields = fieldsOf(packOf(doc('0')))..follow(design, area, constant, 8);
    finish(fields);
    expect(fields[design.nodes.keys.last]!.problem, isNotEmpty);
  });

  test('the picture of the last node is the result', () {
    final math.Random random = math.Random(11);
    for (int i = 0; i < 60; i++) {
      final Design design = randomDesign(random, 1 + random.nextInt(6));
      final Json file = design.write();
      if ((file['expression'] as String).length > 3000) continue;
      final NoiseGrid wanted = drawn(file, 16);
      // A step function turns the rounding of a picture into a jump.
      if (!wanted.min.isFinite || wanted.max > 1e6 || wanted.min < -1e6) continue;
      if (design.nodes.values.any((DesignNode node) => const <String>{'tan', 'remainder', 'exp', 'sinh', 'cosh', 'sigmoid', 'divide', 'at', 'at3', 'threshold', 'steps', 'floor', 'ceil', 'round', 'sign', 'power', 'fit', 'stretch', 'ln', 'log', 'warp', 'wave'}.contains(node.kind.id) || node.kind.group == KindGroup.compare)) {
        continue;
      }
      final DesignFields fields = fieldsOf(packOf(file))..follow(design, area, constant, 16);
      finish(fields);
      compare(fields[(design.result as Wire).from]!.grid!, wanted, design.formula);
    }
  });

  test('the starting mixes stay between 0 and 1 and open as they are', () {
    final Set<String> styles = Schemas(repositoryBundle('..', 'iris/editor')).values.noiseNames.toSet();
    for (final MapEntry<String, Json> mix in startingMixes.entries) {
      final Design design = Design.read(mix.value);
      expect(design.write(), mix.value, reason: mix.key);
      expect(design.used, hasLength(design.nodes.length), reason: mix.key);
      final List<int> seeds = <int>[];
      for (final DesignNode node in design.nodes.values.where((DesignNode node) => node.kind == Sources.noise)) {
        expect(styles, contains((node.style as Json)['style']));
        seeds.add((node.style as Json)['seed'] as int);
      }
      expect(seeds.toSet(), hasLength(seeds.length), reason: 'one seed would align their patterns');
      final NoiseGrid grid = NoiseSketch(packOf(mix.value), atlas, 1337).sample(const NoiseRequest(path, size: 128, span: 6000));
      expect(grid.clipped, 0, reason: '${mix.key} ${grid.min} ${grid.max}');
      expect(grid.max - grid.min, greaterThan(.5), reason: mix.key);
      final DesignFields fields = fieldsOf(packOf(mix.value))..follow(design, area, constant, 32);
      finish(fields);
      compare(fields[(design.result as Wire).from]!.grid!, drawn(mix.value, 32), mix.key);
    }
  });

  test('an edit samples only the nodes behind it again', () {
    Design design = Design.read(startingMixes['Islands']!);
    int noises = 0;
    final DesignFields fields = fieldsOf(packOf(startingMixes['Islands']!), () => noises++)..follow(design, area, constant, 32);
    finish(fields);
    expect(noises, 2);
    final int shore = design.nodes.values.firstWhere((DesignNode node) => node.kind.id == 'smooth').id;
    final Set<int> behind = <int>{
      for (final int id in design.nodes.keys)
        if (design.behind(id).contains(shore)) id,
    };
    final Map<int, NodeField> before = <int, NodeField>{for (final int id in design.nodes.keys) id: fields[id]!};
    design = design.set(shore, 1, const Level(.4));
    fields.follow(design, area, constant, 32);
    for (final int id in design.nodes.keys) {
      expect(fields[id], behind.contains(id) ? isNull : same(before[id]));
    }
    finish(fields);
    expect(noises, 2);
    fields.follow(design.set(shore, 1, const Level(.45)), area, constant, 32);
    expect(fields.busy, isFalse, reason: 'undo shows the pictures from before');
    fields.follow(design, (x: 0, z: 0, span: 700), constant, 32);
    expect(fields[shore], isNull);
  });

  test('a coarse field is replaced by a finer one with the same samples', () {
    final Design design = Design.read(startingMixes['Islands']!);
    final int root = (design.result as Wire).from;
    final DesignFields fields = fieldsOf(packOf(startingMixes['Islands']!))..follow(design, area, constant, 32);
    finish(fields);
    final NoiseGrid coarse = fields[root]!.grid!;
    fields.follow(design, area, constant, 64);
    expect(fields[root]!.grid, same(coarse), reason: 'the coarse one is shown until then');
    finish(fields);
    final NoiseGrid fine = fields[root]!.grid!;
    expect(fine.size, 64);
    for (int i = 0; i < 32; i++) {
      expect(fine.at(i * 2, i * 2), coarse.at(i, i));
    }
    fields.follow(design, area, constant, 32);
    expect(fields.busy, isFalse);
    expect(fields[root]!.grid, same(fine));
    final Design changed = design.set(root, 1, const Level(.2));
    fields.follow(changed, area, constant, 32);
    finish(fields);
    compare(fields[root]!.grid!, drawn(changed.write(), 32), 'made from finer fields');
  });

  test('only the wanted nodes are sampled', () {
    final Design design = Design.read(startingMixes['Islands']!);
    final DesignFields fields = fieldsOf(packOf(startingMixes['Islands']!))..follow(design, area, constant, 16, only: <int>{1});
    finish(fields);
    expect(<int>[for (final int id in design.nodes.keys) if (fields[id] != null) id], <int>[1]);
  });

  test('sampling stops when its time is over', () {
    final Design design = Design.read(startingMixes['Mountain ranges']!);
    final DesignFields fields = fieldsOf(packOf(startingMixes['Mountain ranges']!))..follow(design, area, constant, 256);
    int turns = 0;
    while (fields.busy) {
      final Stopwatch clock = Stopwatch()..start();
      fields.work(1);
      expect(clock.elapsedMilliseconds, lessThan(60));
      turns++;
    }
    expect(turns, greaterThan(3));
  });

  group('the layout', () {
    List<Box> boxes(Design design, Map<int, Spot> places) => <Box>[
      for (final MapEntry<int, Spot> place in places.entries)
        (
          left: place.value.x,
          top: place.value.y,
          right: place.value.x + NodeBox.width,
          bottom: place.value.y + NodeBox.heightOf(design, place.key),
        ),
    ];

    test('puts nodes left of what uses them and never on top of each other', () {
      final math.Random random = math.Random(3);
      for (int i = 0; i < 200; i++) {
        final Design design = randomDesign(random, random.nextInt(14));
        final Map<int, Spot> places = arrange(design);
        expect(places.keys.toSet(), <int>{Design.output, ...design.nodes.keys});
        for (final int id in places.keys) {
          for (final Feed feed in design.feedsOf(id)) {
            if (feed is Wire) expect(places[feed.from]!.x + NodeBox.width, lessThan(places[id]!.x));
          }
        }
        final List<Box> all = boxes(design, places);
        for (int a = 0; a < all.length; a++) {
          for (int b = a + 1; b < all.length; b++) {
            expect(
              all[a].right <= all[b].left || all[b].right <= all[a].left || all[a].bottom <= all[b].top || all[b].bottom <= all[a].top,
              isTrue,
              reason: '${all[a]} ${all[b]}',
            );
          }
        }
        expect(arrange(design), places);
      }
    });

    test('the pointer finds sockets first, then nodes, then wires', () {
      final Design design = Design.read(startingMixes['Hills with detail']!);
      final int blend = (design.result as Wire).from;
      final Map<int, Spot> places = <int, Spot>{1: (x: 0, y: 0), 2: (x: 0, y: 200), blend: (x: 300, y: 0), Design.output: (x: 600, y: 0)};
      final Map<(int, int), List<Spot>> wires = <(int, int), List<Spot>>{
        (blend, 1): route((x: NodeBox.width, y: 200 + NodeBox.output.y), (x: 300, y: NodeBox.input(1).y), const <Box>[]),
      };
      NodeHit? at(double x, double y) => nodeAt(design, places, wires, (x: x, y: y), 8);
      expect(at(NodeBox.width + 5, NodeBox.output.y), (node: 1, port: null, socket: true));
      expect(at(296, NodeBox.input(2).y), (node: blend, port: 2, socket: true));
      expect(at(40, 40), (node: 1, port: null, socket: false));
      expect(at(605, NodeBox.output.y), (node: Design.output, port: null, socket: false));
      final Spot bend = wires.values.single[1];
      expect(at(bend.x, bend.y - 20), (node: blend, port: 1, socket: false));
      expect(at(500, 500), isNull);
    });

    test('wires run straight across and around the nodes in their way', () {
      const Spot from = (x: 0, y: 10), to = (x: 300, y: 90);
      for (final List<Box> boxes in <List<Box>>[
        const <Box>[],
        const <Box>[(left: 100, top: 0, right: 200, bottom: 50)],
        const <Box>[(left: 100, top: 0, right: 200, bottom: 120)],
      ]) {
        final List<Spot> points = route(from, to, boxes);
        expect(points.first, from);
        expect(points.last, to);
        for (int i = 1; i < points.length; i++) {
          final Spot a = points[i - 1], b = points[i];
          expect(a.x == b.x || a.y == b.y, isTrue);
          for (final Box box in boxes) {
            final bool apart = math.max(a.x, b.x) <= box.left ||
                math.min(a.x, b.x) >= box.right ||
                math.max(a.y, b.y) <= box.top ||
                math.min(a.y, b.y) >= box.bottom;
            expect(apart, isTrue, reason: '$points through $box');
          }
        }
      }
      expect(route(from, (x: -200, y: 60), const <Box>[]).last, (x: -200.0, y: 60.0));
      expect(route(from, (x: 300, y: 10), const <Box>[]), <Spot>[from, (x: 300, y: 10)]);
    });
  });
}
