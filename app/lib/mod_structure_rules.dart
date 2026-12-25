/// What the processors of a template do to its blocks.
library;

import 'dart:math' as math;

import 'atlas.dart' show Json;
import 'block_upgrade.dart';
import 'land_files.dart';
import 'mod_blocks.dart' show blockId, blockValues;
import 'mod_json.dart';
import 'mod_structure_template.dart' show noPool;
import 'mod_values.dart' show irisBlock, numberOf, rollOf, typeOf, wholeOf;
import 'nbt.dart';

/// A block where it stands, and what its block entity says.
typedef PlacedBlock = ({int x, int y, int z, String state, Map<String, Nbt>? tile});

/// The name of a block state in any of its written forms, with its values in order.
String stateOf(Object? state) {
  if (state is String && state.contains('[')) {
    final Json read = irisBlock(state);
    return currentBlock(_named('${read['block']}', <String, String>{...?(read['data'] as Map<String, String>?)}));
  }
  return currentBlock(_named(blockId(state) ?? 'minecraft:air', blockValues(state)));
}

String? _idOf(Object? block) => switch (blockId(block)) { final String id => currentBlock(id), _ => null };

String _named(String id, Map<String, String> values) => values.isEmpty
    ? id
    : '$id[${<String>[for (final String key in values.keys.toList()..sort()) '$key=${values[key]}'].join(',')}]';

Map<String, String> _values(String state) => <String, String>{
  if (state.contains('['))
    for (final String pair in state.substring(state.indexOf('[') + 1, state.length - 1).split(',')) pair.split('=').first: pair.split('=').last,
};

String _name(String state) => state.split('[').first;

int _times(int number, int by) => ((number & 0xffff) * by + (((number >>> 16) * by & 0xffff) << 16)) & 0xffffffff;

int _mixed(int hash, int number) {
  final int next = _times((hash ^ number) & 0xffffffff, 0x9E3779B1);
  return next ^ next >>> 15;
}

/// The same number for the same text on every machine.
int seedOf(String text) => text.codeUnits.fold(0x2545F491, _mixed);

/// The random numbers of one block. Every processor gets the same ones, because the game makes them from the place.
class _Draws {
  final int seed;
  int _at = 0;
  int? _hash;
  final PlacedBlock block;
  _Draws(this.seed, this.block);

  void restart() => _at = 0;
  double next() {
    final int hash = _hash ??= _mixed(_mixed(_mixed(_mixed(0x2545F491, seed), block.x), block.y), block.z);
    return _mixed(_mixed(hash, ++_at), 0x85EBCA6B) / 4294967296;
  }
}

typedef _Test = bool Function(PlacedBlock block, _Draws draws);

abstract class _Step {
  /// Null takes the block away.
  PlacedBlock? change(PlacedBlock block, _Draws draws);
  List<PlacedBlock> finish(List<PlacedBlock> blocks, int seed) => blocks;
}

class _Rule {
  final _Test test;
  final String output;
  final Map<String, Nbt>? Function(Map<String, Nbt>? tile) tile;
  final Json? edit;

  /// The block that [edit] looks for.
  final String? finds;
  const _Rule(this.test, this.output, this.tile, this.edit, this.finds);
}

class _Rules extends _Step {
  final List<_Rule> rules;
  _Rules(this.rules);

  @override
  PlacedBlock? change(PlacedBlock block, _Draws draws) {
    for (final _Rule rule in rules) {
      if (rule.test(block, draws)) return (x: block.x, y: block.y, z: block.z, state: rule.output, tile: rule.tile(block.tile));
    }
    return block;
  }
}

class _Gone extends _Step {
  final bool Function(String block) has;

  /// How likely a block stays.
  final double stays;
  _Gone(this.has, [this.stays = -1]);

  @override
  PlacedBlock? change(PlacedBlock block, _Draws draws) => has(_name(block.state)) && (stays < 0 || draws.next() > stays) ? null : block;
}

class _Capped extends _Step {
  final _Step inner;
  final Object? limit;
  _Capped(this.inner, this.limit);

  @override
  PlacedBlock? change(PlacedBlock block, _Draws draws) => block;

  @override
  List<PlacedBlock> finish(List<PlacedBlock> blocks, int seed) {
    final math.Random random = math.Random(_mixed(seed, blocks.length));
    final List<PlacedBlock> result = List<PlacedBlock>.of(blocks);
    int left = rollOf(limit, random);
    for (final int i in List<int>.generate(blocks.length, (int i) => i)..shuffle(random)) {
      if (left <= 0) break;
      final PlacedBlock? changed = inner.change(blocks[i], _Draws(seed, blocks[i]));
      if (changed == null || identical(changed, blocks[i])) continue;
      result[i] = changed;
      left--;
    }
    return result;
  }
}

class TemplateRules {
  final List<_Step> _steps;

  /// Processors and tests that only their mod can run.
  final Set<String> code;

  /// Whether it asks for what stands in the land. Studio cannot know, so nothing changes there.
  final bool asksLand;

  /// Whether two copies of a piece can differ.
  final bool chance;

  /// The height above the ground at which each column stands, or null when the piece stays as it is.
  final int? ground;

  /// The loot tables that it gives to blocks.
  final Set<String> lootTables;

  /// The blocks that it can make.
  final Set<String> made;

  /// The same as edits of an Iris structure, or null when they cannot say it.
  final List<Json>? edits;
  const TemplateRules._(this._steps, this.code, this.asksLand, this.chance, this.ground, this.lootTables, this.made, this.edits);

  /// [processors] is the key of a list or the list itself.
  factory TemplateRules.read(Object? processors, LandFiles land) {
    Object? list = processors;
    if (processors is String) {
      final String key = fullId(processors);
      list = key == noPool ? null : land.entry('processor_list', key);
    }
    return _Reader(land).read(list is Json ? list['processors'] : list);
  }

  bool get isEmpty => _steps.isEmpty;

  /// The blocks that find of [edits] name.
  Set<String> get found => <String>{for (final Json edit in edits ?? const <Json>[]) _editFinds(edit)};

  /// What is left of [blocks], which are counted from the middle of the lowest layer of the structure's first piece.
  List<PlacedBlock> apply(List<PlacedBlock> blocks, int seed) {
    if (_steps.isEmpty) return blocks;
    List<PlacedBlock> result = <PlacedBlock>[];
    for (final PlacedBlock block in blocks) {
      final _Draws draws = _Draws(seed, block);
      PlacedBlock? now = block;
      for (final _Step step in _steps) {
        draws.restart();
        now = step.change(now!, draws);
        if (now == null) break;
      }
      if (now != null) result.add(now);
    }
    for (final _Step step in _steps) {
      result = step.finish(result, seed);
    }
    return result;
  }
}

String _editFinds(Json edit) => '${((edit['find'] as List<Json>).first)['block']}';

class _Reader {
  final LandFiles land;
  final Set<String> code = <String>{}, loot = <String>{}, made = <String>{};
  bool asksLand = false, chance = false, plain = true;
  int? ground;
  _Reader(this.land);

  TemplateRules read(Object? list) {
    final List<_Step> steps = <_Step>[for (final Object? each in asList(list)) ?_step(asJson(each) ?? const <String, dynamic>{})];
    return TemplateRules._(steps, code, asksLand, chance, ground, loot, made, _edits(steps));
  }

  List<Json>? _edits(List<_Step> steps) {
    if (!plain) return null;
    final List<Json> edits = <Json>[];
    final Set<String> results = <String>{}, before = <String>{};
    for (final _Step step in steps) {
      if (step is! _Rules) return null;
      final Set<String> own = <String>{};
      for (final _Rule rule in step.rules) {
        // Edits run one after the other, and each would change the work of the last one again.
        if (rule.edit == null || results.contains(rule.finds) || before.contains(rule.finds) || rule.finds == _name(rule.output)) return null;
        own.add(rule.finds!);
        results.add(_name(rule.output));
        edits.add(rule.edit!);
      }
      before.addAll(own);
    }
    return edits;
  }

  bool Function(String block) _blocks(Object? value) {
    final Set<String> names = land.holders('block', value is List ? <Object?>[for (final Object? each in value) blockId(each) ?? each] : blockId(value) ?? value);
    return names.contains;
  }

  _Step? _step(Json json) {
    switch (typeOf(json, 'processor_type')) {
      case 'nop':
        return null;
      case 'rule':
        return _Rules(<_Rule>[for (final Object? rule in asList(json['rules'])) ?_rule(asJson(rule) ?? const <String, dynamic>{})]);
      case 'block_ignore':
        final List<Object?> blocks = asList(json['blocks']);
        if (blocks.isEmpty) return null;
        plain = false;
        return _Gone(_blocks(blocks));
      case 'block_rot':
        plain = false;
        chance = true;
        final Object? some = json['rottable_blocks'];
        return _Gone(some == null ? (_) => true : _blocks(some), numberOf(json['integrity'], 1));
      case 'capped':
        final _Step? inner = _step(asJson(json['delegate']) ?? const <String, dynamic>{});
        plain = false;
        chance = true;
        return inner == null ? null : _Capped(inner, json['limit']);
      case 'gravity':
        ground = wholeOf(json['offset'], 0);
        return null;
      case 'protected_blocks':
        asksLand = true;
        return null;
      case final String type:
        if (type.isNotEmpty) code.add(fullId(type));
        return null;
    }
  }

  /// Null for a rule that never fits here.
  _Rule? _rule(Json json) {
    final Json place = asJson(json['position_predicate']) ?? const <String, dynamic>{};
    final Object? where = json['location_predicate'];
    if (!const <String>{'', 'always_true'}.contains(typeOf(where, 'predicate_type'))) {
      asksLand = true;
      return null;
    }
    final Object? input = json['input_predicate'];
    final _Test? test = _test(asJson(input) ?? const <String, dynamic>{}), stands = _place(place);
    if (test == null || stands == null) return null;
    final String output = stateOf(json['output_state']);
    made.add(_name(output));
    final Json? tile = asJson(json['block_entity_modifier']);
    final bool always = const <String>{'', 'always_true'}.contains(typeOf(place, 'predicate_type'));
    final Json? edit = always && const <String>{'', 'passthrough'}.contains(typeOf(tile)) ? _edit(asJson(input) ?? const <String, dynamic>{}, json['output_state']) : null;
    return _Rule((PlacedBlock block, _Draws draws) => test(block, draws) && stands(block, draws), output, _tile(tile), edit, edit == null ? null : _editFinds(edit));
  }

  Json? _edit(Json input, Object? output) {
    final String type = typeOf(input, 'predicate_type');
    final Object? found = switch (type) {
      'block_match' || 'random_block_match' => _idOf(input['block']),
      'blockstate_match' || 'random_blockstate_match' => stateOf(input['block_state']),
      _ => null,
    };
    if (found == null) return null;
    final Json block = irisBlock(found);
    return <String, dynamic>{
      'find': <Json>[block],
      if (block['data'] != null) 'exact': true,
      'replace': <String, dynamic>{'palette': <Json>[irisBlock(stateOf(output))]},
      if (type.startsWith('random')) 'chance': numberOf(input['probability'], 1).clamp(0, 1),
    };
  }

  Map<String, Nbt>? Function(Map<String, Nbt>?) _tile(Json? json) {
    switch (typeOf(json)) {
      case '' || 'passthrough':
        return (Map<String, Nbt>? tile) => tile;
      case 'clear':
        return (Map<String, Nbt>? tile) => const <String, Nbt>{};
      case 'append_static':
        final Map<String, Nbt> more = switch (nbtOf(json!['data'])?.value) { final Map<String, Nbt> fields => fields, _ => const <String, Nbt>{} };
        return (Map<String, Nbt>? tile) => <String, Nbt>{...?tile, ...more};
      case 'append_loot':
        final String table = fullId('${json!['loot_table']}');
        loot.add(table);
        return (Map<String, Nbt>? tile) => <String, Nbt>{...?tile, 'LootTable': Nbt.text(table)};
      case final String type:
        code.add(fullId(type));
        return (Map<String, Nbt>? tile) => tile;
    }
  }

  _Test? _test(Json json) {
    /// Which states fit is known once each has been seen.
    _Test fits(bool Function(String state) of, [Object? probability]) {
      final Map<String, bool> known = <String, bool>{};
      bool has(String state) => known[state] ??= of(state);
      if (probability == null) return (PlacedBlock block, _Draws draws) => has(block.state);
      chance = true;
      final double limit = numberOf(probability);
      return (PlacedBlock block, _Draws draws) => has(block.state) && draws.next() < limit;
    }

    switch (typeOf(json, 'predicate_type')) {
      case '' || 'always_true':
        return (PlacedBlock block, _Draws draws) => true;
      case 'block_match':
        final String? id = _idOf(json['block']);
        return fits((String state) => _name(state) == id);
      case 'random_block_match':
        final String? id = _idOf(json['block']);
        return fits((String state) => _name(state) == id, json['probability'] ?? 1);
      case final String type when type == 'blockstate_match' || type == 'random_blockstate_match':
        final String wanted = stateOf(json['block_state']), id = _name(wanted);
        final Map<String, String> values = _values(wanted);
        bool same(String state) {
          if (_name(state) != id) return false;
          final Map<String, String> own = _values(state);
          return values.entries.every((MapEntry<String, String> value) => (own[value.key] ?? value.value) == value.value);
        }

        return fits(same, type == 'random_blockstate_match' ? json['probability'] ?? 1 : null);
      case 'tag_match':
        final Set<String> blocks = land.members('block', '${json['tag']}'.replaceFirst('#', '')) ?? const <String>{};
        return fits((String state) => blocks.contains(_name(state)));
      case 'all_of' || 'any_of':
        final bool all = typeOf(json, 'predicate_type') == 'all_of';
        final List<_Test?> parts = <_Test?>[for (final Object? part in asList(json['rules'])) _test(asJson(part) ?? const <String, dynamic>{})];
        if (parts.contains(null)) return null;
        return (PlacedBlock block, _Draws draws) =>
            all ? parts.every((_Test? part) => part!(block, draws)) : parts.any((_Test? part) => part!(block, draws));
      case 'not':
        final _Test? inner = _test(asJson(json['rule']) ?? const <String, dynamic>{});
        return inner == null ? null : (PlacedBlock block, _Draws draws) => !inner(block, draws);
      case final String type:
        code.add(fullId(type));
        return null;
    }
  }

  /// How likely a rule fits by the distance from the first piece.
  _Test? _place(Json json) {
    final String type = typeOf(json, 'predicate_type');
    if (type.isEmpty || type == 'always_true') return (PlacedBlock block, _Draws draws) => true;
    final int Function(PlacedBlock block) distance;
    switch (type) {
      case 'linear_pos':
        distance = (PlacedBlock block) => block.x.abs() + block.y.abs() + block.z.abs();
      case 'axis_aligned_linear_pos':
        distance = switch (json['axis']) {
          'x' => (PlacedBlock block) => block.x.abs(),
          'z' => (PlacedBlock block) => block.z.abs(),
          _ => (PlacedBlock block) => block.y.abs(),
        };
      default:
        code.add(fullId(type));
        return null;
    }
    chance = true;
    final double low = numberOf(json['min_chance'], 0), high = numberOf(json['max_chance'], 0);
    final int near = wholeOf(json['min_dist'], 0), far = wholeOf(json['max_dist'], 0);
    return (PlacedBlock block, _Draws draws) {
      final double share = far == near ? 1 : ((distance(block) - near) / (far - near)).clamp(0, 1).toDouble();
      return draws.next() <= low + (high - low) * share && low + (high - low) * share > 0;
    };
  }
}

/// JSON with the types that the game gives its numbers in a block entity.
Nbt? nbtOf(Object? value) => switch (value) {
  final bool flag => Nbt.byte(flag ? 1 : 0),
  final int number when number == number.toSigned(8) => Nbt.byte(number),
  final int number when number == number.toSigned(16) => Nbt.short(number),
  final int number when number == number.toSigned(32) => Nbt.int32(number),
  final num number when number is int || number == number.roundToDouble() && number.abs() > 1e6 => Nbt.long(BigInt.from(number)),
  final num number => Nbt.double64(number.toDouble()),
  final String text => Nbt.text(text),
  final List<dynamic> list => Nbt.list(<Nbt>[for (final Object? each in list) ?nbtOf(each)]),
  final Json fields => Nbt.compound(<String, Nbt>{
    for (final MapEntry<String, dynamic> field in fields.entries)
      if (nbtOf(field.value) case final Nbt value) field.key: value,
  }),
  _ => null,
};
