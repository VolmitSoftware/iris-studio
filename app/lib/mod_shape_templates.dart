/// Templates that a feature places, turned and changed by their processors as Minecraft does it.
library;

import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'atlas.dart' show Json;
import 'materials.dart' show turnedBlock;
import 'mod_jar.dart';
import 'mod_json.dart';
import 'mod_shape_blocks.dart';
import 'mod_shape_bodies.dart' show fill;
import 'mod_shape_rules.dart';
import 'mod_shape_run.dart';
import 'mod_values.dart';
import 'nbt.dart';
import 'nbt_file.dart';

final Map<String, ShapeFeature> templateFeatures = <String, ShapeFeature>{'template': _template, 'fossil': _fossil};

/// The turns that a template can take, by their name.
const Map<String, int> turns = <String, int>{'none': 0, 'clockwise_90': 1, '180': 2, 'counterclockwise_90': 3};

typedef _Block = ({int x, int y, int z, int state, Map<String, Nbt>? tile});

class ShapeTemplate {
  static final Expando<Map<String, ShapeTemplate>> _read = Expando<Map<String, ShapeTemplate>>();
  final int width, height, depth;
  final List<List<String>> palettes;
  final List<_Block> _blocks;
  final bool hasEntities;
  const ShapeTemplate._(this.width, this.height, this.depth, this.palettes, this._blocks, {required this.hasEntities});

  /// The template [id] of [jar]. Throws a [Refusal] when it has none.
  static ShapeTemplate of(ModJar? jar, String id) {
    final String key = fullId(id), space = namespaceOf(key), path = key.split(':').last;
    if (jar == null) throw Refusal('Its template $key is not in the file');
    return (_read[jar] ??= <String, ShapeTemplate>{}).putIfAbsent(key, () {
      final Uint8List? file = jar.data['data/$space/structure/$path.nbt'] ?? jar.data['data/$space/structures/$path.nbt'];
      if (file == null) throw Refusal('Its template $key is not in the file');
      try {
        return ShapeTemplate._open(readNbt(file).$2);
      } on FormatException {
        throw Refusal('Its template $key cannot be read');
      }
    });
  }

  static List<Nbt> _list(Nbt? tag) => switch (tag?.value) { final List<Nbt> list => list, _ => const <Nbt>[] };
  static Map<String, Nbt> _fields(Nbt? tag) => switch (tag?.value) { final Map<String, Nbt> fields => fields, _ => const <String, Nbt>{} };
  static List<int> _place(Nbt? tag) => switch (tag?.value) {
    final List<int> ints when ints.length == 3 => ints,
    final List<Nbt> list when list.length == 3 && list.every((Nbt each) => each.value is int) => <int>[for (final Nbt each in list) each.value as int],
    _ => throw const FormatException(),
  };

  static String _state(Nbt tag) {
    final Map<String, Nbt> fields = _fields(tag);
    final Object? id = (fields['Name'] ?? fields['id'])?.value;
    if (id is! String) throw const FormatException();
    return stateOf(fullId(id), <String, String>{
      for (final MapEntry<String, Nbt> value in _fields(fields['Properties'] ?? fields['properties']).entries) value.key: '${value.value.value}',
    });
  }

  factory ShapeTemplate._open(Map<String, Nbt> root) {
    final <int>[int width, int height, int depth] = _place(root['size']);
    final List<Nbt> several = _list(root['palettes']);
    final List<List<String>> palettes = <List<String>>[
      for (final List<Nbt> palette in several.isEmpty ? <List<Nbt>>[_list(root['palette'])] : several.map(_list)) <String>[for (final Nbt state in palette) _state(state)],
    ];
    final int states = palettes.map((List<String> palette) => palette.length).reduce(math.min);
    final List<_Block> blocks = <_Block>[];
    for (final Nbt entry in _list(root['blocks'])) {
      final Map<String, Nbt> block = _fields(entry);
      final <int>[int x, int y, int z] = _place(block['pos']);
      final Object? state = block['state']?.value;
      if (state is! int || state < 0 || state >= states) throw const FormatException();
      blocks.add((x: x, y: y, z: z, state: state, tile: block['nbt'] == null ? null : _fields(block['nbt'])));
    }
    return ShapeTemplate._(width, height, depth, palettes, blocks, hasEntities: _list(root['entities']).isNotEmpty);
  }

  /// Places it turned clockwise by [quarters], with its first corner at [corner].
  bool place(ShapeRun run, Spot corner, int quarters, List<Json> processors) {
    if (_blocks.isEmpty) return false;
    if (hasEntities) run.notes.add('Leaves out the entities of its templates');
    final List<String> palette = palettes[run.random.nextInt(palettes.length)];
    final _Processing processing = _Processing(run, corner);
    final List<_Placed> original = <_Placed>[], placed = <_Placed>[];
    for (final _Block block in _blocks) {
      final (int dx, int dz) = switch (quarters) {
        1 => (-block.z, block.x),
        2 => (-block.x, -block.z),
        3 => (block.z, -block.x),
        _ => (block.x, block.z),
      };
      final _Placed first = _Placed((corner.$1 + dx, corner.$2 + block.y, corner.$3 + dz), palette[block.state], block.tile, block.y);
      _Placed? now = first;
      for (final Json processor in processors) {
        if (now != null) now = processing.change(processor, now);
      }
      if (now == null) continue;
      original.add(first);
      placed.add(now);
    }
    for (final Json processor in processors) {
      if (_Processing.typeOfProcessor(processor) == 'capped') processing.capped(processor, placed);
    }
    for (final _Placed block in placed) {
      final (int x, int y, int z) = block.at;
      String state = turnedBlock(block.state, quarters);
      if (const <String>{'minecraft:structure_void', 'minecraft:structure_block', 'minecraft:jigsaw'}.contains(idOf(state))) continue;
      if (fluidOf(run.at(x, y, z)) == 'water' && !isAir(state) && run.blocks.has(state, 'waterlogged')) state = withValue(state, 'waterlogged', 'true');
      isAir(state) ? fill(run, x, y, z, state) : run.world.putTile(x, y, z, state, block.tile ?? const <String, Nbt>{});
    }
    return true;
  }
}

class _Placed {
  final Spot at;
  final String state;
  final Map<String, Nbt>? tile;

  /// Its height in the template.
  final int up;
  const _Placed(this.at, this.state, this.tile, this.up);
  _Placed as(String state, [Map<String, Nbt>? tile]) => _Placed(at, state, tile ?? this.tile, up);
}

/// The processors that [holder] names, from the file when they are a list of their own.
List<Json> processorsOf(ModJar? jar, Object? holder) {
  Object? at = holder;
  if (at is String) {
    if (at == 'minecraft:empty') return const <Json>[];
    final String key = fullId(at);
    final Uint8List? file = jar?.data['data/${namespaceOf(key)}/worldgen/processor_list/${key.split(':').last}.json'];
    // Since 26.4 the file can be the list itself.
    at = modJson(file) ?? (file == null ? null : modJson(utf8.encode('{"processors":${utf8.decode(file, allowMalformed: true)}}')));
    if (at == null) throw Refusal('It needs $key, which no file describes');
  }
  final Object? list = at is Json ? at['processors'] : at;
  return <Json>[for (final Object? each in asList(list)) ?asJson(each)];
}

class _Processing {
  final ShapeRun run;
  final Spot corner;
  _Processing(this.run, this.corner);

  static String typeOfProcessor(Json processor) => typeOf(processor, processor.containsKey('processor_type') ? 'processor_type' : 'type');

  _Placed? change(Json processor, _Placed block) {
    final String id = idOf(block.state);
    switch (typeOfProcessor(processor)) {
      case 'block_ignore':
        return asList(processor['blocks']).any((Object? each) => idOf(stateText(each)) == id) ? null : block;
      case 'block_rot':
        final Object? rotting = processor['rottable_blocks'];
        return (rotting == null || run.blocks.among(rotting, block.state)) && run.unit > numberOf(processor['integrity']) ? null : block;
      case 'rule':
        for (final Object? each in asList(processor['rules'])) {
          final Json rule = asJson(each) ?? const <String, dynamic>{};
          if (!run.matches(rule['input_predicate'], block.state, block.at.$2)) continue;
          if (!run.matches(rule['location_predicate'], run.at(block.at.$1, block.at.$2, block.at.$3), block.at.$2)) continue;
          if (_near(rule['position_predicate'], block.at)) return _Placed(block.at, stateText(rule['output_state']), _tile(rule, block.tile), block.up);
        }
        return block;
      case 'gravity':
        final (int x, int _, int z) = block.at;
        final int ground = run.world.height(x, z, ShapeRules.counting('${processor['heightmap'] ?? 'WORLD_SURFACE_WG'}'));
        return _Placed((x, ground + wholeOf(processor['offset'], 0) + block.up, z), block.state, block.tile, block.up);
      case 'jigsaw_replacement':
        if (id != 'minecraft:jigsaw') return block;
        final String becomes = switch (block.tile?['final_state']?.value) { final String state when state.isNotEmpty => stateText(state), _ => air };
        return becomes == 'minecraft:structure_void' ? null : _Placed(block.at, becomes, null, block.up);
      case 'protected_blocks':
        return run.blocks.among(processor['value'], run.at(block.at.$1, block.at.$2, block.at.$3)) ? null : block;
      case 'lava_submerged_block':
        return fluidOf(run.at(block.at.$1, block.at.$2, block.at.$3)) == 'lava' && !isFull(block.state) ? block.as('minecraft:lava') : block;
      case 'block_age':
        return block.as(_aged(block.state, numberOf(processor['mossiness'])));
      case 'blackstone_replace':
        return block.as(_blackened(block.state));
      case 'capped' || 'nop':
        return block;
      case final String type:
        run.notes.add('Leaves out the processor $type');
        return block;
    }
  }

  void capped(Json processor, List<_Placed> blocks) {
    final Json? inner = asJson(processor['delegate']);
    if (inner == null) return;
    final List<int> order = List<int>.generate(blocks.length, (int i) => i);
    run.random.shuffle(order);
    int left = run.roll(processor['limit']);
    for (final int i in order) {
      if (left <= 0) return;
      final _Placed? changed = change(inner, blocks[i]);
      if (changed == null || changed.state == blocks[i].state && changed.at == blocks[i].at) continue;
      blocks[i] = changed;
      left--;
    }
  }

  Map<String, Nbt>? _tile(Json rule, Map<String, Nbt>? tile) {
    final Json? modifier = asJson(rule['block_entity_modifier']);
    return switch (typeOf(modifier)) {
      'append_loot' => <String, Nbt>{...?tile, 'LootTable': Nbt.text('${modifier!['loot_table']}')},
      'clear' => null,
      _ => tile,
    };
  }

  bool _near(Object? rule, Spot at) {
    final Json? json = asJson(rule);
    if (json == null) return true;
    final String type = typeOf(json, json.containsKey('predicate_type') ? 'predicate_type' : 'type');
    if (type == 'always_true') return true;
    final int dx = (at.$1 - corner.$1).abs(), dy = (at.$2 - corner.$2).abs(), dz = (at.$3 - corner.$3).abs();
    final int far = type != 'axis_aligned_linear_pos' ? dx + dy + dz : switch (json['axis']) { 'x' => dx, 'z' => dz, _ => dy };
    final double least = numberOf(json['min_dist'], 0), most = numberOf(json['max_dist'], 0);
    final double low = numberOf(json['min_chance'], 0), high = numberOf(json['max_chance'], 0);
    return run.unit <= low + (high - low) * (most == least ? 1 : ((far - least) / (most - least)).clamp(0, 1));
  }

  String _stairs(String id) => '$id[facing=${const <String>['north', 'east', 'south', 'west'][run.random.nextInt(4)]},half=${run.random.nextBool() ? 'top' : 'bottom'}]';

  String _aged(String state, double moss) {
    const String bricks = 'minecraft:stone_brick', mossy = 'minecraft:mossy_stone_brick';
    final String id = idOf(state);
    String same(String id) => stateOf(id, valuesOf(state));
    String one(List<String> plain, List<String> grown) {
      final List<String> some = run.unit < moss ? grown : plain;
      return some[run.random.nextInt(some.length)];
    }

    if (const <String>{'minecraft:stone_bricks', 'minecraft:stone', 'minecraft:chiseled_stone_bricks'}.contains(id)) {
      if (run.unit >= 0.5) return state;
      return one(<String>['minecraft:cracked_stone_bricks', _stairs('${bricks}_stairs')], <String>['minecraft:mossy_stone_bricks', _stairs('${mossy}_stairs')]);
    }
    if (id.endsWith('_stairs')) {
      return run.unit >= 0.5 ? state : one(const <String>['minecraft:stone_slab', '${bricks}_slab'], <String>[same('${mossy}_stairs'), '${mossy}_slab']);
    }
    if (id.endsWith('_slab')) return run.unit < moss ? same('${mossy}_slab') : state;
    if (id.endsWith('_wall')) return run.unit < moss ? same('${mossy}_wall') : state;
    return id == 'minecraft:obsidian' && run.unit < 0.15 ? 'minecraft:crying_obsidian' : state;
  }

  static const Map<String, String> _whole = <String, String>{
    'cobblestone': 'blackstone', 'mossy_cobblestone': 'blackstone', 'stone': 'polished_blackstone', 'stone_bricks': 'polished_blackstone_bricks',
    'mossy_stone_bricks': 'polished_blackstone_bricks', 'chiseled_stone_bricks': 'chiseled_polished_blackstone',
    'cracked_stone_bricks': 'cracked_polished_blackstone_bricks', 'iron_bars': 'iron_chain', 'smooth_stone_slab': 'polished_blackstone_slab',
  };

  static String _blackened(String state) {
    final RegExpMatch? part = RegExp(r'^minecraft:(?:mossy_)?(cobblestone|stone|stone_brick)_(stairs|slab|wall)$').firstMatch(idOf(state));
    final String? whole = _whole[idOf(state).replaceFirst('minecraft:', '')];
    if (part == null && whole == null) return state;
    final String id = whole ?? '${const <String, String>{'cobblestone': 'blackstone', 'stone': 'polished_blackstone'}[part![1]] ?? 'polished_blackstone_brick'}_${part[2]}';
    return stateOf('minecraft:$id', <String, String>{
      for (final MapEntry<String, String> value in valuesOf(state).entries)
        if (const <String>{'facing', 'half', 'type'}.contains(value.key)) value.key: value.value,
    });
  }
}

List<int> _turnsOf(Json entry) {
  final List<Object?> named = asList(entry['rotations']);
  return named.isEmpty ? const <int>[0, 1, 2, 3] : <int>[for (final Object? each in named) turns['$each'] ?? 0];
}

/// The templates that [config] picks from, with what else it says about each.
List<Json> templatesOf(Json config) => <Json>[
  for (final Object? each in asList(config['templates']))
    if (each is Json) asJson(each['data']) ?? each else <String, dynamic>{'id': '$each'},
];

/// Whether the templates of [config] keep to some directions.
bool isTurned(Json config) => templatesOf(config).any((Json entry) => _turnsOf(entry).toSet().length < 4);

/// The first corner of a template of [size] whose middle is at [at].
Spot _corner(Spot at, (int, int) size, int quarters) {
  final int x = size.$1 ~/ 2, z = size.$2 ~/ 2;
  final (int dx, int dz) = switch (quarters) { 1 => (z, -x), 2 => (x, z), 3 => (-z, x), _ => (-x, -z) };
  return (at.$1 + dx, at.$2, at.$3 + dz);
}

bool _template(ShapeRun run, Json config, int x, int y, int z) {
  final List<Json> entries = templatesOf(config);
  if (entries.isEmpty) return false;
  final Json entry = entries[run.choose(<double>[for (final Object? each in asList(config['templates'])) numberOf(asJson(each)?['weight'], 1)])];
  final List<int> ways = _turnsOf(entry);
  final int quarters = ways[run.random.nextInt(ways.length)];
  final ShapeTemplate template = ShapeTemplate.of(run.blocks.jar, '${entry['id'] ?? entry['template']}');
  return template.place(run, _corner((x, y, z), (template.width, template.depth), quarters), quarters, processorsOf(run.blocks.jar, config['processors']));
}

bool _fossil(ShapeRun run, Json config, int x, int y, int z) {
  final List<Object?> bones = asList(config['fossil_structures']), overlays = asList(config['overlay_structures']);
  final int quarters = run.random.nextInt(4), chosen = run.choose(List<double>.filled(bones.length, 1));
  final ShapeTemplate bone = ShapeTemplate.of(run.blocks.jar, '${bones[chosen]}'), overlay = ShapeTemplate.of(run.blocks.jar, '${overlays[chosen]}');
  final int wide = quarters.isOdd ? bone.depth : bone.width, long = quarters.isOdd ? bone.width : bone.depth;
  int lowest = y;
  for (int i = 0; i < wide * long; i++) {
    lowest = math.min(lowest, run.world.height(x - wide ~/ 2 + i % wide, z - long ~/ 2 + i ~/ wide, ShapeRules.counting('OCEAN_FLOOR_WG')));
  }
  final int at = math.max(lowest - 15 - run.random.nextInt(10), run.limits.bottom + 10 - run.world.scene.y);
  final (int dx, int dz) = switch (quarters) { 1 => (bone.depth - 1, 0), 2 => (bone.width - 1, bone.depth - 1), 3 => (0, bone.width - 1), _ => (0, 0) };
  final Spot corner = (x - wide ~/ 2 + dx, at, z - long ~/ 2 + dz);
  int empty = 0;
  for (int i = 0; i < 8; i++) {
    final String there = run.at(x - wide ~/ 2 + (i.isOdd ? wide - 1 : 0), at + (i & 2 == 0 ? 0 : bone.height - 1), z - long ~/ 2 + (i < 4 ? 0 : long - 1));
    if (isAir(there) || isFluid(there)) empty++;
  }
  if (empty > wholeOf(config['max_empty_corners_allowed'])) return false;
  bone.place(run, corner, quarters, processorsOf(run.blocks.jar, config['fossil_processors']));
  overlay.place(run, corner, quarters, processorsOf(run.blocks.jar, config['overlay_processors']));
  return true;
}
