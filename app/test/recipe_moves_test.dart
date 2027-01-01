import 'dart:convert';
import 'dart:typed_data';

import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/iris_values.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/pack_files.dart';
import 'package:iris_studio/recipes.dart';
import 'package:test/test.dart';

const PartPlace _ground = (parent: null, slot: PartSlot.child, index: null);
PartPlace _child(String? parent, [int? index]) => (parent: parent, slot: PartSlot.child, index: index);
PartPlace _option(String parent, [int? index]) => (parent: parent, slot: PartSlot.option, index: index);
PartPlace _copy(String parent) => (parent: parent, slot: PartSlot.copy, index: null);

/// A part with a name of its own, which the editor does not know and has to keep.
Json _part(String id, [List<Object>? children, Json shape = const <String, dynamic>{'stem': <String, dynamic>{'length': 4}}]) =>
    <String, dynamic>{'id': id, ...shape, 'children': ?children};

/// Parts that grow on each other, [levels] in all. The last one is number 1.
Json _chain(String id, int levels) => _part('$id$levels', levels == 1 ? null : <Object>[_chain(id, levels - 1)]);

/// Counts how often its files are asked for.
class _CountingPack extends Pack {
  int asked = 0;
  _CountingPack(Pack pack) : super(pack.key, pack.files);

  @override
  PackFiles get files {
    asked++;
    return super.files;
  }
}

Recipe _recipe(List<Object> parts) => Recipe(jsonDecode(jsonEncode(<String, dynamic>{
  'materials': <Json>[<String, dynamic>{'role': 'stone', 'block': 'minecraft:stone'}],
  'parts': parts,
})) as Json);

String _name(RecipePart part) => part.file ?? part.data['id'] as String;
String _outline(Recipe recipe) =>
    recipe.nodes.map((RecipePart part) => '${'>' * part.depth}${_name(part)}').join(' ');

/// One of everything that holds parts. Its rows are
/// 0 oak, 1 limb, 2 leaf, 3 twig, 4 pick, 5 red, 6 blue, 7 sky, 8 base, 9 ring, 10 copy, 11 fruit, 12 post, 13 rock.
List<Object> _grove() => <Object>[
  _part('oak', <Object>[
    _part('limb', <Object>[_part('leaf')]),
    _part('twig'),
  ]),
  _part('pick', <Object>[_part('base')], <String, dynamic>{
    'choose': <Json>[
      <String, dynamic>{'part': _part('red'), 'weight': 3, 'later': 'kept'},
      <String, dynamic>{'part': _part('blue', <Object>[_part('sky')])},
    ],
  }),
  _part('ring', null, <String, dynamic>{
    'cluster': <String, dynamic>{'count': 4, 'part': _part('copy', <Object>[_part('fruit')])},
  }),
  'snippet/procedural-part/post',
  _part('rock'),
];

extension on Recipe {
  RecipePart named(String id) => nodes.singleWhere((RecipePart part) => _name(part) == id);
}

/// Moves the part [id] and checks that every key leads to the part that it led to before, in both directions.
Recipe _moved(List<Object> parts, String id, PartPlace place, {bool discard = false}) {
  final Recipe recipe = _recipe(parts);
  final Map<String, String> keys = <String, String>{for (final RecipePart part in recipe.nodes) _name(part): part.key};
  final PartMove move = recipe.move(recipe.named(id), place, discard: discard);
  final Recipe next = Recipe(recipe.doc);
  final String reason = '$id to $place';
  expect(next.issues, isEmpty, reason: reason);
  expect(next.nodes.map(_name).toSet(), keys.keys.toSet(), reason: reason);
  expect(next.nodes, hasLength(keys.length), reason: reason);
  expect(move.key, next.named(id).key, reason: reason);
  for (final RecipePart part in next.nodes) {
    final String before = keys[_name(part)]!;
    expect(move.follow(before), part.key, reason: '$reason: ${_name(part)}');
    expect(move.back.follow(part.key), before, reason: '$reason and back: ${_name(part)}');
  }
  return next;
}

void main() {
  test('a part goes before and after others, onto one and to the ground', () {
    String after(String id, PartPlace place) => _outline(_moved(<Object>[
      _part('a', <Object>[_part('b'), _part('c'), _part('d')]),
      _part('e'),
    ], id, place));
    expect(after('b', _child('parts.0', 2)), 'a >c >b >d e');
    expect(after('b', _child('parts.0')), 'a >c >d >b e');
    expect(after('d', _child('parts.0', 0)), 'a >d >b >c e');
    expect(after('c', _child(null, 1)), 'a >b >d c e');
    expect(after('c', _ground), 'a >b >d e c');
    expect(after('e', _child('parts.0', 1)), 'a >b >e >c >d');
    expect(after('e', _child('parts.0.children.1')), 'a >b >c >>e >d');
    expect(after('a', _child('parts.1')), 'e >a >>b >>c >>d');
    expect(after('a', _ground), 'e a >b >c >d');
  });

  test('every row takes every part, or says no, and all keys follow', () {
    final Recipe recipe = _recipe(_grove());
    final List<RecipePart> rows = recipe.nodes;
    final String before = jsonEncode(recipe.doc);
    int landed = 0;
    for (final RecipePart part in rows) {
      for (int row = 0; row <= rows.length; row++) {
        for (final double share in <double>[.1, .5, .9]) {
          final PartLanding? landing = recipe.landing(rows, part, row + share);
          if (landing == null) continue;
          landed++;
          final Recipe next = _moved(_grove(), _name(part), landing.place, discard: true);
          expect(jsonEncode(next.doc), isNot(before), reason: '${_name(part)} at $row + $share');
        }
      }
    }
    expect(landed, greaterThan(200));
    expect(jsonEncode(recipe.doc), before);
  });

  test('a row takes a part above, on and below itself', () {
    final Recipe recipe = _recipe(_grove());
    PartPlace? drop(String id, double y, {List<RecipePart>? rows}) => recipe.landing(rows ?? recipe.nodes, recipe.named(id), y)?.place;
    expect(drop('rock', .1), _child(null, 0));
    expect(drop('rock', .5), _child('parts.0'));
    // Below a part that shows its children comes the first of them.
    expect(drop('rock', .9), _child('parts.0', 0));
    expect(drop('rock', 2.9), _child('parts.0.children.0', 1));
    expect(drop('rock', 4.5), _option('parts.1'));
    expect(drop('rock', 4.9), _option('parts.1', 0));
    expect(drop('rock', 5.9), _option('parts.1', 1));
    // Nothing stands beside a copy.
    expect(drop('rock', 9.9), _child('parts.2'));
    expect(drop('rock', 10.1), _child('parts.2.cluster.part'));
    // A file takes nothing on it.
    expect(drop('twig', 12.4), _child(null, 3));
    expect(drop('twig', 12.6), _child(null, 4));
    expect(drop('twig', 14.5), _ground);
    expect(drop('twig', 90), _ground);
    // These would change nothing.
    for (final double y in <double>[-1, 12.9, 13.1, 13.5, 13.9, 14.5]) {
      expect(drop('rock', y), isNull, reason: '$y');
    }
    final List<RecipePart> folded = recipe.nodes.where((RecipePart part) => part.parent == null).toList();
    expect(drop('rock', .9, rows: folded), _child(null, 1));
  });

  test('a weight stays among alternatives and goes with them', () {
    List<dynamic> options(Recipe recipe) => recipe.named('pick').data['choose'] as List<dynamic>;
    final Recipe sorted = _moved(_grove(), 'red', _option('parts.1', 2));
    expect((options(sorted).last as Json)..remove('part'), <String, dynamic>{'weight': 3, 'later': 'kept'});
    final List<Object> two = <Object>[
      ..._grove(),
      _part('other', null, <String, dynamic>{'choose': <Json>[<String, dynamic>{'part': _part('green')}]}),
    ];
    final Recipe changed = _moved(two, 'red', _option('parts.5', 0));
    expect(_outline(changed), endsWith('other >red >green'));
    expect((changed.named('other').data['choose'] as List<dynamic>).first, containsPair('weight', 3));
    final Recipe out = _moved(_grove(), 'red', _ground, discard: true);
    expect((out.doc['parts'] as List<dynamic>).last, _part('red'));
    final Recipe into = _moved(_grove(), 'rock', _option('parts.1', 1));
    expect(options(into)[1], <String, dynamic>{'part': _part('rock')});
  });

  test('what only an alternative has is not lost unasked', () {
    final Recipe recipe = _recipe(_grove());
    final RecipePart red = recipe.named('red');
    final Json option = (recipe.named('pick').data['choose'] as List<dynamic>).first as Json;
    final List<PartPlace> out = <PartPlace>[_ground, _child('parts.0'), _child('parts.1'), recipe.neighbor(red, PartStep.out)!];
    final String before = jsonEncode(recipe.doc);
    for (final PartPlace place in out) {
      expect(recipe.refusal(red, place), isNull, reason: '$place');
      expect(recipe.lost(red, place), <String, dynamic>{'weight': 3, 'later': 'kept'}, reason: '$place');
      expect(() => recipe.move(red, place), throwsStateError, reason: '$place');
    }
    expect(jsonEncode(recipe.doc), before);
    expect(recipe.lost(red, _option('parts.1', 2)), isEmpty);
    expect(recipe.lost(recipe.named('blue'), _ground), isEmpty);
    expect(recipe.lost(recipe.named('rock'), _child('parts.0')), isEmpty);
    // The usual weight says nothing.
    option
      ..remove('later')
      ..['weight'] = ProceduralChoice.weight;
    expect(recipe.lost(red, _ground), isEmpty);
    recipe.move(red, _ground);
    expect((recipe.doc['parts'] as List<dynamic>).last, _part('red'));
  });

  test('a group can give its only child away and take another', () {
    final Recipe recipe = _recipe(<Object>[
      _part('group', <Object>[_part('leaf')], const <String, dynamic>{}),
      _part('rock'),
    ]);
    recipe.move(recipe.named('leaf'), _ground);
    final Recipe empty = Recipe(recipe.doc);
    expect(_outline(empty), 'group rock leaf');
    expect(empty.issues, <String>['parts.0 · add a shape or a child.']);
    empty.move(empty.named('rock'), _child('parts.0'));
    final Recipe filled = Recipe(empty.doc);
    expect(_outline(filled), 'group >rock leaf');
    expect(filled.issues, isEmpty);
  });

  test('what a group needs stays in it', () {
    final Recipe recipe = _recipe(<Object>[
      ..._grove(),
      _part('other', null, <String, dynamic>{'choose': <Json>[<String, dynamic>{'part': _part('green')}]}),
    ]);
    final String before = jsonEncode(recipe.doc);
    for (final String id in <String>['copy', 'green']) {
      final RecipePart part = recipe.named(id);
      expect(recipe.removable(part), isFalse, reason: id);
      expect(recipe.refusal(part, _ground), isNotNull, reason: id);
      expect(() => recipe.move(part, _ground), throwsStateError, reason: id);
      expect(() => recipe.remove(part), throwsStateError, reason: id);
      for (double y = 0; y < recipe.nodes.length + 1; y += .25) {
        expect(recipe.landing(recipe.nodes, part, y), isNull, reason: '$id at $y');
      }
    }
    expect(jsonEncode(recipe.doc), before);
  });

  test('a place that is not in the list takes nothing away', () {
    final Recipe recipe = _recipe(_grove());
    final String before = jsonEncode(recipe.doc);
    for (final (String id, PartPlace place) in <(String, PartPlace)>[
      ('rock', _child(null, -1)), ('rock', _child(null, 6)),
      ('twig', _child('parts.0', 3)), ('rock', _child('parts.0', 3)),
      ('rock', _child('parts.4', 1)), ('twig', _child('parts.4', 1)),
      ('red', _option('parts.1', 3)), ('rock', _option('parts.1', -1)),
    ]) {
      expect(recipe.refusal(recipe.named(id), place), isNotNull, reason: '$id to $place');
      expect(() => recipe.move(recipe.named(id), place), throwsStateError, reason: '$id to $place');
      expect(jsonEncode(recipe.doc), before, reason: '$id to $place');
    }
    expect(() => recipe.move(recipe.named('rock'), _child('parts.9')), throwsStateError);
    expect(jsonEncode(recipe.doc), before);
  });

  test('a part takes no branch that it grows on', () {
    final Recipe recipe = _recipe(_grove());
    for (final String key in <String>['parts.0', 'parts.0.children.0', 'parts.0.children.0.children.0']) {
      expect(recipe.refusal(recipe.named('oak'), _child(key)), 'A branch cannot grow from itself.');
      expect(() => recipe.move(recipe.named('oak'), _child(key)), throwsStateError);
    }
    expect(_outline(recipe), _outline(_recipe(_grove())));
  });

  test('files keep what is in them', () {
    const String folder = 'snippet/procedural-part';
    final Recipe recipe = _recipe(<Object>[
      '$folder/post',
      _part('held', null, <String, dynamic>{'colony': 'snippet/procedural-colony/oak'}),
      <String, dynamic>{..._part('listed'), 'children': '$folder/posts'},
      _part('pick', null, <String, dynamic>{
        'choose': <Object>['snippet/procedural-choice/wall', <String, dynamic>{'part': _part('red')}],
      }),
      _part('other', null, <String, dynamic>{'choose': <Json>[<String, dynamic>{'part': _part('green')}]}),
      _part('rock'),
    ]);
    final RecipePart rock = recipe.named('rock'), wall = recipe.named('snippet/procedural-choice/wall');
    expect(recipe.named('$folder/post').slots, isEmpty);
    expect(recipe.refusal(rock, _child('parts.0')), 'A shared setting keeps its own children.');
    expect(recipe.named('held').slots, <PartSlot>[PartSlot.child]);
    expect(recipe.refusal(rock, _copy('parts.1')), isNotNull);
    expect(recipe.named('listed').slots, isEmpty);
    expect(recipe.refusal(rock, _child('parts.2')), isNotNull);
    // The file of an alternative has a weight, so it is no part.
    expect(recipe.refusal(wall, _ground), 'A shared alternative stays among alternatives.');
    expect(recipe.move(wall, _option('parts.4', 0)).key, 'parts.4.choose.0.part');
    expect((Recipe(recipe.doc).named('other').data['choose'] as List<dynamic>).first, 'snippet/procedural-choice/wall');
  });

  test('a file with several parts fits among children only', () {
    final Recipe recipe = _recipe(<Object>[
      'snippet/procedural-part/posts',
      _part('colony', null, <String, dynamic>{'colony': <String, dynamic>{'radius': 4}}),
      _part('pick', null, <String, dynamic>{'choose': <Json>[<String, dynamic>{'part': _part('red')}]}),
    ]);
    final RecipePart posts = recipe.nodes.first;
    const PartLoad several = (many: true, levels: 0);
    for (final PartPlace place in <PartPlace>[_copy('parts.1'), _option('parts.2')]) {
      expect(recipe.refusal(posts, place), isNull);
      expect(recipe.refusal(posts, place, load: several), isNotNull);
      expect(() => recipe.move(posts, place, load: several), throwsStateError);
    }
    expect(recipe.landing(recipe.nodes, posts, 2.5, load: several), isNull);
    expect(recipe.move(posts, _child('parts.1'), load: several).key, 'parts.0.children.0');
  });

  test('a free copy can be given and taken', () {
    final List<Object> parts = <Object>[
      _part('rock'),
      _part('colony', null, <String, dynamic>{'colony': <String, dynamic>{'radius': 4}}),
    ];
    final Recipe given = _moved(parts, 'rock', _copy('parts.1'));
    expect(given.named('rock').key, 'parts.0.colony.part');
    expect(given.named('colony').slots, <PartSlot>[PartSlot.child]);
    final Recipe taken = _moved(List<Object>.from(given.doc['parts'] as List<dynamic>), 'rock', _ground);
    expect(_outline(taken), 'colony rock');
  });

  test('parts nest as deep as Iris lets them', () {
    final Recipe recipe = _recipe(<Object>[_chain('a', PackLimits.MAX_PROCEDURAL_PART_DEPTH), _chain('b', 2)]);
    expect(recipe.issues, isEmpty);
    final PartPlace end = _child(recipe.named('a1').key);
    expect(recipe.refusal(recipe.named('b2'), end), 'Parts can nest ${PackLimits.MAX_PROCEDURAL_PART_DEPTH} levels deep.');
    recipe.move(recipe.named('b1'), end);
    final Recipe full = Recipe(recipe.doc);
    expect(full.issues, isEmpty);
    expect(full.named('b1').depth, PackLimits.MAX_PROCEDURAL_PART_DEPTH);
  });

  test('the parts in files nest as well', () {
    const String folder = 'snippet/procedural-part';
    final Pack pack = Pack('sample', <String, Uint8List>{})
        .write('$folder/tower.json', _chain('t', 3))
        .write('$folder/towers.json', <Object>[_part('low'), 'snippet/tower'])
        .write('$folder/loop.json', _part('loop', <Object>['snippet/loop']));
    PartLoad load(Object part) => partLoad(_recipe(<Object>[part]).nodes.first, pack);
    expect(load('snippet/tower'), (many: false, levels: 2));
    expect(load('snippet/towers'), (many: true, levels: 2));
    expect(load(_part('a', <Object>[_part('b', <Object>['snippet/tower'])])), (many: false, levels: 4));
    expect(load(_part('ring', null, <String, dynamic>{'cluster': <String, dynamic>{'part': 'snippet/tower'}})), (many: false, levels: 3));
    final Json pick = _part('pick', null, <String, dynamic>{
      'choose': <Json>[<String, dynamic>{'weight': 2, 'part': 'snippet/tower'}],
    });
    expect(load(pick), (many: false, levels: 3));
    expect(partLoad(_recipe(<Object>[pick]).nodes.last, pack), (many: false, levels: 2));
    // Iris reads no file where it wants a list.
    expect(load(<String, dynamic>{..._part('a'), 'children': 'snippet/towers'}), (many: false, levels: 0));
    expect(load('snippet/none'), (many: false, levels: 0));
    // A file that leads back to itself has an end, as it has in Iris.
    expect(load('snippet/loop').levels, 1);

    final Recipe recipe = _recipe(<Object>[_chain('a', PackLimits.MAX_PROCEDURAL_PART_DEPTH), 'snippet/tower']);
    final RecipePart tower = recipe.named('snippet/tower');
    final PartLoad own = partLoad(tower, pack);
    final PartPlace low = _child(recipe.named('a3').key), high = _child(recipe.named('a2').key);
    final String before = jsonEncode(recipe.doc);
    expect(recipe.refusal(tower, high, load: own), 'Parts can nest ${PackLimits.MAX_PROCEDURAL_PART_DEPTH} levels deep.');
    expect(() => recipe.move(tower, high, load: own), throwsStateError);
    expect(jsonEncode(recipe.doc), before);
    expect(recipe.refusal(tower, low, load: own), isNull);
    expect(recipe.move(tower, low, load: own).key, '${recipe.named('a3').key}.children.1');
  });

  test('a file that many others share is read once', () {
    const String folder = 'snippet/procedural-part';
    const int last = 21, limit = PackLimits.MAX_PROCEDURAL_PART_DEPTH;
    final List<Object> tip = <Object>[_part('tip')];
    Json pick(String file) => _part('pick', null, <String, dynamic>{
      'choose': <Json>[for (int i = 0; i < 2; i++) <String, dynamic>{'part': 'snippet/$file'}],
    });
    Pack pack = Pack('sample', <String, Uint8List>{})
        .write('$folder/shared$last.json', _part('end', tip))
        .write('$folder/list$last.json', <Object>[_part('end', tip)])
        .write('$folder/ring$last.json', pick('ring0'));
    for (int i = 0; i < last; i++) {
      pack = pack
          .write('$folder/shared$i.json', pick('shared${i + 1}'))
          .write('$folder/list$i.json', <String>['snippet/list${i + 1}', 'snippet/list${i + 1}'])
          .write('$folder/ring$i.json', pick('ring${i + 1}'));
    }
    for (int i = 0; i < 2 * limit; i++) {
      pack = pack.write('$folder/long$i.json', _part('long', <Object>['snippet/long${i + 1}']));
    }
    PartLoad load(Object part, int files) {
      final _CountingPack counting = _CountingPack(pack);
      final PartLoad found = partLoad(_recipe(<Object>[part]).nodes.first, counting);
      // Whether the first file holds a list is asked as well.
      expect(counting.asked, lessThanOrEqualTo(files + 1), reason: '$part');
      return found;
    }

    expect(load('snippet/shared0', last + 1), (many: false, levels: last + 1));
    expect(load('snippet/list0', last + 1), (many: true, levels: 1));
    expect(load('snippet/ring0', last + 1), (many: false, levels: last + 1));
    // Nothing is read below the first level that Iris refuses.
    expect(load('snippet/long0', limit + 2), (many: false, levels: limit + 1));
    // The deepest place of a file counts, whichever comes first.
    final List<Object> both = <Object>['snippet/shared19', _part('a', <Object>[_part('b', <Object>['snippet/shared19'])])];
    for (final List<Object> children in <List<Object>>[both, both.reversed.toList()]) {
      expect(load(_part('top', children), 3).levels, 6);
    }
  });

  test('a part that stays where it is changes nothing', () {
    final Recipe recipe = _recipe(_grove());
    final String before = jsonEncode(recipe.doc);
    for (final RecipePart part in recipe.nodes.where((RecipePart part) => !part.isCopy)) {
      final int own = part.option ?? part.trail.last as int;
      for (final int index in <int>[own, own + 1]) {
        final PartPlace place = (parent: part.parent?.key, slot: part.slot, index: index);
        expect(recipe.stays(part, place), isTrue, reason: part.key);
        expect(recipe.move(part, place).key, part.key);
      }
    }
    expect(jsonEncode(recipe.doc), before);
  });

  test('a removed part takes its keys along and its neighbors close up', () {
    final Recipe recipe = _recipe(_grove());
    final PartMove move = recipe.remove(recipe.named('limb'));
    expect(move.key, isNull);
    expect(move.follow('parts.0.children.0'), isNull);
    expect(move.follow('parts.0.children.0.children.0'), isNull);
    expect(move.follow('parts.0.children.1'), 'parts.0.children.0');
    expect(move.follow('parts.1.choose.1.part'), 'parts.1.choose.1.part');
    expect(move.follow(''), '');
    expect(move.back.key, 'parts.0.children.0');
    expect(move.back.follow('parts.0.children.0'), 'parts.0.children.1');
    final Recipe next = Recipe(recipe.doc);
    next.remove(next.named('twig'));
    expect(next.named('oak').data, isNot(contains('children')));
  });

  test('the arrow keys have a place to go, or none', () {
    String? after(String id, PartStep step) {
      final Recipe recipe = _recipe(_grove());
      final PartPlace? place = recipe.neighbor(recipe.named(id), step);
      if (place == null) return null;
      return _outline(_moved(_grove(), id, place));
    }

    const String pick = 'pick >red >blue >>sky >base', ring = 'ring >copy >>fruit', post = 'snippet/procedural-part/post';
    expect(after('twig', PartStep.up), 'oak >twig >limb >>leaf $pick $ring $post rock');
    expect(after('limb', PartStep.down), 'oak >twig >limb >>leaf $pick $ring $post rock');
    // Onto the neighbor above it, and not onto the row above, which is a leaf of that one.
    expect(after('twig', PartStep.into), 'oak >limb >>leaf >>twig $pick $ring $post rock');
    expect(after('leaf', PartStep.out), 'oak >limb >leaf >twig $pick $ring $post rock');
    expect(after('blue', PartStep.out), 'oak >limb >>leaf >twig pick >red >base blue >sky $ring $post rock');
    expect(after('sky', PartStep.out), 'oak >limb >>leaf >twig pick >red >blue >sky >base $ring $post rock');
    // A copy stands in no list, so what leaves it goes to the group.
    expect(after('fruit', PartStep.out), 'oak >limb >>leaf >twig $pick ring >copy >fruit $post rock');
    for (final (String id, PartStep step) in <(String, PartStep)>[
      ('oak', PartStep.up), ('oak', PartStep.into), ('oak', PartStep.out),
      ('rock', PartStep.down), ('rock', PartStep.into),
      ('copy', PartStep.up), ('copy', PartStep.down), ('copy', PartStep.into),
      ('red', PartStep.up), ('blue', PartStep.down), ('base', PartStep.up),
    ]) {
      expect(after(id, step), isNull, reason: '$id $step');
    }
  });
}
