import 'package:iris_studio/choices.dart';
import 'package:test/test.dart';

List<String> keys(Iterable<Choice> choices) => [
  for (final Choice choice in choices) choice.key,
];

void main() {
  group('ranking', () {
    final Choices blocks = Choices.values([
      'minecraft:cobblestone',
      'minecraft:infested_stone',
      'minecraft:stone_bricks',
      'minecraft:stone',
      'minecraft:end/stone_pillar',
      'minecraft:sandstone',
      'minecraft:dirt',
    ], open: true, ids: true);

    test('orders exact, segment start, word start, then substring', () {
      expect(keys(blocks.match('stone')), [
        'minecraft:stone',
        'minecraft:stone_bricks',
        'minecraft:end/stone_pillar',
        'minecraft:infested_stone',
        'minecraft:cobblestone',
        'minecraft:sandstone',
      ]);
    });

    test('ignores case and the default namespace on both sides', () {
      final List<String> expected = keys(blocks.match('stone'));
      expect(keys(blocks.match('STONE')), expected);
      expect(keys(blocks.match('minecraft:stone')), expected);
      expect(
        keys(Choices.values(['STONE', 'Dirt']).match('minecraft:stone')),
        ['STONE'],
      );
    });

    test('does not match every id through the default namespace', () {
      expect(blocks.match('mine'), isEmpty);
      expect(blocks.match('craft:'), isEmpty);
    });

    test('finds a mod by its namespace and narrows to it', () {
      final Choices items = Choices.values([
        'minecraft:shaft',
        'create:shaft',
        'create:cogwheel',
      ], ids: true);
      expect(keys(items.match('create')), ['create:shaft', 'create:cogwheel']);
      expect(keys(items.match('create:sh')), ['create:shaft']);
      expect(keys(items.match('minecraft:sh')), ['minecraft:shaft']);
      expect(keys(items.match('shaft')), ['minecraft:shaft', 'create:shaft']);
    });

    test('treats spaces, underscores and hyphens alike', () {
      final Choices rows = Choices.values(['oak_log', 'dark-oak-log', 'log']);
      expect(keys(rows.match('oak log')), ['oak_log', 'dark-oak-log']);
      expect(keys(rows.match(' oak-log ')), ['oak_log', 'dark-oak-log']);
    });

    test('finds the words of a setting name with and without spaces', () {
      final Choices rows = Choices.values([
        'fluidHeight',
        'maxHeightLimit',
        'heightmaps',
        'oak_log',
      ]);
      expect(keys(rows.match('fluid height')), ['fluidHeight']);
      expect(keys(rows.match('fluidheight')), ['fluidHeight']);
      expect(keys(rows.match('fluidHeight')), ['fluidHeight']);
      expect(keys(rows.match('oaklog')), ['oak_log']);
      expect(keys(rows.match('height')), [
        'heightmaps',
        'fluidHeight',
        'maxHeightLimit',
      ]);
    });

    test('matches tags with or without the leading mark', () {
      final Choices tags = Choices.values([
        '#minecraft:dirt',
        '#minecraft:logs',
      ], ids: true);
      expect(keys(tags.match('logs')), ['#minecraft:logs']);
      expect(keys(tags.match('#log')), ['#minecraft:logs']);
      expect(keys(tags.match('#minecraft:logs')), ['#minecraft:logs']);
    });

    test('searches descriptions last and never the file path', () {
      final Choices rows = Choices.of([
        const Choice('A', 'Grows a tall tree'),
        const Choice('TREE'),
        const Choice('b', '', 'biomes/b.json'),
      ]);
      expect(keys(rows.match('tree')), ['TREE', 'A']);
      expect(rows.match('json'), isEmpty);
    });

    test('finds a value by its name, by its key and by words of both', () {
      final Choices rows = Choices.of([
        const Choice('hot/beach', '', 'biomes/hot/beach.json', 'Beach · Hot'),
        const Choice('cold/beach', '', 'biomes/cold/beach.json', 'Beach · Cold'),
        const Choice('x9', '', 'biomes/x9.json', 'Long beach: end'),
      ]);
      expect(rows.items.first.name, 'Beach · Hot');
      expect(keys(rows.match('beach')), ['hot/beach', 'cold/beach', 'x9']);
      expect(keys(rows.match('cold/beach')), ['cold/beach']);
      expect(keys(rows.match('Beach · Cold')), ['cold/beach']);
      expect(keys(rows.match('cold beach')), ['cold/beach']);
      expect(keys(rows.match('x9')), ['x9']);
      expect(keys(rows.match('beach: e')), ['x9']);
      expect(rows.match('json'), isEmpty);
    });

    test('keeps the list order inside a rank', () {
      final Choices rows = Choices.values(['trees/oak', 'oak', 'bush/oak']);
      expect(keys(rows.match('oa')), ['trees/oak', 'oak', 'bush/oak']);
    });

    test('puts recent values first only while nothing is typed', () {
      final Choices rows = Choices.values(['a', 'b', 'c', 'cb']);
      expect(keys(rows.match('', first: ['c', 'gone', 'b'])), [
        'c', 'b', 'a', 'cb',
      ]);
      expect(keys(rows.match('b', first: ['cb'])), ['b', 'cb']);
    });

    test('returns the prepared list for an empty term', () {
      expect(blocks.match('  '), same(blocks.items));
    });

    test('prepares a list once and every match is one of its choices', () {
      int built = 0;
      final Choices rows = Choices(() {
        built++;
        return [
          for (int i = 0; i < 4662; i++) Choice('trees/kind${i % 37}/tree_$i'),
        ];
      });
      expect(built, 0);
      for (final String term in ['t', 'tr', 'tree', 'tree 46', 'zz', '']) {
        final List<Choice> found = rows.match(term);
        expect(found.toSet().length, found.length);
        expect(rows.items.toSet().containsAll(found), isTrue);
        if (term.isNotEmpty) {
          final String plain = term.replaceAll(' ', '_');
          expect(found.length,
              rows.items.where((Choice c) => c.key.contains(plain)).length);
        }
      }
      expect(built, 1);
    });
  });

  group('known values', () {
    test('compares enums exactly', () {
      final Choices modes = Choices.values(['ADD', 'FILL']);
      expect(modes.has('ADD'), isTrue);
      expect(modes.has('add'), isFalse);
      expect(modes.has('SMEAR'), isFalse);
      expect(modes.open, isFalse);
    });

    test('compares ids without case and default namespace', () {
      final Choices items = Choices.values(['minecraft:stone'], ids: true);
      expect(items.has('stone'), isTrue);
      expect(items.has('MINECRAFT:STONE'), isTrue);
      expect(items.has('create:stone'), isFalse);
      expect(items.find('stone')?.key, 'minecraft:stone');
    });

    test('knows nothing about a value when the list is empty', () {
      expect(Choices.values([], open: true).has('mod:thing'), isTrue);
    });

    test('asks the lookup before building a long list', () {
      final Choices files = Choices(
        () => throw StateError('built'),
        open: true,
        known: (String value) => value == 'plains',
      );
      expect(files.has('plains'), isTrue);
      expect(files.has('ocean'), isFalse);
    });
  });

  group('cursor', () {
    Choices letters({bool open = false}) =>
        Choices.values(['alpha', 'beta', 'bravo', 'delta'], open: open);

    test('starts on the current value', () {
      final ChoiceCursor cursor = ChoiceCursor(letters(), 'bravo');
      expect(cursor.active, 2);
      expect(cursor.selected?.key, 'bravo');
      expect(cursor.entered, 'bravo');
    });

    test('starts on nothing when no value is set', () {
      final ChoiceCursor cursor = ChoiceCursor(letters(), '');
      expect(cursor.active, -1);
      expect(cursor.entered, isNull);
      cursor.move(ChoiceStep.down, 3);
      expect(cursor.active, 0);
    });

    test('moves by row, page and end and stays in the list', () {
      final ChoiceCursor cursor = ChoiceCursor(letters(), 'alpha');
      cursor.move(ChoiceStep.up, 2);
      expect(cursor.active, 0);
      cursor.move(ChoiceStep.down, 2);
      expect(cursor.active, 1);
      cursor.move(ChoiceStep.pageDown, 2);
      expect(cursor.active, 3);
      cursor.move(ChoiceStep.pageDown, 2);
      expect(cursor.active, 3);
      cursor.move(ChoiceStep.pageUp, 2);
      expect(cursor.active, 1);
      cursor.move(ChoiceStep.last, 2);
      expect(cursor.active, 3);
      cursor.move(ChoiceStep.first, 2);
      expect(cursor.active, 0);
    });

    test('typing filters at once and moves to the best match', () {
      final ChoiceCursor cursor = ChoiceCursor(letters(), 'delta')..type('b');
      expect(keys(cursor.rows), ['beta', 'bravo']);
      expect(cursor.active, 0);
      expect(cursor.entered, 'beta');
      cursor.type('');
      expect(cursor.active, 3);
    });

    test('an open list takes a typed value it does not name', () {
      final ChoiceCursor cursor = ChoiceCursor(letters(open: true), '');
      cursor.type(' mod:thing ');
      expect(cursor.rows, isEmpty);
      expect(cursor.typed, 'mod:thing');
      expect(cursor.entered, 'mod:thing');
      cursor.type('beta');
      expect(cursor.typed, isNull);
      cursor.type('bet');
      expect(cursor.typed, 'bet');
      expect(cursor.entered, 'beta');
    });

    test('a closed list never takes a typed value', () {
      final ChoiceCursor cursor = ChoiceCursor(letters(), '')..type('mod');
      expect(cursor.typed, isNull);
      expect(cursor.entered, isNull);
    });

    test('an unlisted value leads an open list and is absent from a closed one', () {
      final ChoiceCursor open = ChoiceCursor(letters(open: true), 'mod:thing');
      expect(open.rows.first.key, 'mod:thing');
      expect(open.unlisted(open.rows.first), isTrue);
      expect(open.unlisted(open.rows[1]), isFalse);
      expect(open.active, 0);
      open.type('thing');
      expect(keys(open.rows), ['mod:thing']);
      final ChoiceCursor closed = ChoiceCursor(letters(), 'SMEAR');
      expect(keys(closed.rows), ['alpha', 'beta', 'bravo', 'delta']);
      expect(closed.active, -1);
    });

    test('a known value outside the list leads it without a mark', () {
      final ChoiceCursor cursor = ChoiceCursor(
        Choices(
          () => const [Choice('trees/oak')],
          open: true,
          known: (String value) => value.split('#').first == 'trees/oak',
        ),
        'trees/oak#3',
      );
      expect(keys(cursor.rows), ['trees/oak#3', 'trees/oak']);
      expect(cursor.active, 0);
      expect(cursor.isSelected(cursor.rows.first), isTrue);
      expect(cursor.isSelected(cursor.rows.last), isFalse);
      expect(cursor.unlisted(cursor.rows.first), isFalse);
    });

    test('an empty choice is selected when no value is set', () {
      final ChoiceCursor cursor = ChoiceCursor(
        Choices.of(const [Choice('', 'Every region'), Choice('north')]), '');
      expect(cursor.active, 0);
      expect(cursor.entered, '');
    });

    test('a long list pages by the visible rows', () {
      final ChoiceCursor cursor = ChoiceCursor(
        Choices.values([for (int i = 0; i < 100; i++) 'row_$i']), 'row_50');
      cursor.move(ChoiceStep.pageDown, 11);
      expect(cursor.active, 61);
    });
  });
}
