/// Grows a tree of a mod many times and keeps the variants that show its whole range.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'atlas.dart' show Json;
import 'block_cut.dart' show BlockTile;
import 'mod_json.dart';
import 'mod_tree_extras.dart';
import 'mod_tree_growth.dart';
import 'mod_tree_world.dart';
import 'mod_values.dart';
import 'nbt.dart';
import 'object_file.dart';
import 'tile_entity.dart';

/// One grown tree. The free block on the ground under it is 0, 0, 0.
class GrownTree {
  final Map<Spot, String> blocks;

  /// The lowest layer that it has a block in, the highest one, and how far it goes to the sides.
  final int lowest, high, reach;
  const GrownTree._(this.blocks, this.lowest, this.high, this.reach);

  factory GrownTree(Map<Spot, String> blocks) {
    int lowest = 1 << 20, high = 0, reach = 0;
    for (final Spot at in blocks.keys) {
      lowest = math.min(lowest, at.y);
      high = math.max(high, at.y);
      reach = math.max(reach, math.max(at.x.abs(), at.z.abs()));
    }
    return GrownTree._(blocks, lowest, high, reach);
  }

  /// The object of it, whose lowest layer lies [depth] blocks under the free one.
  Uint8List encode(int depth) {
    final int width = reach * 2 + 1, height = high + depth + 1, middle = height ~/ 2;
    final Map<String, int> palette = <String, int>{};
    final Int16List cells = Int16List(blocks.length * 4);
    final List<BlockTile> tiles = <BlockTile>[];
    int next = 0;
    blocks.forEach((Spot at, String state) {
      final int y = at.y + depth - middle;
      cells[next++] = at.x;
      cells[next++] = y;
      cells[next++] = at.z;
      cells[next++] = palette[state] ??= palette.length;
      if (idOf(state) != 'minecraft:bee_nest') return;
      if (tileData(state, _bees(at.key % 2 + 2)) case final Uint8List data) tiles.add((x: at.x, y: y, z: at.z, data: data));
    });
    return ObjectFile(width, height, width, palette.keys.toList(), cells, tiles).write();
  }

  /// The bees that a nest of Minecraft starts with.
  static Map<String, Nbt> _bees(int count) => <String, Nbt>{
    'bees': Nbt.list(<Nbt>[
      for (int i = 0; i < count; i++)
        Nbt.compound(<String, Nbt>{
          'entity_data': const Nbt.compound(<String, Nbt>{'id': Nbt.text('minecraft:bee')}),
          'ticks_in_hive': Nbt.int32(100 + i * 200),
          'min_ticks_in_hive': const Nbt.int32(600),
        }),
    ]),
  };

  bool isLike(GrownTree other) =>
      blocks.length == other.blocks.length && blocks.entries.every((MapEntry<Spot, String> each) => other.blocks[each.key] == each.value);
}

const Set<String> _soil = <String>{'minecraft:dirt', 'minecraft:grass_block', 'minecraft:grass_block[snowy=false]'};

/// What a tree grows from. The same source and seed give the same tree.
class TreeSource {
  final Json tree;
  final List<Json> extras;

  /// The block that the ground is made of.
  final String ground;
  final Map<String, List<String>> tags;
  const TreeSource(this.tree, {this.extras = const <Json>[], required this.ground, required this.tags});

  /// Grows tree [number] of a [seed], or gives null when nothing came of it.
  GrownTree? grow(int seed, [int number = 0]) {
    // The dice of Minecraft start alike for seeds that lie evenly apart.
    seed = treeSeed('$number of $seed');
    final TreeWorld world = TreeWorld(Dice(seed), ground: ground, odd: seed & 1, tags: tags);
    if (!growTree(tree, world)) return null;
    for (final Json each in extras) {
      addExtra(each, world);
    }
    // Soil under a tree is what the land has there anyway.
    world.blocks.removeWhere((Spot at, String state) => state == air || at.y < 0 && (state == world.before(at) || _soil.contains(state)));
    return world.blocks.isEmpty ? null : GrownTree(world.blocks);
  }

  /// [count] trees at most, spread evenly from the lowest and smallest to the largest. One that is there several times
  /// comes that much more often.
  List<GrownTree> bake(int seed, int count) {
    // Small ones are quick to grow, and one mushroom of twelve is twice as tall.
    final int tries = count * (isPlain ? 10 : 3);
    final List<GrownTree> grown = <GrownTree>[for (int i = 0; i < tries; i++) ?grow(seed, i)];
    if (grown.isEmpty) throw const Refusal('It places nothing');
    final List<int> order = <int>[for (int i = 0; i < grown.length; i++) i]
      ..sort((int a, int b) {
        final int byHeight = grown[a].high - grown[b].high, bySize = grown[a].blocks.length - grown[b].blocks.length;
        return byHeight != 0 ? byHeight : bySize != 0 ? bySize : a - b;
      });
    final Map<GrownTree, int> kept = <GrownTree, int>{};
    for (int i = 0; i < count; i++) {
      final GrownTree next = grown[order[(i * (order.length - 1) / math.max(1, count - 1)).round()]];
      final GrownTree alike = kept.keys.firstWhere(next.isLike, orElse: () => next);
      kept[alike] = (kept[alike] ?? 0) + 1;
    }
    final int shared = kept.values.reduce((int a, int b) => a.gcd(b));
    return <GrownTree>[
      for (final MapEntry<GrownTree, int> each in kept.entries)
        for (int i = 0; i < each.value; i += shared) each.key,
    ];
  }

  /// Whether two trees can only differ in their height and single leaves.
  bool get isPlain =>
      typeOf(tree) != 'tree' && typeOf(tree) != 'huge_fungus' ||
      typeOf(tree['trunk_placer']) == 'straight_trunk_placer' && asList(tree['decorators']).isEmpty;

  /// [grown] with soil under the ground that it changed, so that a step in the land leaves no gap.
  GrownTree bedded(GrownTree grown) {
    final String soil = ground.startsWith('minecraft:grass_block') ? 'minecraft:dirt' : ground;
    return GrownTree(<Spot, String>{
      ...grown.blocks,
      for (final Spot at in grown.blocks.keys)
        if (at.y == -1 && !grown.blocks.containsKey(at.by(0, -1, 0)) && (at.x.abs() > 1 || at.z.abs() > 1)) at.by(0, -1, 0): soil,
    });
  }
}
