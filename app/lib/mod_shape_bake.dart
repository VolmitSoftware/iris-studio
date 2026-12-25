/// Builds the variants of one part of a feature and turns them into objects of Iris.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'atlas.dart' show Json;
import 'block_cut.dart' show BlockTile;
import 'mod_blocks.dart';
import 'mod_content.dart';
import 'mod_jar.dart';
import 'mod_json.dart';
import 'mod_placement.dart';
import 'mod_shape_blocks.dart';
import 'mod_shape_features.dart';
import 'mod_shape_parts.dart';
import 'mod_shape_random.dart';
import 'mod_shape_rules.dart';
import 'mod_shape_run.dart';
import 'mod_shape_scene.dart';
import 'mod_shape_templates.dart' show isTurned;
import 'mod_values.dart';
import 'nbt.dart' show Nbt;
import 'object_file.dart';
import 'tile_entity.dart';

typedef _Cell = ({int x, int y, int z, String state, Uint8List? tile});

/// How an object is held in its place.
enum _Hold { ground, water, under, floor, ceiling, floating }

/// Builds the objects of a feature. The same feature always gives the same ones.
class ShapeBaker {
  static const int _variants = 12, _tries = 4, _mostCells = 600000, _layers = 8;
  static const String _elsewhere = 'It also appears where the original finds no place for it';
  final ModFeature feature;
  final ModLand land;
  final HeightLimits limits;
  final ShapeBlocks blocks;
  final Set<String> notes = <String>{};
  final Map<String, Object> files = <String, Object>{};
  final Map<Json, ShapeNoise> _noises = Map<Json, ShapeNoise>.identity();
  ShapeBaker(this.feature, this.land, this.limits, ModJar jar) : blocks = ShapeBlocks(land, jar);

  bool _livesIn(String tag) => feature.biomes.any((String biome) => land.biomes[biome]?.tags.contains(tag) ?? false);

  String get _rock => _livesIn('minecraft:is_nether') ? 'minecraft:netherrack' : _livesIn('minecraft:is_end') ? 'minecraft:end_stone' : 'minecraft:stone';
  String get _soil => _rock == 'minecraft:stone' ? 'minecraft:grass_block' : _rock;

  static final RegExp _wanted = RegExp(r'^(blocks?|tag|target|.*replaceable.*|can_place_on|valid_.*|base_block)$');

  /// The blocks that the conditions and rules inside [value] name, those of the shortest lists first.
  Set<String> _named(Object? value, {String? only}) {
    final List<Set<String>> sets = <Set<String>>[];
    void read(Object? value) {
      if (value is List<Object?>) value.forEach(read);
      if (value is! Json) return;
      value.forEach((String name, Object? each) {
        if (!(only == null ? _wanted.hasMatch(name) : name == only) || each is Json && blockId(each) == null || each is List<Object?> && each.any((Object? one) => one is! String)) return read(each);
        sets.add(<String>{
          if (each is Json) blockId(each)!
          else if (name == 'tag') ...blocks.members('#${'$each'.replaceFirst('#', '')}')
          else if (each != null) ...blocks.members(each),
        });
      });
    }

    read(value);
    sets.sort((Set<String> a, Set<String> b) => a.length - b.length);
    return <String>{for (final Set<String> each in sets) ...each};
  }

  bool _isGround(String block) => !isAir(block) && !isFluid(block) && isFull(block) && !isLeaves(block);

  _Hold _holdOf(ShapePart part) => switch (part.home) {
    ShapeHome.sea => _Hold.water,
    ShapeHome.under when part.place.spot != ModSpot.floor => _Hold.under,
    ShapeHome.ceiling => _Hold.ceiling,
    _ => switch (part.place.spot) {
      ModSpot.anywhere => _Hold.floating,
      ModSpot.floor => _Hold.floor,
      ModSpot.ceiling => _Hold.ceiling,
      ModSpot.ground => switch (part.place.water) { ModWater.surface => _Hold.water, ModWater.under => _Hold.under, _ => _Hold.ground },
    },
  };

  /// Whether the body appears in the open air too, as the floating islands do that are made of geodes.
  final Map<ShapePart, bool> _flies = <ShapePart, bool>{};

  bool _isFree(ShapePart part) =>
      _flies[part] ??= <int>[0, 1, 2].any((int variant) => !_run(part, ShapeWorld(skyScene), ShapeRandom('${feature.key}/sky/$variant'), 0, (variant + 0.5) / 3).isEmpty);

  /// What nobody can build, and whether a search aside found nothing. Both are for [_why].
  String? _missing;
  bool _aside = false;

  /// Whether the last run had water without room for it.
  bool _dry = false;

  ShapeWorld _run(ShapePart part, ShapeWorld world, ShapeRandom random, int y, double share) {
    final ShapeRun run = ShapeRun(world, blocks, random, limits, notes, _noises, shapeFeatures, share: share)..chain(part.inside, part.shape, 0, y, 0);
    _missing ??= run.missing;
    _aside = _aside || run.aside;
    _dry = run.dry;
    if (run.spills) throw const Refusal('Its water only flows when the game places it');
    return world;
  }

  ShapeScene _scene(ShapePart part, _Hold hold, String ground, int variant, {required bool wet, int deep = 3}) {
    final Band? band = part.place.band;
    final int middle = band == null ? 70 : ((band.least + band.most) / 2).round(), x = 1000 * variant, z = 700 * variant;
    if (part.home == ShapeHome.room) return besideScene(ground, x: x, y: middle, z: z);
    return switch (hold) {
      _Hold.ground => groundScene(ground, deep: deep, x: x, z: z),
      _Hold.water => seaScene(ice: isBlueIce(part.shape), x: x, y: limits.sea, z: z),
      _Hold.under => waterScene(ground, x: x, y: limits.sea - 24, z: z),
      _Hold.floor || _Hold.ceiling => caveScene(
        ground, part.home == ShapeHome.pillar ? 40 : 14 + variant * 2 % 16, fill: wet ? 'minecraft:water' : 'minecraft:air', x: x, y: band == null ? 20 : middle, z: z,
      ),
      _Hold.floating => part.home == ShapeHome.sky || middle > limits.sea + inTheSky && _isFree(part)
          ? ShapeScene(skyScene.land, 0, x: x, y: middle, z: z)
          : rockScene(ground, x: x, y: middle, z: z),
    };
  }

  /// The cells of one variant, or null when nothing was built.
  List<_Cell>? _build(ShapePart part, _Hold hold, String ground, int variant, int count, String seed, {required bool wet}) {
    final int only = switch (part.home) { ShapeHome.floor => 1, ShapeHome.ceiling => -1, _ => 0 };
    int deep = 3;
    for (int i = 0; i < _tries; i++) {
      final ShapeWorld world = ShapeWorld(_scene(part, hold, ground, variant, wet: wet, deep: deep), only: only);
      final ShapeRandom random = ShapeRandom('${feature.key}/$seed/$variant/$i');
      final int high = hold == _Hold.ceiling ? _ceilingOf(world) : 0;
      final Spread lift = part.place.lift;
      final int y = high + (hold == _Hold.floating ? 0 : random.between(lift.least, lift.most));
      _run(part, world, random, y, (variant + 0.5) / count);
      final List<_Cell> cells = <_Cell>[
        for (final (int x, int y, int z, String state) in world.cells)
          hold == _Hold.ceiling
              ? (x: x, y: high - y, z: z, state: _turnedOver(state), tile: _tile(world, x, y, z, state))
              : (x: x, y: y, z: z, state: state, tile: _tile(world, x, y, z, state)),
      ];
      // Where the rock is too deep for the water, the game has other places.
      if (_dry && i < _tries - 1) {
        deep--;
      } else if (cells.isNotEmpty) {
        return cells;
      }
    }
    return null;
  }

  static int _ceilingOf(ShapeWorld world) {
    int y = 0;
    while (!isSolid(world.at(0, y + 1, 0)) && y < 256) {
      y++;
    }
    return y;
  }

  /// Iris hangs an object by turning it over, so it has to be written the other way round.
  static String _turnedOver(String state) {
    const Map<String, String> other = <String, String>{'up': 'down', 'down': 'up', 'top': 'bottom', 'bottom': 'top', 'upper': 'lower', 'lower': 'upper'};
    if (!state.endsWith(']')) return state;
    return stateOf(idOf(state), <String, String>{
      for (final MapEntry<String, String> each in valuesOf(state).entries)
        other[each.key] ?? each.key: const <String>{'vertical_direction', 'facing', 'half', 'type'}.contains(each.key) ? other[each.value] ?? each.value : each.value,
    });
  }

  static Uint8List? _tile(ShapeWorld world, int x, int y, int z, String state) {
    final Map<String, Nbt>? fields = world.tile(x, y, z);
    return fields == null ? null : tileData(state, fields);
  }

  /// The grounds on which [part] builds something. Those in one list give the same blocks.
  List<List<String>> _groundsOf(ShapePart part, _Hold hold, String seed, {required bool wet}) {
    final bool chooses = choicesOf(part.shape) != null;
    final int tries = (choicesOf(part.shape)?.length ?? 0).clamp(3, 8);
    final List<String> named = part.place.allowed.expand((String each) => each.startsWith('#') ? blocks.members(each) : <String>[each]).where(_isGround).toList();
    final String usual = switch (hold) { _Hold.ground => _soil, _Hold.under => 'minecraft:sand', _ => _rock };
    // On its own block a shape would build no base.
    final Set<String> own = _named(part.shape, only: 'base_block');
    final Set<String> asked = <String>{
      ..._named(<Object?>[part.inside, part.shape]).where(_isGround),
      'minecraft:stone', 'minecraft:sand', 'minecraft:snow_block', 'minecraft:netherrack', 'minecraft:end_stone',
    };
    for (final Iterable<String> stage in <Iterable<String>>[
      named, <String>[usual], asked.where((String each) => !own.contains(each)).take(128), own.where(_isGround),
    ]) {
      final Map<String, (String ground, int filled, String blocks)> found = <String, (String, int, String)>{};
      for (final String ground in stage) {
        final List<List<_Cell>> built = <List<_Cell>>[for (int i = 0; i < tries; i++) ?_build(part, hold, ground, i, tries, seed, wet: wet)];
        if (built.isEmpty) continue;
        final Set<String> used = <String>{for (final List<_Cell> cells in built) for (final _Cell cell in cells) idOf(cell.state)};
        found[ground] = (ground, built.length, (used.toList()..sort()).join(' '));
        if (built.length == tries && stage.length == 1) break;
      }
      if (found.isEmpty) continue;
      final int best = found.values.map(((String, int, String) each) => each.$2).reduce(math.max);
      final Map<String, List<String>> groups = <String, List<String>>{};
      for (final (String ground, int filled, String blocks) in found.values) {
        if (chooses || filled == best) (groups[chooses ? blocks : ''] ??= <String>[]).add(ground);
      }
      return groups.values.toList();
    }
    return const <List<String>>[];
  }

  /// The placements of [part], with its objects written to [files] under [name].
  List<Json> bake(ShapePart part, String name) {
    _missing = null;
    _aside = part.aside;
    _Hold hold = _holdOf(part);
    bool wet = part.home == ShapeHome.under && hold == _Hold.floor;
    List<List<String>> grounds = _groundsOf(part, hold, name, wet: wet);
    if (grounds.isEmpty && !wet) {
      wet = hold == _Hold.floor || hold == _Hold.ceiling;
      if (hold == _Hold.ground && part.place.water == ModWater.shallow) hold = _Hold.under;
      if (wet || hold == _Hold.under) grounds = _groundsOf(part, hold, name, wet: wet);
    }
    if (grounds.isEmpty) {
      final ShapePart plain = part.plain ?? (throw Refusal(_why(part)));
      final List<Json> entries = bake(plain, name);
      notes.add(_elsewhere);
      return entries;
    }
    notes.addAll(part.place.notes);
    if (part.home == ShapeHome.room || isBlueIce(part.shape)) notes.add('How often it appears is an estimate');
    if (wet) notes.add(_elsewhere);
    if (part.place.tries > 1 && part.place.reach > 0) notes.add('Its groups are spread over the chunk');
    final Map<String, String> known = <String, String>{};
    final List<Json> entries = <Json>[
      for (final List<String> some in grounds) ..._entries(part, hold, some, name, known, wet: wet, several: grounds.length > 1),
    ];
    return entries.isEmpty ? throw const Refusal('It only digs, which Iris cannot do in caves') : entries;
  }

  /// Why nothing of [part] was built.
  String _why(ShapePart part) {
    if (_missing case final String type) return unknown(type);
    if (_aside) return edges;
    final Set<String> grounds = <String>{_soil, 'minecraft:sand', ..._named(part.shape).where(_isGround).take(16)};
    bool onShore(String ground) => !_run(part, ShapeWorld(shoreScene(ground, y: limits.sea - 1)), ShapeRandom('${feature.key}/shore'), 0, 0.5).isEmpty;
    return part.place.water == ModWater.under && grounds.any(onShore) ? 'It only changes the shore beside water' : 'It builds nothing where its placement puts it';
  }

  List<Json> _entries(ShapePart part, _Hold hold, List<String> grounds, String name, Map<String, String> known, {required bool wet, required bool several}) {
    List<List<_Cell>> all(int count) => <List<_Cell>>[for (int i = 0; i < count; i++) ?_build(part, hold, grounds.first, i, count, name, wet: wet)];
    final int most = all(3).fold(1, (int most, List<_Cell> each) => math.max(most, each.length)), count = (_mostCells ~/ most).clamp(4, _variants);
    final List<List<_Cell>> variants = all(count);
    if (variants.isEmpty) return const <Json>[];
    final int low = variants.expand((List<_Cell> each) => each).map((_Cell cell) => cell.y).reduce(math.min);
    // On the floor of a cave Iris puts the lowest block of each object itself, so only equally deep ones share a move.
    final Map<int, List<String>> places = <int, List<String>>{};
    for (final List<_Cell> cells in variants) {
      final Iterable<int> solid = cells.where((_Cell cell) => !isAir(cell.state)).map((_Cell cell) => cell.y);
      if (hold == _Hold.floor && solid.isEmpty) continue;
      final Uint8List file = _write(cells, low);
      final String same = String.fromCharCodes(file);
      if (!known.containsKey(same)) {
        known[same] = '${name}_${known.length + 1}';
        files['objects/${known[same]}.iob'] = file;
      }
      (places[hold == _Hold.floor ? solid.reduce(math.min) : low] ??= <String>[]).add(known[same]!);
    }
    final bool sunk = hold != _Hold.water && hold != _Hold.ceiling && hold != _Hold.floating &&
        variants.every((List<_Cell> cells) => cells.every((_Cell cell) => cell.y < 0 && !isAir(cell.state) && !isFluid(cell.state)));
    final double wide = variants.fold(0, (int sum, List<_Cell> cells) => sum + <(int, int)>{for (final _Cell cell in cells) (cell.x, cell.z)}.length) / variants.length;
    final bool open = part.place.allowed.isNotEmpty && !several;
    final Band? band = hold == _Hold.floating ? part.place.band : null;
    final int levels = band == null ? 1 : band.most - band.least + 1;
    return <Json>[
      for (final int foot in places.keys.toList()..sort())
        for (final Json each in part.place.objects(<String, dynamic>{'place': places[foot]!.toSet().length == 1 ? <String>[places[foot]!.first] : places[foot]}, limits))
          if (hold != _Hold.under || part.place.water != ModWater.shallow || each['underwater'] == true)
            _seldom(
              _settle(each, part, hold, foot, variants.length / count * places[foot]!.length / variants.length)..addAll(<String, dynamic>{
                if (!open && (several || !<String>[_soil, _rock, 'minecraft:sand'].contains(grounds.first)) && hold != _Hold.water && hold != _Hold.floating) 'groundWhitelist': grounds,
                if (sunk) 'meld': true,
                if (wet) 'underwater': true,
              }),
              _layers * 256 * levels / wide,
            ),
    ];
  }

  /// Covers the ground, or each of its levels, [_layers] times over at the most, as more of the same cannot be seen.
  static Json _seldom(Json entry, double most) {
    final double asked = numberOf(entry['density'], 1) * numberOf(entry['chance'], 1);
    if (asked <= math.max(1, most)) return entry;
    return entry
      ..remove('chance')
      ..['density'] = math.max(1, most.ceil());
  }

  Json _settle(Json entry, ShapePart part, _Hold hold, int low, double full) {
    final Json placed = <String, dynamic>{...entry};
    if (full < 1) placed['chance'] = rounded(numberOf(placed['chance'], 1) * full);
    final int y;
    switch (hold) {
      case _Hold.floating:
        final Json before = asJson(entry['translate'])!;
        placed['translate'] = <String, dynamic>{...before, 'y': wholeOf(before['y']) + low};
        if (!_isFree(part)) placed['meld'] = true;
        return placed..addAll(_turning(part));
      case _Hold.floor:
        y = low;
        // It closes the gaps below the base where the floor falls away, as the columns of the game do.
        placed['mode'] = part.home == ShapeHome.room ? 'MIN_HEIGHT' : 'ORGANIC_STILT';
      case _Hold.ceiling:
        y = -low;
        placed['mode'] = 'CEILING_HANG';
      case _Hold.water:
        y = 1 + low;
        placed['onwater'] = true;
      case _Hold.under:
        y = 1 + low;
        placed['underwater'] = true;
      case _Hold.ground:
        y = 1 + low;
    }
    placed.remove('translate');
    final int aside = part.home == ShapeHome.room ? 4 : 0;
    if (part.home == ShapeHome.room) placed['meld'] = true;
    if (y != 0 || aside != 0) placed['translate'] = <String, dynamic>{if (aside != 0) 'x': aside, 'y': y};
    if (low > 0 && hold == _Hold.ground) placed['requireSurfaceSupport'] = false;
    return placed..addAll(_turning(part));
  }

  static Json _turning(ShapePart part) {
    bool fixed(Object? value) => switch (value) {
      final List<Object?> list => list.any(fixed),
      final Json json => json['templates'] is List<Object?> && isTurned(json) || json.values.any(fixed),
      _ => false,
    };
    return fixed(part.shape) ? <String, dynamic>{'rotation': <String, dynamic>{'enabled': false}} : const <String, dynamic>{};
  }

  /// An object with its middle at the feature and [low] as its first layer.
  static Uint8List _write(List<_Cell> cells, int low) {
    int wide = 0, long = 0, high = 0;
    for (final _Cell cell in cells) {
      wide = math.max(wide, cell.x.abs());
      long = math.max(long, cell.z.abs());
      high = math.max(high, cell.y - low);
    }
    final List<_Cell> order = List<_Cell>.of(cells)
      ..sort((_Cell a, _Cell b) => a.y != b.y ? a.y - b.y : a.z != b.z ? a.z - b.z : a.x - b.x);
    final int height = high + 1;
    final List<String> palette = <String>{for (final _Cell cell in order) cell.state}.toList()..sort();
    final Map<String, int> places = <String, int>{for (final (int i, String state) in palette.indexed) state: i};
    final Int16List data = Int16List(order.length * 4);
    final List<BlockTile> tiles = <BlockTile>[];
    for (final (int i, _Cell cell) in order.indexed) {
      final int y = cell.y - low - height ~/ 2;
      data.setAll(i * 4, <int>[cell.x, y, cell.z, places[cell.state]!]);
      if (cell.tile case final Uint8List tile) tiles.add((x: cell.x, y: y, z: cell.z, data: tile));
    }
    return ObjectFile(wide * 2 + 1, height, long * 2 + 1, palette, data, tiles).write();
  }
}
