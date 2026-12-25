/// The places where shapes are tried.
library;

import 'mod_shape_blocks.dart';
import 'mod_shape_rules.dart';

const String _air = 'minecraft:air', _water = 'minecraft:water', _stone = 'minecraft:stone';
const Set<String> _alike = <String>{
  'minecraft:netherrack', 'minecraft:end_stone', 'minecraft:stone', 'minecraft:deepslate', 'minecraft:basalt', 'minecraft:blackstone', 'minecraft:soul_sand', 'minecraft:soul_soil',
};
const Map<String, String> _under = <String, String>{'minecraft:sand': 'minecraft:sand', 'minecraft:red_sand': 'minecraft:red_sand', 'minecraft:gravel': 'minecraft:gravel'};

/// What lies below the first block of a ground, and what further down.
(String, String) _below(String top) => switch (idOf(top)) {
  final String id when _alike.contains(id) => (id, id),
  final String id when id.endsWith('nylium') => ('minecraft:netherrack', 'minecraft:netherrack'),
  final String id when _under.containsKey(id) => (id, _stone),
  _ => ('minecraft:dirt', _stone),
};

/// Flat land with [top] as its highest block, at -1, and [deep] blocks of soil below it.
ShapeScene groundScene(String top, {int deep = 3, int x = 0, int y = 70, int z = 0}) {
  final (String soil, String rock) = _below(top);
  return ShapeScene((int _, int at, int _) => at >= 0 ? _air : at == -1 ? top : at >= -1 - deep ? soil : rock, 0, x: x, y: y, z: z);
}

/// The bottom of the sea.
ShapeScene waterScene(String floor, {int deep = 24, int x = 0, int y = 38, int z = 0}) {
  final (String soil, String rock) = _below(floor);
  return ShapeScene(
    (int _, int at, int _) => at >= deep ? _air : at >= 0 ? _water : at == -1 ? floor : at > -5 ? soil : rock, deep, x: x, y: y, z: z,
  );
}

/// The top of the sea, whose highest water is at -1, with the side of an iceberg where [ice] is true.
ShapeScene seaScene({bool ice = false, int x = 0, int y = 63, int z = 0}) => ShapeScene(
  (int px, int at, int pz) => ice && px == 1 && pz == 0 && at < 0 ? 'minecraft:packed_ice' : at >= 0 ? _air : at >= -40 ? _water : _stone, 0, x: x, y: y, z: z,
);

/// Land in the east whose top is level with the water in the west.
ShapeScene shoreScene(String top, {int y = 62}) {
  final ShapeScene land = groundScene(top);
  return ShapeScene((int px, int at, int pz) => px < 1 && at <= 0 && at > -4 ? _water : land.land(px, at - 1, pz), 1, y: y);
}

/// A cave of [high] blocks with its floor at -1.
ShapeScene caveScene(String rock, int high, {String fill = _air, int x = 0, int y = 20, int z = 0}) =>
    ShapeScene((int _, int at, int _) => at >= high + 64 ? _air : at >= 0 && at < high ? fill : rock, high + 64, x: x, y: y, z: z);

/// Rock with the end of a cave in the west, three wide and four high.
ShapeScene besideScene(String rock, {int x = 0, int y = 20, int z = 0}) =>
    ShapeScene((int px, int at, int pz) => at >= 128 || px <= -3 && at >= 0 && at < 4 && pz.abs() < 2 ? _air : rock, 128, x: x, y: y, z: z);

/// The inside of the rock.
ShapeScene rockScene(String rock, {int x = 0, int y = 20, int z = 0}) =>
    ShapeScene((int _, int at, int _) => at >= 128 ? _air : rock, 128, x: x, y: y, z: z);

ShapeScene skyScene = ShapeScene((int _, int _, int _) => _air, 0);
