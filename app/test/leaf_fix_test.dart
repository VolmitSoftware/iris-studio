import 'dart:collection';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:iris_studio/block_cut.dart' show BlockTile;
import 'package:iris_studio/bundle_io.dart';
import 'package:iris_studio/iob.dart';
import 'package:iris_studio/iris_data.dart';
import 'package:iris_studio/java_numbers.dart';
import 'package:iris_studio/leaf_fix.dart';
import 'package:iris_studio/materials.dart' show inlineStates;
import 'package:iris_studio/object_file.dart';
import 'package:iris_studio/preview.dart' show Voxel;
import 'package:iris_studio/schema.dart';
import 'package:test/test.dart';

const String _log = 'minecraft:oak_log[axis=y]', _birch = 'minecraft:birch_log[axis=y]';
const String _leaves = 'minecraft:oak_leaves[distance=7,persistent=true,waterlogged=false]';
const String _falling = 'minecraft:oak_leaves[distance=7,persistent=false,waterlogged=false]';
const Long _seed = Long(0, 42);
const List<(int, int, int)> _sides = <(int, int, int)>[(1, 0, 0), (-1, 0, 0), (0, 1, 0), (0, -1, 0), (0, 0, 1), (0, 0, -1)];

typedef _At = (int, int, int);

/// Blocks by their place, before they are an object.
class _Build {
  final Map<_At, String> blocks = <_At, String>{};
  void put(int x, int y, int z, String block) => blocks[(x, y, z)] = block;

  void trunk(int height, [String log = _log]) {
    for (int y = 0; y < height; y++) {
      put(0, y, 0, log);
    }
  }

  void blob(int cx, int cy, int cz, int r, String block) {
    for (int x = cx - r; x <= cx + r; x++) {
      for (int y = cy - r; y <= cy + r; y++) {
        for (int z = cz - r; z <= cz + r; z++) {
          put(x, y, z, block);
        }
      }
    }
  }

  Uint8List get object => encodeFixedObject(64, 64, 64, <Voxel>[
    for (final MapEntry<_At, String> each in blocks.entries) (x: each.key.$1, y: each.key.$2, z: each.key.$3, block: each.value),
  ]);
}

Uint8List _tree() => (_Build()
      ..trunk(8)
      ..blob(10, 8, 0, 2, _leaves))
    .object;

Map<_At, String> _blocks(Uint8List object) {
  final ObjectFile file = ObjectFile.read(object);
  return <_At, String>{
    for (int i = 0; i < file.cells.length; i += 4)
      (file.cells[i], file.cells[i + 1], file.cells[i + 2]): file.palette[file.cells[i + 3]],
  };
}

String _name(String state) => state.split('[').first;
Set<_At> _woodIn(Map<_At, String> blocks) => <_At>{
  for (final MapEntry<_At, String> each in blocks.entries)
    if (_name(each.value).endsWith('_log')) each.key,
};
Map<_At, Map<String, String>> _leavesIn(Map<_At, String> blocks) => <_At, Map<String, String>>{
  for (final MapEntry<_At, String> each in blocks.entries)
    if (_name(each.value).endsWith('_leaves')) each.key: inlineStates(each.value),
};

/// The steps from the next log to each leaf that has one within six, counted without the code under test.
Map<_At, int> _steps(Map<_At, String> blocks) {
  final Set<_At> wood = _woodIn(blocks), leaves = _leavesIn(blocks).keys.toSet();
  final Map<_At, int> steps = <_At, int>{};
  final Queue<_At> queue = Queue<_At>.of(wood);
  while (queue.isNotEmpty) {
    final _At at = queue.removeFirst();
    final int next = (steps[at] ?? 0) + 1;
    if (next > 6) continue;
    for (final (int x, int y, int z) in _sides) {
      final _At beside = (at.$1 + x, at.$2 + y, at.$3 + z);
      if (leaves.contains(beside) && !steps.containsKey(beside)) {
        steps[beside] = next;
        queue.add(beside);
      }
    }
  }
  return steps;
}

void main() {
  test('every leaf ends up near a log and says how far it is', () {
    final LeafFix fix = fixLeaves(_tree(), _seed);
    expect(fix.left, 0);
    final Map<_At, String> after = _blocks(fix.object);
    final Map<_At, int> steps = _steps(after);
    final Map<_At, Map<String, String>> leaves = _leavesIn(after);
    expect(leaves, isNotEmpty);
    leaves.forEach((_At at, Map<String, String> states) {
      expect(states, <String, String>{'distance': '${steps[at]}', 'persistent': 'false', 'waterlogged': 'false'}, reason: '$at');
    });
  });

  test('branches are made of the wood that the trunk has most of', () {
    final _Build build = _Build()
      ..trunk(8)
      ..put(3, 0, 0, _birch)
      ..put(3, 1, 0, _birch)
      ..blob(11, 7, 0, 1, _leaves);
    final LeafFix fix = fixLeaves(build.object, _seed);
    expect(fix.added + fix.turned, greaterThan(0));
    final Map<_At, String> after = _blocks(fix.object);
    for (final _At at in _woodIn(after).difference(_woodIn(build.blocks))) {
      expect(_name(after[at]!), 'minecraft:oak_log', reason: '$at');
    }
  });

  test('leaves beyond the reach stay where they are and never fall off', () {
    final Uint8List object = (_Build()
          ..trunk(4)
          ..blob(20, 2, 0, 1, _falling))
        .object;
    final LeafFix fix = fixLeaves(object, _seed, reach: 5);
    expect((fix.added, fix.turned, fix.unreached, fix.falling, fix.left), (0, 0, 27, 27, 27));
    for (final Map<String, String> states in _leavesIn(_blocks(fix.object)).values) {
      expect(states, containsPair('persistent', 'true'));
      expect(states, containsPair('distance', '7'));
    }
  });

  test('a reach of 0 has no limit', () {
    final Uint8List object = (_Build()
          ..trunk(4)
          ..blob(20, 2, 0, 1, _leaves))
        .object;
    final LeafFix fix = fixLeaves(object, _seed, reach: 0);
    expect(fix.left, 0);
    expect(fix.added, greaterThan(0));
    expect(_leavesIn(_blocks(fix.object)).values.map((Map<String, String> states) => states['persistent']).toSet(), <String>{'false'});
  });

  test('the same seed gives the same branches', () {
    expect(fixLeaves(_tree(), _seed).object, fixLeaves(_tree(), _seed).object);
    expect(fixLeaves(_tree(), leafSeed('trees/oak/oakfancy6')).object, isNot(fixLeaves(_tree(), leafSeed('trees/oak/oakfancy5')).object));
  });

  test('the seed of a key is the one of Iris', () {
    expect('${leafSeed('trees/mixed/amylarge1')}', '60b29a0de056c99a');
    expect('${leafSeed('trees/oak/thoakgeneric2')}', '1e2729c4c92791bf');
    expect('${leafSeed('trees/darkoak/medgeneric5')}', '9f89ba14401300d9');
  });

  test('no leaf comes or goes, except those that turn into wood', () {
    final Map<_At, String> before = _blocks(_tree());
    final LeafFix fix = fixLeaves(_tree(), _seed);
    final Map<_At, String> after = _blocks(fix.object);
    expect(_leavesIn(after), hasLength(_leavesIn(before).length - fix.turned));
    expect(after, hasLength(before.length + fix.added));
    expect(after.keys, containsAll(before.keys));
    expect(fix.leaves, _leavesIn(before).length);
  });

  test('leaves without any log are kept from falling off', () {
    final LeafFix fix = fixLeaves((_Build()..blob(0, 0, 0, 1, _falling)).object, _seed);
    expect((fix.added, fix.left, fix.needed), (0, 27, true));
    for (final Map<String, String> states in _leavesIn(_blocks(fix.object)).values) {
      expect((states['persistent'], states['distance']), ('true', '7'));
    }
  });

  test('an object without leaves stays as it is', () {
    final _Build build = _Build()
      ..trunk(5, 'minecraft:mushroom_stem')
      ..blob(0, 6, 0, 2, 'minecraft:red_mushroom_block');
    final LeafFix fix = fixLeaves(build.object, _seed);
    expect((fix.leaves, fix.needed), (0, false));
    expect(fix.object, build.object);
  });

  test('a branch leaves other blocks alone', () {
    final _Build build = _Build()
      ..trunk(9)
      ..blob(10, 4, 0, 1, _leaves);
    for (int y = 0; y <= 8; y++) {
      for (int z = -2; z <= 2; z++) {
        build.put(5, y, z, y.isEven ? 'minecraft:dirt' : 'minecraft:air');
      }
    }
    final LeafFix fix = fixLeaves(build.object, _seed);
    expect(fix.left, 0);
    final Map<_At, String> after = _blocks(fix.object);
    build.blocks.forEach((_At at, String block) {
      if (block != _leaves) expect(after[at], block, reason: '$at');
    });
  });

  test('leaves say how many steps the log is away', () {
    final _Build build = _Build()..trunk(4);
    for (int x = 1; x <= 6; x++) {
      build.put(x, 2, 0, _leaves);
    }
    build.put(6, 2, 0, _falling);
    final LeafFix fix = fixLeaves(build.object, _seed);
    expect((fix.added, fix.turned, fix.marked, fix.unreached, fix.falling), (0, 0, 6, 0, 1));
    final Map<_At, String> after = _blocks(fix.object);
    for (int x = 1; x <= 6; x++) {
      expect(inlineStates(after[(x, 2, 0)]!), containsPair('distance', '$x'));
    }
  });

  test('a second time changes nothing', () {
    final LeafFix first = fixLeaves(_tree(), _seed), second = fixLeaves(first.object, _seed);
    expect((first.needed, second.needed), (true, false));
    expect(second.object, first.object);
    final Uint8List hedge = fixLeaves((_Build()..blob(0, 0, 0, 1, _falling)).object, _seed).object;
    final LeafFix again = fixLeaves(hedge, _seed);
    expect((again.unreached, again.left, again.needed), (27, 27, false));
  });

  test('a leaf beside a log that is set to fall off is a problem too', () {
    final Uint8List object = (_Build()
          ..trunk(4)
          ..put(1, 2, 0, _falling)
          ..put(1, 3, 0, 'oak_leaves')
          ..put(-1, 3, 0, _leaves))
        .object;
    final LeafFix fix = fixLeaves(object, _seed);
    expect((fix.unreached, fix.falling, fix.needed), (0, 2, true));
    expect(_blocks(fix.object)[(1, 3, 0)], 'oak_leaves[distance=1,persistent=false]');
  });

  test('leaves that never fall off and get no branch are no problem to solve', () {
    final Uint8List object = (_Build()
          ..trunk(4)
          ..put(1, 2, 0, _leaves)
          ..blob(30, 2, 0, 1, _leaves))
        .object;
    final LeafFix fix = fixLeaves(object, _seed);
    expect((fix.unreached, fix.left, fix.marked, fix.falling, fix.needed), (27, 27, 0, 0, false));
    // Another distance for the leaf by the log would be all.
    expect(fix.object, object);
  });

  test('a log without its axis still gives branches a direction', () {
    final Uint8List object = (_Build()
          ..trunk(8, 'oak_log')
          ..blob(10, 8, 0, 2, _leaves))
        .object;
    final Map<_At, String> after = _blocks(fixLeaves(object, _seed).object);
    final Set<String> grown = <String>{for (final _At at in _woodIn(after)) if (at.$1 != 0) after[at]!};
    expect(grown, isNotEmpty);
    expect(grown, everyElement(matches(r'^oak_log\[axis=[xyz]\]$')));
  });

  test('bamboo holds no leaves', () {
    // Not in the tag prevents_nearby_leaf_decay of Minecraft.
    final Uint8List object = (_Build()
          ..trunk(4, 'minecraft:bamboo_block[axis=y]')
          ..put(1, 2, 0, _falling))
        .object;
    expect(fixLeaves(object, _seed).unreached, 1);
  });

  test('many small groups are fixed as well as a few', () {
    final _Build build = _Build()..trunk(30);
    for (int x = -8; x <= 8; x += 4) {
      for (int z = -8; z <= 8; z += 4) {
        for (int y = 0; y < 30; y += 2) {
          if (x.abs() + z.abs() > 4) build.put(x, y, z, _falling);
        }
      }
    }
    final LeafFix fix = fixLeaves(build.object, _seed);
    expect(fix.unreached, greaterThan(256));
    expect(fix.left, 0);
  });

  test('air, contents and unknown blocks survive', () {
    final ObjectFile tree = ObjectFile.read(_tree());
    final Uint8List contents = Uint8List.fromList(<int>[0, 15, ...ascii.encode('minecraft:chest'), 0, 2, ...ascii.encode('{}')]);
    final int own = tree.palette.length;
    final ObjectFile file = ObjectFile(
      tree.width,
      tree.height,
      tree.depth,
      <String>[...tree.palette, 'minecraft:air', 'mill:gear[turn=3]{speed:2}', 'minecraft:chest[facing=east]', 'minecraft:stone', 'minecraft:structure_void'],
      // The last block stands outside of the box, as in some packs.
      Int16List.fromList(<int>[...tree.cells, 0, 20, 0, own, 0, 21, 0, own + 1, 0, 22, 0, own + 2, 0, 23, 0, own + 4, 40, 0, 0, own]),
      <BlockTile>[(x: 0, y: 22, z: 0, data: contents)],
    );
    final LeafFix fix = fixLeaves(file.write(), _seed);
    expect(fix.needed, isTrue);
    final ObjectFile after = ObjectFile.read(fix.object);
    expect((after.width, after.height, after.depth), (file.width, file.height, file.depth));
    expect(after.palette.take(file.palette.length), file.palette);
    final Map<_At, String> blocks = _blocks(fix.object);
    expect(blocks[(0, 20, 0)], 'minecraft:air');
    expect(blocks[(40, 0, 0)], 'minecraft:air');
    expect(blocks[(0, 21, 0)], 'mill:gear[turn=3]{speed:2}');
    expect(blocks[(0, 23, 0)], 'minecraft:structure_void');
    expect(after.tiles, hasLength(1));
    expect(after.tiles.single.data, contents);
  });

  test('every leaf and every log of Minecraft is known by its name', () {
    final Registries registries = Schemas(repositoryBundle('..', 'iris/editor')).values.registries;
    for (final String block in registries.ids('block')) {
      final Map<String, List<String>> states = registries.states(block)!;
      expect(isLeaf(block), states.containsKey('distance') && states.containsKey('persistent'), reason: block);
      if (isLog(block)) expect(states, contains('axis'), reason: block);
    }
    expect(registries.ids('block').where(isLog), hasLength(greaterThan(40)));
  });

  test('random trees never lose a block and always end up near logs', () {
    final math.Random random = math.Random(7);
    for (int round = 0; round < 60; round++) {
      final _Build build = _Build()..trunk(3 + random.nextInt(12));
      for (int blob = 0; blob < 1 + random.nextInt(4); blob++) {
        build.blob(random.nextInt(24) - 12, 4 + random.nextInt(14), random.nextInt(24) - 12, random.nextInt(4), random.nextBool() ? _leaves : _falling);
      }
      build.blob(random.nextInt(24) - 12, random.nextInt(10), random.nextInt(24) - 12, random.nextInt(2), 'minecraft:stone');
      if (_woodIn(build.blocks).isEmpty) continue;
      final Uint8List object = build.object;
      final LeafFix fix = fixLeaves(object, Long(0, round), reach: 0);
      final Map<_At, String> before = _blocks(object), after = _blocks(fix.object);
      expect(fix.unreached, _leavesIn(before).length - _steps(before).length, reason: 'round $round');
      expect(fix.left, _leavesIn(after).length - _steps(after).length, reason: 'round $round');
      before.forEach((_At at, String block) {
        if (_name(block) == 'minecraft:oak_leaves') {
          expect(_name(after[at]!), isIn(<String>['minecraft:oak_leaves', 'minecraft:oak_log']));
        } else {
          expect(after[at], block);
        }
      });
    }
  });
}
