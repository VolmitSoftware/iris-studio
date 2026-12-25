/// Sculk that spreads over the rock from a charge, as Minecraft lets it grow.
library;

import 'dart:math' as math;

import 'atlas.dart' show Json;
import 'mod_shape_blocks.dart';
import 'mod_shape_rules.dart';
import 'mod_shape_run.dart';
import 'mod_values.dart';

const String _sculk = 'minecraft:sculk', _vein = 'minecraft:sculk_vein';

final Map<String, ShapeFeature> sculkFeatures = <String, ShapeFeature>{
  'sculk_patch': (ShapeRun run, Json config, int x, int y, int z) {
    if (!_Sculk(run, (x, y, z)).grow(config)) return false;
    // The versions before 26 say here what now stands beside it.
    if (run.unit < numberOf(config['catalyst_chance'], 0) && isFull(run.at(x, y - 1, z))) run.put(x, y, z, 'minecraft:sculk_catalyst');
    for (int left = config['extra_rare_growths'] == null ? 0 : run.roll(config['extra_rare_growths']); left > 0; left--) {
      final int px = x + run.random.nextInt(5) - 2, pz = z + run.random.nextInt(5) - 2;
      if (isAir(run.at(px, y, pz)) && isSturdy(run.at(px, y - 1, pz), 'up')) run.put(px, y, pz, 'minecraft:sculk_shrieker[can_summon=true]');
    }
    return true;
  },
};

class _Charge {
  Spot at;
  int amount, wait = 0, age = 1;
  Set<String>? faces;
  _Charge(this.at, this.amount);
}

class _Sculk {
  static const int _most = 32, _growth = 50, _far = 12;
  static final List<Spot> _around = <Spot>[
    for (int z = -1; z <= 1; z++)
      for (int y = -1; y <= 1; y++)
        for (int x = -1; x <= 1; x++)
          if ((x == 0 || y == 0 || z == 0) && (x, y, z) != (0, 0, 0)) (x, y, z),
  ];
  final ShapeRun run;
  final Spot origin;
  List<_Charge> _charges = <_Charge>[];
  _Sculk(this.run, this.origin);

  String _at(Spot spot) => run.at(spot.$1, spot.$2, spot.$3);
  void _put(Spot spot, String state) => run.put(spot.$1, spot.$2, spot.$3, state);
  static Spot _next(Spot spot, String way) => _moved(spot, directions[way]!);
  static Spot _moved(Spot spot, Spot by) => (spot.$1 + by.$1, spot.$2 + by.$2, spot.$3 + by.$3);
  static bool _isVein(String state) => idOf(state) == _vein;
  static bool _spreads(String state) => _isVein(state) || idOf(state) == _sculk;
  static Set<String> _facesOf(String state) => !_isVein(state)
      ? <String>{}
      : <String>{for (final MapEntry<String, String> each in valuesOf(state).entries) if (each.value == 'true' && directions.containsKey(each.key)) each.key};
  static String _veins(Set<String> faces, {required bool wet}) =>
      stateOf(_vein, <String, String>{for (final String way in directions.keys) way: '${faces.contains(way)}', 'waterlogged': '$wet'});

  bool grow(Json config) {
    final String start = _at(origin);
    if (!_spreads(start) && (!isAir(start) && fluidOf(start) != 'water' || !directions.keys.any((String way) => isFull(_at(_next(origin, way)))))) return false;
    final int spread = wholeOf(config['spread_rounds']), rounds = spread + wholeOf(config['growth_rounds']);
    for (int round = 0; round < rounds; round++) {
      _charges = <_Charge>[];
      for (int i = 0; i < wholeOf(config['charge_count']); i++) {
        for (int left = wholeOf(config['amount_per_charge']); left > 0 && _charges.length < _most; left -= 1000) {
          _charges.add(_Charge(origin, math.min(left, 1000)));
        }
      }
      for (int i = 0; i < wholeOf(config['spread_attempts']) && _charges.isNotEmpty; i++) {
        for (final _Charge charge in _charges) {
          _update(charge, round < spread);
        }
        _charges = <_Charge>[for (final _Charge charge in _charges) if (charge.amount > 0) charge];
      }
    }
    return true;
  }

  void _update(_Charge charge, bool veins) {
    if (charge.wait > 0) {
      charge.wait--;
      return;
    }
    String state = _at(charge.at);
    if (veins && _spreadFrom(charge, state) && idOf(state) != _sculk) state = _at(charge.at);
    final bool plain = !_spreads(state);
    charge.amount = plain ? (charge.age > 0 ? charge.amount : 0) : _isVein(state) ? _useVein(charge, veins) : _useSculk(charge);
    if (charge.amount <= 0) return _leave(charge.at, state);
    final Spot? next = _step(charge.at);
    _leave(charge.at, state);
    if (next == null) {
      charge.amount = 0;
      return;
    }
    charge.at = next;
    final String there = _at(next);
    if (_spreads(there)) charge.faces = _facesOf(there);
    charge.age = plain ? math.max(charge.age - 1, 0) : 1;
    charge.wait = 1;
  }

  bool _spreadFrom(_Charge charge, String state) {
    if (_spreads(state)) return _spreadAll(charge.at, state);
    final Set<String>? faces = charge.faces;
    if (faces == null) return _spreadAll(charge.at, state, here: true);
    if (faces.isEmpty) return _spreadAll(charge.at, state);
    if (!isAir(state) && fluidOf(state) != 'water') return false;
    final Set<String> held = <String>{for (final String way in faces) if (_holds(charge.at, way)) way};
    if (held.isEmpty) return false;
    _put(charge.at, _veins(held, wet: isFluid(state)));
    return true;
  }

  bool _holds(Spot spot, String way) => isSturdy(_at(_next(spot, way)), opposite(way));

  /// Grows veins from every face of [state] to every side. Only on the spot itself with [here].
  bool _spreadAll(Spot spot, String state, {bool here = false}) {
    final Set<String> own = _facesOf(state);
    final bool any = !_isVein(state);
    bool grown = false;
    for (final String face in directions.keys) {
      if (!any && !own.contains(face)) continue;
      for (final String way in directions.keys) {
        if (way == face || way == opposite(face) || !any && own.contains(way)) continue;
        final List<(Spot, String)> places = <(Spot, String)>[
          (spot, way),
          if (!here) (_next(spot, way), face),
          if (!here) (_next(_next(spot, way), face), opposite(way)),
        ];
        for (final (Spot at, String side) in places) {
          if (!_canGrow(spot, at, side)) continue;
          final String there = _at(at);
          _put(at, _veins(<String>{..._facesOf(there), side}, wet: isFluid(there) || valuesOf(there)['waterlogged'] == 'true'));
          grown = true;
          break;
        }
      }
    }
    return grown;
  }

  bool _canGrow(Spot from, Spot at, String side) {
    final String against = idOf(_at(_next(at, side))), there = _at(at);
    if (against == _sculk || against == 'minecraft:sculk_catalyst') return false;
    final int far = (from.$1 - at.$1).abs() + (from.$2 - at.$2).abs() + (from.$3 - at.$3).abs();
    if (far == 2 && isSturdy(_at(_next(from, opposite(side))), side)) return false;
    if (fluidOf(there) == 'lava' || !isReplaceable(there) && !_isVein(there)) return false;
    return !_facesOf(there).contains(side) && _holds(at, side);
  }

  void _leave(Spot spot, String state) {
    if (!_isVein(state)) return;
    final Set<String> left = <String>{for (final String way in _facesOf(state)) if (idOf(_at(_next(spot, way))) != _sculk) way};
    final bool wet = valuesOf(state)['waterlogged'] == 'true';
    _put(spot, left.isEmpty ? (wet ? 'minecraft:water' : air) : _veins(left, wet: wet));
  }

  int _useVein(_Charge charge, bool veins) {
    if (veins) {
      final List<String> ways = directions.keys.toList();
      run.random.shuffle(ways);
      final Set<String> faces = _facesOf(_at(charge.at));
      for (final String way in ways) {
        final Spot into = _next(charge.at, way);
        if (!faces.contains(way) || !run.blocks.among('#minecraft:sculk_replaceable_world_gen', _at(into))) continue;
        _put(into, _sculk);
        _spreadAll(into, _sculk);
        for (final String side in directions.keys) {
          if (side != opposite(way)) _leave(_next(into, side), _at(_next(into, side)));
        }
        return charge.amount - 1;
      }
    }
    return run.random.nextInt(5) == 0 ? charge.amount ~/ 2 : charge.amount;
  }

  int _useSculk(_Charge charge) {
    if (charge.amount == 0 || run.random.nextInt(5) != 0) return charge.amount;
    final Spot at = charge.at;
    final double far = math.sqrt(math.pow(at.$1 - origin.$1, 2) + math.pow(at.$2 - origin.$2, 2) + math.pow(at.$3 - origin.$3, 2));
    if (far >= 1 && _hasRoom(at)) {
      if (run.random.nextInt(_growth) < charge.amount) {
        final Spot above = _next(at, 'up');
        final String wet = 'waterlogged=${isFluid(_at(above))}';
        _put(above, run.random.nextInt(11) == 0 ? 'minecraft:sculk_shrieker[can_summon=true,$wet]' : 'minecraft:sculk_sensor[$wet]');
      }
      return math.max(0, charge.amount - _growth);
    }
    if (run.random.nextInt(10) != 0) return charge.amount;
    return charge.amount - (far < 1 ? 1 : math.max(1, (charge.amount * math.min(1, math.pow(far - 1, 2) / 529) * 0.5).toInt()));
  }

  bool _hasRoom(Spot spot) {
    final String above = _at(_next(spot, 'up'));
    if (!isAir(above) && fluidOf(above) != 'water') return false;
    int growths = 0;
    for (int i = 0; i < 243; i++) {
      final String there = idOf(run.at(spot.$1 + i % 9 - 4, spot.$2 + i ~/ 81, spot.$3 + i ~/ 9 % 9 - 4));
      if ((there == 'minecraft:sculk_sensor' || there == 'minecraft:sculk_shrieker') && ++growths > 2) return false;
    }
    return true;
  }

  Spot? _step(Spot from) {
    final List<Spot> ways = List<Spot>.of(_around);
    run.random.shuffle(ways);
    Spot? found;
    for (final Spot way in ways) {
      final Spot to = _moved(from, way);
      final int dx = to.$1 - origin.$1, dz = to.$3 - origin.$3;
      if (dx * dx + dz * dz > _far * _far) continue;
      final String there = _at(to);
      if (!_spreads(there) || !_free(from, way)) continue;
      found = to;
      if (_facesOf(there).any((String face) => run.blocks.among('#minecraft:sculk_replaceable', _at(_next(to, face))))) break;
    }
    return found;
  }

  bool _free(Spot from, Spot way) {
    final List<String> parts = <String>[
      for (final MapEntry<String, Spot> each in directions.entries)
        if (each.value.$1 * way.$1 + each.value.$2 * way.$2 + each.value.$3 * way.$3 > 0) each.key,
    ];
    return parts.length == 1 || parts.any((String part) => !isSturdy(_at(_next(from, part)), opposite(part)));
  }
}
