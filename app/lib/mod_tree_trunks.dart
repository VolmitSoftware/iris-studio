/// The trunks of Minecraft: where the logs stand and where leaves hang on them.
library;

import 'dart:math' as math;

import 'atlas.dart' show Json;
import 'mod_tree_world.dart';
import 'mod_values.dart';

/// Where a crown sits. [wide] crowns sit on four logs.
typedef Crown = ({Spot at, int more, bool wide});

const Set<String> knownTrunks = <String>{
  'straight', 'forking', 'giant', 'mega_jungle', 'dark_oak', 'fancy', 'bending', 'upwards_branching', 'cherry', 'poplar',
};

/// The name of a trunk placer without its ending.
String trunkName(Object? placer) => typeOf(placer).replaceFirst(RegExp(r'_trunk_placer$'), '');

class TreeTrunk {
  final TreeWorld world;
  final Json placer;
  final Object? wood, below;

  /// The logs in the order in which they came, with the block below the trunk.
  final Set<Spot> logs;
  TreeTrunk(this.world, this.placer, {required this.wood, required this.below, required this.logs});

  Dice get _dice => world.dice;

  /// The height of a tree. The game takes one block after the other for it.
  int height() =>
      wholeOf(placer['base_height']) + _dice.nextInt(wholeOf(placer['height_rand_a'], 0) + 1) + _dice.nextInt(wholeOf(placer['height_rand_b'], 0) + 1);

  List<Crown> grow(int height, Spot origin) => switch (trunkName(placer)) {
    'straight' => _straight(height, origin),
    'forking' => _forking(height, origin),
    'giant' => _giant(height, origin),
    'mega_jungle' => _megaJungle(height, origin),
    'dark_oak' => _darkOak(height, origin),
    'fancy' => _fancy(height, origin),
    'bending' => _bending(height, origin),
    'upwards_branching' => _upwards(height, origin),
    'cherry' => _cherry(height, origin),
    'poplar' => _poplar(height, origin),
    final String type => throw Refusal(unknownTrunk(type)),
  };

  bool _valid(Spot at) => world.isFree(at) || placer.containsKey('can_grow_through') && world.holds(placer['can_grow_through'], at);

  bool _log(Spot at, [String? axis]) {
    if (!_valid(at)) return false;
    final String state = world.state(wood, at);
    logs.add(at);
    world.blocks[at] = axis == null ? state : lying(state, axis);
    return true;
  }

  void _soil(Spot at) {
    final String? state = world.some(below, at);
    if (state == null) return;
    logs.add(at);
    world.blocks[at] = state;
  }

  void _soils(Spot origin) {
    for (final Spot at in <Spot>[origin, origin.by(1, 0, 0), origin.by(0, 0, 1), origin.by(1, 0, 1)]) {
      _soil(at.by(0, -1, 0));
    }
  }

  int _roll(String key) => rollOf(placer[key], _dice);

  List<Crown> _straight(int height, Spot origin) {
    final int wide = placer.containsKey('trunk_width') ? _roll('trunk_width') : 1;
    final int low = -((wide - 1) ~/ 2), high = wide ~/ 2;
    for (int z = low; z <= high; z++) {
      for (int x = low; x <= high; x++) {
        _soil(origin.by(x, -1, z));
      }
    }
    for (int y = 0; y < height; y++) {
      for (int z = low; z <= high; z++) {
        for (int x = low; x <= high; x++) {
          _log(origin.by(x, y, z));
        }
      }
    }
    return <Crown>[(at: origin.by(low, height, low), more: 0, wide: wide == 2)];
  }

  List<Crown> _forking(int height, Spot origin) {
    _soil(origin.by(0, -1, 0));
    final List<Crown> crowns = <Crown>[];
    final Way lean = _dice.pick(Way.around);
    final int bend = height - _dice.nextInt(4) - 1;
    int steps = 3 - _dice.nextInt(3);
    Spot at = origin;
    int? end;
    for (int y = 0; y < height; y++) {
      if (y >= bend && steps-- > 0) at = at.to(lean);
      if (_log(at.by(0, y, 0))) end = y + 1;
    }
    if (end != null) crowns.add((at: at.by(0, end, 0), more: 1, wide: false));
    final Way branch = _dice.pick(Way.around);
    if (branch == lean) return crowns;
    final int from = bend - _dice.nextInt(2) - 1;
    at = origin;
    end = null;
    for (int left = 1 + _dice.nextInt(3), y = from; y < height && left > 0; left--, y++) {
      if (y < 1) continue;
      at = at.to(branch);
      if (_log(at.by(0, y, 0))) end = y + 1;
    }
    if (end != null) crowns.add((at: at.by(0, end, 0), more: 0, wide: false));
    return crowns;
  }

  List<Crown> _giant(int height, Spot origin) {
    void log(Spot at) {
      if (_valid(at) || world.isLog(at)) _log(at);
    }

    _soils(origin);
    for (int y = 0; y < height; y++) {
      log(origin.by(0, y, 0));
      if (y == height - 1) continue;
      log(origin.by(1, y, 0));
      log(origin.by(1, y, 1));
      log(origin.by(0, y, 1));
    }
    return <Crown>[(at: origin.by(0, height, 0), more: 0, wide: true)];
  }

  List<Crown> _megaJungle(int height, Spot origin) {
    final List<Crown> crowns = _giant(height, origin);
    for (int up = height - 2 - _dice.nextInt(4); up > height ~/ 2; up -= 2 + _dice.nextInt(4)) {
      final double angle = narrow(_dice.nextFloat() * narrow(math.pi * 2));
      int x = 0, z = 0;
      for (int step = 0; step < 5; step++) {
        x = narrow(1.5 + narrow(_cos(angle) * step)).truncate();
        z = narrow(1.5 + narrow(_sin(angle) * step)).truncate();
        _log(origin.by(x, up - 3 + step ~/ 2, z));
      }
      crowns.add((at: origin.by(x, up, z), more: -2, wide: false));
    }
    return crowns;
  }

  /// Minecraft looks its waves up in a table.
  static double _sin(double angle) => _wave((angle * 10430.378350470453 + .5).floor() % 65536);
  static double _cos(double angle) => _wave((angle * 10430.378350470453 + 16384.5).floor() % 65536);
  static double _wave(int at) => at % 32768 == 0 ? 0 : narrow(math.sin(at / 10430.378350470453));

  List<Crown> _darkOak(int height, Spot origin) {
    _soils(origin);
    final List<Crown> crowns = <Crown>[];
    final Way lean = _dice.pick(Way.around);
    final int bend = height - _dice.nextInt(4), top = height - 1;
    int steps = 2 - _dice.nextInt(3);
    Spot at = origin;
    for (int y = 0; y < height; y++) {
      if (y >= bend && steps-- > 0) at = at.to(lean);
      final Spot here = at.by(0, y, 0);
      if (!world.isAir(here) && !world.at(here).contains('leaves')) continue;
      _log(here);
      _log(here.by(1, 0, 0));
      _log(here.by(0, 0, 1));
      _log(here.by(1, 0, 1));
    }
    crowns.add((at: at.by(0, top, 0), more: 0, wide: true));
    for (int x = -1; x <= 2; x++) {
      for (int z = -1; z <= 2; z++) {
        if (x >= 0 && x <= 1 && z >= 0 && z <= 1 || _dice.nextInt(3) > 0) continue;
        final int length = _dice.nextInt(3) + 2;
        for (int down = 0; down < length; down++) {
          _log(origin.by(x, top - down - 1, z));
        }
        crowns.add((at: origin.by(x, top, z), more: 0, wide: false));
      }
    }
    return crowns;
  }

  List<Crown> _fancy(int height, Spot origin) {
    final int whole = height + 2, trunk = (whole * 0.618).floor();
    _soil(origin.by(0, -1, 0));
    final int clusters = math.min(1, (1.382 + math.pow(whole / 13, 2)).floor());
    int up = whole - 5;
    final List<(Spot, int)> ends = <(Spot, int)>[(origin.by(0, up, 0), trunk)];
    for (; up >= 0; up--) {
      final double shape = _shape(whole, up);
      if (shape < 0) continue;
      for (int i = 0; i < clusters; i++) {
        final double radius = shape * (_dice.nextFloat() + .328), angle = _dice.nextFloat() * 2 * math.pi;
        final Spot from = origin.by((radius * math.sin(angle) + .5).floor(), up - 1, (radius * math.cos(angle) + .5).floor());
        if (!_limb(from, from.by(0, 5, 0), place: false)) continue;
        final int dx = origin.x - from.x, dz = origin.z - from.z;
        final double low = from.y - origin.y - math.sqrt(dx * dx + dz * dz) * .381;
        final int base = low > trunk ? trunk : low.floor();
        if (_limb(origin.by(0, base, 0), from, place: false)) ends.add((from, base));
      }
    }
    _limb(origin, origin.by(0, trunk, 0), place: true);
    bool kept(int base) => base >= whole * .2;
    for (final (Spot end, int base) in ends) {
      final Spot from = origin.by(0, base, 0);
      if (from != end && kept(base)) _limb(from, end, place: true);
    }
    return <Crown>[
      for (final (Spot end, int base) in ends)
        if (kept(base)) (at: end, more: 0, wide: false),
    ];
  }

  static double _shape(int height, int y) {
    if (y < narrow(height * narrow(.3))) return -1;
    final double radius = height / 2, beside = radius - y;
    if (beside == 0) return narrow(radius * .5);
    if (beside.abs() >= radius) return 0;
    return narrow(narrow(math.sqrt(radius * radius - beside * beside)) * .5);
  }

  bool _limb(Spot from, Spot to, {required bool place}) {
    if (!place && from == to) return true;
    final int x = to.x - from.x, y = to.y - from.y, z = to.z - from.z, steps = math.max(x.abs(), math.max(y.abs(), z.abs()));
    int part(int step, int length) => narrow(.5 + narrow(step * narrow(length / steps))).floor();
    for (int step = 0; step <= steps; step++) {
      // No step at all is not a number in Java, which it takes for 0.
      final int dx = steps == 0 ? 0 : part(step, x), dy = steps == 0 ? 0 : part(step, y), dz = steps == 0 ? 0 : part(step, z);
      final Spot at = from.by(dx, dy, dz);
      if (place) {
        final int most = math.max(dx.abs(), dz.abs());
        _log(at, most == 0 ? 'y' : dx.abs() == most ? 'x' : 'z');
      } else if (!_valid(at) && !world.isLog(at)) {
        return false;
      }
    }
    return true;
  }

  List<Crown> _bending(int height, Spot origin) {
    final Way way = _dice.pick(Way.around);
    final int top = height - 1, leaves = wholeOf(placer['min_height_for_leaves'], 1);
    final List<Crown> crowns = <Crown>[];
    Spot at = origin;
    _soil(at.by(0, -1, 0));
    for (int y = 0; y <= top; y++) {
      if (y + 1 >= top + _dice.nextInt(2)) at = at.to(way);
      _log(at);
      if (y >= leaves) crowns.add((at: at, more: 0, wide: false));
      at = at.by(0, 1, 0);
    }
    final int length = _roll('bend_length');
    for (int step = 0; step <= length; step++) {
      _log(at);
      crowns.add((at: at, more: 0, wide: false));
      at = at.to(way);
    }
    return crowns;
  }

  List<Crown> _upwards(int height, Spot origin) {
    final List<Crown> crowns = <Crown>[];
    final double chance = numberOf(placer['place_branch_per_log_probability']);
    for (int y = 0; y < height; y++) {
      final Spot at = origin.by(0, y, 0);
      if (_log(at) && y < height - 1 && _dice.nextFloat() < chance) {
        final Way way = _dice.pick(Way.around);
        final int length = _roll('extra_branch_length');
        final int from = math.max(0, length - _roll('extra_branch_length') - 1);
        _branch(at, way, from, _roll('extra_branch_steps'), height, crowns);
      }
      if (y == height - 1) crowns.add((at: at.by(0, 1, 0), more: 0, wide: false));
    }
    return crowns;
  }

  void _branch(Spot trunk, Way way, int from, int steps, int height, List<Crown> crowns) {
    int end = from;
    Spot at = trunk;
    for (int up = from; up < height && steps > 0; up++, steps--) {
      if (up < 1) continue;
      at = at.to(way);
      final Spot log = at.by(0, up, 0);
      end = _log(log) ? up + 1 : up;
      crowns.add((at: log, more: 0, wide: false));
    }
    if (end <= 1) return;
    crowns
      ..add((at: at.by(0, end, 0), more: 0, wide: false))
      ..add((at: at.by(0, end - 2, 0), more: 0, wide: false));
  }

  List<Crown> _cherry(int height, Spot origin) {
    _soil(origin.by(0, -1, 0));
    final Object? starts = placer['branch_start_offset_from_top'];
    final Spread range = spreadOf(starts is Json && !starts.containsKey('type') ? <String, dynamic>{...starts, 'type': 'uniform'} : starts);
    if (range.most <= range.least) throw const Refusal('A range in its description is empty');
    final int first = math.max(0, height - 1 + range.least + _dice.nextInt(range.most - range.least + 1));
    int second = math.max(0, height - 1 + range.least + _dice.nextInt(range.most - range.least));
    if (second >= first) second++;
    final int branches = _roll('branch_count');
    final int trunk = branches == 3 ? height : branches >= 2 ? math.max(first, second) + 1 : first + 1;
    for (int y = 0; y < trunk; y++) {
      _log(origin.by(0, y, 0));
    }
    final List<Crown> crowns = <Crown>[if (branches == 3) (at: origin.by(0, trunk, 0), more: 0, wide: false)];
    final Way way = _dice.pick(Way.around);
    crowns.add(_arm(height, origin, way, first, first < trunk - 1));
    if (branches >= 2) crowns.add(_arm(height, origin, way.opposite, second, second < trunk - 1));
    return crowns;
  }

  Crown _arm(int height, Spot origin, Way way, int from, bool past) {
    final int top = height - 1 + _roll('branch_end_offset_from_top');
    final bool longer = past || top < from;
    final Spot end = origin.to(way, _roll('branch_horizontal_length') + (longer ? 1 : 0)).by(0, top, 0);
    Spot at = origin.by(0, from, 0);
    for (int i = 0; i < (longer ? 2 : 1); i++) {
      _log(at = at.to(way), way.axis);
    }
    final Way upright = end.y > at.y ? Way.up : Way.down;
    while (true) {
      final int left = at.distance(end);
      if (left == 0) return (at: end.by(0, 1, 0), more: 0, wide: false);
      final bool climbs = _dice.nextFloat() < narrow((end.y - at.y).abs() / left);
      at = at.to(climbs ? upright : way);
      _log(at, climbs ? null : way.axis);
    }
  }

  List<Crown> _poplar(int height, Spot origin) {
    _soil(origin.by(0, -1, 0));
    final int branches = height - _roll('trunk_height_above_branches');
    for (int y = 0; y < height; y++) {
      final Spot at = origin.by(0, y, 0);
      _log(at);
      final List<Way> ways = _dice.shuffled(Way.values).where((Way each) => each.y == 0).toList();
      if (y != branches - 1) continue;
      for (final Way way in ways.take(_roll('branch_amount')).toList()) {
        _log(at.to(way), way.axis);
      }
    }
    return <Crown>[(at: origin.by(0, branches, 0), more: 0, wide: false)];
  }
}

String unknownTrunk(String type) => unknownPart('trunk', type);
