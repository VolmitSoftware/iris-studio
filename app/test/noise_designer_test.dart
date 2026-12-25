import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/expression.dart';
import 'package:iris_studio/noise_designer.dart';
import 'package:iris_studio/noise_designer_formula.dart';
import 'package:test/test.dart';

import 'formula_sample.dart';

/// Any smooth function does for a noise here.
double patternAt(int seed, double x, double y) => .5 + .5 * math.sin(x / (9 + seed) + seed) * math.cos(y / (7 + seed));

/// The value of [doc] at a place, as Iris calculates it.
Sample evaluate(Json doc) {
  final Map<String, Sample> named = <String, Sample>{}, called = <String, Sample>{};
  for (final (String list, Map<String, Sample> into) in <(String, Map<String, Sample>)>[('variables', named), ('functions', called)]) {
    for (final Json entry in (doc[list] as List<Object?>? ?? const <Object?>[]).cast<Json>()) {
      final int seed = (entry['styleValue'] as Json?)?['seed'] as int? ?? 0;
      final double number = (entry['staticValue'] as num?)?.toDouble() ?? -1;
      into[entry['name'] as String] = entry.containsKey('styleValue')
          ? (double x, double y) => patternAt(seed, x, y)
          : (double _, double _) => number;
    }
  }
  return FormulaSample(doc['expression'] as String, named, (double _, double _) => -1, called).parse();
}

Json noiseEntry(String name, [int seed = 0]) => <String, dynamic>{
  'name': name,
  'styleValue': <String, dynamic>{'style': 'SIMPLEX', if (seed > 0) 'seed': seed},
};

/// A graph with every kind of node, some of them without a connection.
Design randomDesign(math.Random random, int size) {
  Design design = Design.empty;
  final List<int> ids = <int>[];
  void put((Design, int) added) {
    design = added.$1;
    ids.add(added.$2);
  }

  double number() => (random.nextDouble() * 4 - 2) * 1.0;
  for (int i = 0; i < 1 + random.nextInt(4); i++) {
    put(design.addNoise('SIMPLEX', seed: design.freeSeed));
  }
  if (random.nextBool()) put(design.add(Sources.number, data: <String, dynamic>{'staticValue': number()}));
  if (random.nextBool()) put(design.add(Sources.x));
  if (random.nextBool()) put(design.add(Sources.pi));
  for (int i = 0; i < size; i++) {
    final NodeKind kind = operations[random.nextInt(operations.length)];
    put(design.add(kind, feeds: <int, Feed>{for (int port = 0; port < kind.ports.length; port++) port: Level(number())}));
    final int id = ids.last;
    for (int port = 0; port < kind.ports.length; port++) {
      final int from = ids[random.nextInt(ids.length)];
      if (design.refusal(from, id, port) == null) {
        if (kind.ports[port] is PatternPort || random.nextInt(3) > 0) design = design.connect(from, id, port);
      }
    }
    if (kind.pattern != null && design[id].feeds.first is Level) {
      final int noise = design.nodes.values.firstWhere((DesignNode node) => node.coordinates != null).id;
      if (design.refusal(noise, id, 0) == null) {
        design = design.connect(noise, id, 0);
      } else {
        design = design.remove(<int>{id});
        ids.removeLast();
      }
    }
  }
  return design.connect(ids.last, Design.output, 0);
}

List<String> shape(Design design) => <String>[
  for (final int id in design.used) '${design[id].kind.id} ${design.termOf(id)}',
]..sort();

Matcher same(double wanted) => wanted.isNaN
    ? isNaN
    : wanted.isInfinite
    ? equals(wanted)
    : closeTo(wanted, 1e-9 * (1 + wanted.abs()));

void main() {
  test('Studio has a node for everything that Iris can calculate', () {
    final Json options = jsonDecode(File('../build/iris/options.json').readAsStringSync()) as Json;
    for (final Json function in (options['expressionFunctions'] as List<Object?>).cast<Json>()) {
      final int count = function['arguments'] as int;
      final String source = '${function['name']}(${<String>['x', 'y', '2'].take(count).join(', ')})';
      expect(Design.read(<String, dynamic>{'expression': source}).used, isNotEmpty, reason: source);
      expect(reserved(function['name'] as String), isTrue, reason: source);
    }
    for (final Json constant in (options['expressionConstants'] as List<Object?>).cast<Json>()) {
      expect(Design.read(<String, dynamic>{'expression': constant['name']}).used, hasLength(1));
      expect(reserved(constant['name'] as String), isTrue);
    }
    for (final String operator in Formula.precedence.keys) {
      expect(Design.read(<String, dynamic>{'expression': 'x $operator y'}).used, hasLength(3), reason: operator);
    }
  });

  test('every formula that Iris reads becomes a graph with the same value', () {
    final List<Object?> cases =
        jsonDecode(File('../build/iris/golden/expressions.json').readAsStringSync()) as List<Object?>;
    for (final Json item in cases.cast<Json>()) {
      final Json doc = <String, dynamic>{'expression': item['expression']};
      if (item['error'] == true) {
        expect(() => Design.read(doc), throwsFormatException, reason: '${item['expression']}');
        continue;
      }
      final Json written = Design.read(doc).write();
      expect(
        evaluate(written)((item['x'] as num).toDouble(), (item['y'] as num).toDouble()),
        same((item['value'] as num).toDouble()),
        reason: '${item['expression']} as ${written['expression']}',
      );
    }
  });

  test('each operation comes back as itself, with numbers and with nodes in its ports', () {
    for (final NodeKind kind in operations) {
      for (final bool wired in <bool>[false, true]) {
        for (int form = 0; form < kind.formulas.length; form++) {
          Design design = Design.empty;
          final Map<int, Feed> feeds = <int, Feed>{};
          for (final (int i, Port port) in kind.ports.indexed) {
            if (port is PatternPort || wired || i == 0) {
              final (Design next, int id) = design.add(
                Sources.noise,
                name: 'n$i',
                data: <String, dynamic>{
                  'styleValue': <String, dynamic>{'style': 'SIMPLEX', 'seed': i},
                  if (port is PatternPort) 'args': port.coordinates,
                },
              );
              design = next;
              feeds[i] = Wire(id);
            } else {
              feeds[i] = Level(.37 + i);
            }
          }
          final (Design added, int id) = design.add(kind, feeds: feeds);
          final Design whole = added.connect(id, Design.output, 0);
          final Design again = Design.read(whole.write());
          expect(again.nodes.values.map((DesignNode node) => node.kind.id).toList()..sort(),
              whole.nodes.values.map((DesignNode node) => node.kind.id).toList()..sort(),
              reason: '${kind.id} ${whole.formula}');
          expect(shape(again), shape(whole), reason: kind.id);
          expect(again.write(), whole.write());
        }
      }
    }
  });

  test('random graphs survive the file', () {
    final math.Random random = math.Random(5);
    int checked = 0;
    for (int i = 0; i < 700; i++) {
      final Design design = randomDesign(random, 1 + random.nextInt(9));
      final Json file = design.write();
      if ((file['expression'] as String).length > 4000) continue;
      final Design again = Design.read(jsonDecode(jsonEncode(file)) as Json, loose: design.loose);
      expect(again.formula, design.formula);
      expect(again.write()['expression'], file['expression']);
      final Design third = Design.read(again.write(), loose: again.loose);
      expect(shape(third), shape(again));
      expect(third.nodes.length, again.nodes.length);
      // A copy of a connected node is that node when it is read again.
      final Set<String> formulas = <String>{for (final int id in again.nodes.keys) '${again.termOf(id)}'};
      expect(formulas, containsAll(design.loose.toSet()));
      final Sample before = evaluate(file), after = evaluate(again.write());
      for (int k = 0; k < 4; k++) {
        final double x = random.nextDouble() * 90 - 45, y = random.nextDouble() * 90 - 45;
        expect(after(x, y), same(before(x, y)), reason: design.formula);
      }
      checked++;
    }
    expect(checked, greaterThan(500));
  });

  test('what is written is what was read', () {
    final Json file = <String, dynamic>{
      'expression': 'hills + (cells - hills) * amount + warp(x + (hills - 0.5) * 20, y + (cells - 0.5) * 20)',
      'variables': <dynamic>[
        noiseEntry('hills'),
        noiseEntry('cells', 4),
        <String, dynamic>{'name': 'amount', 'staticValue': .25},
        <String, dynamic>{'name': 'sea', 'engineValue': 'FLUID_HEIGHT'},
      ],
      'functions': <dynamic>[
        <String, dynamic>{...noiseEntry('warp', 9), 'args': 2},
        <String, dynamic>{'name': 'broken'},
      ],
      'note': 'mine',
    };
    final Design design = Design.read(file);
    expect(design.write(), file);
    expect(design.used, hasLength(7));
    expect(design.nodes, hasLength(8));
    expect(design.usesOf(1), hasLength(2), reason: 'one noise with two connections');
  });

  test('a snippet stays a key until its node is edited', () {
    final Json file = <String, dynamic>{
      'expression': 'hills * 2',
      'variables': <dynamic>['snippet/expression-load/hills'],
    };
    Json? find(String folder, String key) => key == 'snippet/expression-load/hills' ? noiseEntry('hills', 3) : null;
    final Design design = Design.read(file, snippets: find);
    expect(design.write(), file);
    final int noise = design.nodes.values.firstWhere((DesignNode node) => node.kind == Sources.noise).id;
    final Json edited = design.rename(noise, 'land').write();
    expect(edited['expression'], 'land * 2');
    expect(edited['variables'], <Json>[noiseEntry('land', 3)]);
    expect(() => Design.read(file), throwsFormatException);
  });

  test('formulas a graph cannot show are refused', () {
    for (final Json file in <Json>[
      <String, dynamic>{},
      <String, dynamic>{'expression': 'x +'},
      <String, dynamic>{'expression': 'hills'},
      <String, dynamic>{'expression': 'x /* width */ + 1'},
      <String, dynamic>{'expression': 'x', 'variables': <dynamic>[noiseEntry('x')]},
      <String, dynamic>{'expression': 'a', 'variables': <dynamic>[noiseEntry('a'), noiseEntry('a')]},
      <String, dynamic>{'expression': 'n(x)', 'functions': <dynamic>[noiseEntry('n')]},
      <String, dynamic>{'expression': 'x', 'variables': 'none'},
    ]) {
      expect(() => Design.read(file), throwsFormatException, reason: '$file');
    }
  });

  test('the canvas has every function and constant of this Iris', () {
    final Json options = jsonDecode(File('../build/iris/options.json').readAsStringSync()) as Json;
    Iterable<Json> listed(String key) => (options[key] as List<dynamic>).cast<Json>();
    expect(builtIns, unorderedEquals(<Object?>[for (final Json function in listed('expressionFunctions')) function['name']]));
    for (final Json function in listed('expressionFunctions')) {
      final String call = '${function['name']}(${List<String>.filled(function['arguments'] as int, 'x').join(', ')})';
      expect(Design.read(<String, dynamic>{'expression': call}).formula, call);
    }
    for (final Json constant in listed('expressionConstants')) {
      expect(Sources.fixed.map((NodeKind kind) => kind.formulas.first), contains(constant['name']));
    }
  });

  group('edits', () {
    late Design design;
    late int hills, cells, blend;
    setUp(() {
      (design, hills) = Design.empty.addNoise('SIMPLEX', name: 'hills');
      (design, cells) = design.addNoise('CELLULAR', seed: design.freeSeed);
      (design, blend) = design.add(kinds['blend']!, feeds: <int, Feed>{0: Wire(hills), 1: Wire(cells)});
      design = design.connect(blend, Design.output, 0);
    });

    test('a node is only used once it is connected', () {
      final (Design loose, int noise) = design.addNoise('RANGES');
      expect(loose.write()['functions'], hasLength(1), reason: 'Iris never calls it');
      expect(loose.write()['expression'], design.write()['expression']);
      final Design used = loose.connect(noise, blend, 2);
      expect(used.write()['functions'], isNull);
      expect(used.formula, 'hills * (1 - ranges) + cellular * ranges');
      final Design again = Design.read(loose.write(), loose: loose.loose);
      int idOf(String name) => again.nodes.values.firstWhere((DesignNode node) => node.name == name || node.kind.id == name).id;
      expect(again.connect(idOf('ranges'), idOf('blend'), 2).write()['functions'], isNull);
    });

    test('operations without a connection are kept beside the file', () {
      final (Design loose, int invert) = design.add(kinds['invert']!, feeds: <int, Feed>{0: Wire(hills)});
      expect(loose.used, isNot(contains(invert)));
      expect(loose.loose, <String>['1 - hills']);
      final Design again = Design.read(loose.write(), loose: loose.loose);
      expect(again.nodes, hasLength(loose.nodes.length));
      expect(Design.read(loose.write(), loose: <String>['1 - gone']).nodes, hasLength(design.nodes.length));
    });

    test('a circle is refused', () {
      final (Design more, int invert) = design.insert(kinds['invert']!, Design.output, 0);
      expect(more.formula, '1 - (hills * (1 - 0.5) + cellular * 0.5)');
      expect(more.refusal(invert, blend, 2), isNotNull);
      expect(() => more.connect(invert, blend, 2), throwsFormatException);
      expect(more.refusal(blend, blend, 2), isNotNull);
    });

    test('a node in between takes over the connection', () {
      final (Design more, int ridge) = design.insert(kinds['ridge']!, blend, 1);
      expect(more.formula, 'hills * (1 - 0.5) + (1 - abs(cellular * 2 - 1)) * 0.5');
      expect(more.remove(<int>{ridge}).formula, design.formula);
    });

    test('an operation behind a node takes its place everywhere', () {
      final Design design = Design.read(<String, dynamic>{
        'expression': 'hills(x + (hills(x, y) - 0.5) * 20, y + (0.5 - 0.5) * 20) + hills(x, y) * 2',
        'functions': <dynamic>[noiseEntry('hills')],
      });
      final (Design next, int id) = design.after(kinds['ridge']!, 1);
      expect(next[id].feeds, const <Feed>[Wire(1)]);
      expect(next.formula, 'hills(x + (1 - abs(hills(x, y) * 2 - 1) - 0.5) * 20, y + (0.5 - 0.5) * 20) + (1 - abs(hills(x, y) * 2 - 1)) * 2');
    });

    test('a new noise is mixed in where the user is', () {
      Design design = Design.empty;
      Design noise(int? selected) {
        final (Design added, int id) = design.addNoise('SIMPLEX');
        return design = added.mixIn(id, selected);
      }

      expect(noise(null).formula, 'simplex');
      expect(noise(null).formula, 'simplex * (1 - 0.5) + simplex2 * 0.5');
      final int blend = (design.result as Wire).from;
      expect(noise(1).formula, '(simplex * (1 - 0.5) + simplex3 * 0.5) * (1 - 0.5) + simplex2 * 0.5');
      expect(noise(blend)[(design.result as Wire).from].feeds, <Feed>[Wire(blend), const Wire(6), const Level(.5)], reason: 'the amount stays a number');
      final (Design more, int add) = design.add(kinds['add']!, feeds: const <int, Feed>{1: Wire(1)});
      final (Design last, int id) = more.addNoise('RANGES');
      expect(last.mixIn(id, add)[add].feeds, <Feed>[Wire(id), const Wire(1)], reason: 'its next free port');
    });

    test('many mixed noises stay a short formula', () {
      Design design = Design.empty;
      for (int i = 0; i < 40; i++) {
        final (Design added, int id) = design.addNoise('SIMPLEX');
        design = added.mixIn(id, null);
      }
      expect(design.used, hasLength(79));
      expect(design.formula.length, lessThan(1500));
    });

    test('a formula that nobody could read again is known before it is written', () {
      (Design, int) at = (design, blend);
      int count = 0;
      while (at.$1.fits) {
        final (Design next, int id) = at.$1.after(kinds['add']!, at.$2);
        at = (next.set(id, 1, Wire(at.$2)), id);
        count++;
      }
      expect(count, inInclusiveRange(6, 12));
      for (int i = 0; i < 200; i++) {
        final (Design next, int id) = at.$1.after(kinds['add']!, at.$2);
        at = (next.set(id, 1, Wire(at.$2)), id);
      }
      expect(at.$1.fits, isFalse);
      Design deep = design;
      int last = blend;
      for (int i = 0; i < 300; i++) {
        (deep, last) = deep.after(kinds['absolute']!, last);
      }
      expect(deep.fits, isFalse);
      expect(Design.empty.fits, isTrue);
    });

    test('another operation keeps what is connected', () {
      final Design design = Design.read(<String, dynamic>{
        'expression': 'hills + (rough - hills) * 0.2',
        'variables': <dynamic>[noiseEntry('hills'), noiseEntry('rough', 2)],
      });
      final int blend = (design.result as Wire).from;
      expect(design.turn(blend, kinds['maximum']!).formula, 'max(hills, rough)');
      expect(design.turn(blend, kinds['ridge']!).formula, '1 - abs(hills * 2 - 1)');
      final Design warp = design.turn(blend, kinds['warp']!);
      expect(warp[blend].feeds.take(2), const <Feed>[Wire(1), Wire(2)]);
      expect(Design.read(warp.write()).formula, warp.formula);
    });

    test('a removed operation hands its first input on', () {
      expect(design.remove(<int>{blend}).formula, 'hills');
      expect(design.remove(<int>{cells}).formula, 'hills * (1 - 0.5) + 1 * 0.5');
      expect(design.remove(<int>{hills, cells, blend}).formula, '0');
    });

    test('a warp samples a noise at another place', () {
      final (Design more, int warp) = design.insert(kinds['warp']!, blend, 0);
      final Design warped = more.connect(cells, warp, 1).connect(cells, warp, 2);
      expect(warped[warp].feeds.first, Wire(hills));
      expect(warped.termOf(warp).toString(), 'hills(x + (cellular - 0.5) * 60, y + (cellular - 0.5) * 60)');
      expect(warped.write()['functions'], <Json>[noiseEntry('hills')]);
      expect(warped.refusal(blend, warp, 0), isNotNull, reason: 'a sum has no place of its own');
      expect(shape(Design.read(warped.write())), shape(warped));
      expect(warped.remove(<int>{hills}).termOf(warp).toString(), '0');
    });

    test('a warp of a mix warps every noise in it', () {
      final (Design more, int shift) = design.addNoise('SIMPLEX', name: 'shift');
      final Design warped = more.warpInto(Design.output, 0, Wire(shift), Wire(shift), 30);
      expect(warped.nodes.values.where((DesignNode node) => node.kind.id == 'warp'), hasLength(2));
      expect(warped.write()['functions'], hasLength(2));
      expect(shape(Design.read(warped.write())), shape(warped));
      final Design single = more.connect(hills, Design.output, 0).warpInto(Design.output, 0, Wire(shift), Wire(shift), 30);
      expect(single.formula, 'hills(x + (shift - 0.5) * 30, y + (shift - 0.5) * 30)');
    });

    test('a copy gets its own name', () {
      final (Design more, int copy) = design.duplicate(hills);
      expect(more[copy].name, 'hills2');
      final (Design third, int next) = more.duplicate(copy);
      expect(third[next].name, 'hills3');
      expect(third.duplicate(blend).$1.nodes, hasLength(6));
    });

    test('names stay unique and readable for Iris', () {
      expect(() => design.rename(hills, 'cellular'), throwsFormatException);
      for (final String bad in <String>['x', 'sin', 'pi', '2nd', 'a b', '']) {
        expect(() => design.rename(hills, bad), throwsFormatException, reason: bad);
      }
      expect(design.rename(hills, 'höhe').formula, startsWith('höhe'));
      expect(styleName('CELLULAR_HEIGHT'), 'cellularHeight');
      expect(Design.empty.add(Sources.noise, name: 'sin').$1.nodes.values.single.name, 'sin2');
    });

    test('a noise keeps every setting of its style', () {
      const Json style = <String, dynamic>{'style': 'RANGES', 'zoom': 2.5, 'octaves': 3, 'exponent': 1.4, 'seed': 6};
      final Json doc = <String, dynamic>{
        'expression': 'peaks * 0.5',
        'variables': <dynamic>[<String, dynamic>{'name': 'peaks', 'styleValue': style}],
      };
      final Design design = Design.read(doc);
      expect(design.write(), doc);
      final (Design more, int copy) = design.duplicate(design.nodes.keys.first);
      expect(more[copy].style, style);
      expect(design.rename(design.nodes.keys.first, 'crests').write()['variables'], <Json>[
        <String, dynamic>{'name': 'crests', 'styleValue': style},
      ]);
    });

    test('new noises differ from those of the same style', () {
      expect(design.freeSeed, 2);
      expect(Design.empty.freeSeed, 1);
    });

    test('the range is fitted behind the result', () {
      final (Design fitted, int fit) = design.fit(-.25, 1.5);
      expect(fitted.formula, '(hills * (1 - 0.5) + cellular * 0.5 - -0.25) / (1.5 - -0.25)');
      expect(Design.read(fitted.write()).used, hasLength(4));
      expect(fitted.result, Wire(fit));
    });

    test('fitting again moves the range that is there', () {
      final (Design once, int fit) = design.fit(0, 2);
      final (Design twice, int same) = once.fit(.25, 1.25);
      expect(same, fit);
      expect(twice[fit].feeds.skip(1), const <Feed>[Level(.5), Level(2.5)]);
      expect(twice.nodes, hasLength(once.nodes.length));
    });

    test('a range is rounded outwards', () {
      expect(roundRange(-.1234, 1.7081), (-.13, 1.71));
      expect(roundRange(3, 512.2), (3.0, 513.0));
      expect(roundRange(0, 1), (0.0, 1.0));
    });

    test('an edit of a noise leaves the graph before it alone', () {
      final Design wide = design.edit(hills, (Json data) => (data['styleValue'] as Json)['zoom'] = 4);
      expect((wide[hills].style as Json)['zoom'], 4);
      expect((design[hills].style as Json).containsKey('zoom'), isFalse);
    });
  });

  test('the term of a node is its formula', () {
    final Design design = Design.read(<String, dynamic>{'expression': '1 - abs(x * 2 - 1)'});
    expect(design[2].kind.id, anyOf('x', 'ridge'));
    expect(design.termOf(design.nodes.keys.last), isA<Term>());
  });
}
