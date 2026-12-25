import 'package:iris_studio/block_upgrade.dart';
import 'package:test/test.dart';

/// Data versions of Minecraft 1.13, 1.14, 1.16.5 and 1.21.4. What to expect comes from the game's own upgrade to 26.4.1.
const int _v13 = 1519, _v14 = 1952, _v16 = 2586, _v21 = 4189;

void main() {
  test('renamed blocks have their name of today', () {
    expect(currentBlock('minecraft:grass', _v16), 'minecraft:short_grass');
    expect(currentBlock('minecraft:grass_path', _v16), 'minecraft:dirt_path');
    expect(currentBlock('minecraft:chain[axis=x,waterlogged=false]', _v21), 'minecraft:iron_chain[axis=x,waterlogged=false]');
    expect(currentBlock('minecraft:wall_sign[facing=north,waterlogged=false]', _v13), 'minecraft:oak_wall_sign[facing=north,waterlogged=false]');
    expect(currentBlock('minecraft:sign[rotation=3]', _v13), 'minecraft:oak_sign[rotation=3]');
    expect(currentBlock('minecraft:chain'), 'minecraft:iron_chain');
  });

  test('a stone slab is only the smooth one in files that are old enough', () {
    expect(currentBlock('minecraft:stone_slab[type=top,waterlogged=false]', _v13), 'minecraft:smooth_stone_slab[type=top,waterlogged=false]');
    expect(currentBlock('minecraft:stone_slab[type=top,waterlogged=false]', _v14), 'minecraft:stone_slab[type=top,waterlogged=false]');
    expect(currentBlock('minecraft:stone_slab'), 'minecraft:stone_slab');
  });

  test('a cauldron with water is a block of its own', () {
    expect(currentBlock('minecraft:cauldron[level=0]', _v16), 'minecraft:cauldron');
    expect(currentBlock('minecraft:cauldron[level=3]', _v16), 'minecraft:water_cauldron[level=3]');
    expect(currentBlock('minecraft:cauldron', _v16), 'minecraft:cauldron');
  });

  test('sides of walls have a height', () {
    expect(currentBlock('minecraft:cobblestone_wall[east=true,north=false,south=false,up=true,waterlogged=false,west=true]', _v14),
        'minecraft:cobblestone_wall[east=low,north=none,south=none,up=true,waterlogged=false,west=low]');
    const String current = 'minecraft:cobblestone_wall[east=low,north=none,south=none,up=true,waterlogged=false,west=tall]';
    expect(currentBlock(current, _v16), current);
  });

  test('redstone wire connects on the other side as well', () {
    String wire(String sides) => 'minecraft:redstone_wire[$sides]';
    expect(currentBlock(wire('east=side,north=none,power=0,south=none,west=none'), _v14), wire('east=side,north=none,power=0,south=none,west=side'));
    expect(currentBlock(wire('east=none,north=none,power=0,south=none,west=none'), _v14), wire('east=side,north=side,power=0,south=side,west=side'));
    expect(currentBlock(wire('east=side,north=up,power=0,south=none,west=none'), _v14), wire('east=side,north=up,power=0,south=none,west=none'));
    expect(currentBlock(wire('east=none,north=none,power=0,south=none,west=none'), _v16), wire('east=none,north=none,power=0,south=none,west=none'));
  });

  test('a creaking heart says how awake it is', () {
    expect(currentBlock('minecraft:creaking_heart[active=true,axis=y]', _v21), 'minecraft:creaking_heart[axis=y,creaking_heart_state=awake]');
    expect(currentBlock('minecraft:creaking_heart[active=false,axis=y]', _v21), 'minecraft:creaking_heart[axis=y,creaking_heart_state=uprooted]');
  });

  test('everything else stays, also blocks of mods', () {
    for (final String state in const <String>['minecraft:oak_log[axis=x]', 'test:chain[axis=y]', 'minecraft:white_wall_banner[facing=east]', 'test:stone_wall[north=true]']) {
      expect(currentBlock(state, _v13), state);
    }
  });
}
