/// How a dimension gives its biomes to the climates.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'atlas.dart' show Json;
import 'land_files.dart';
import 'mod_climate_end.dart';
import 'mod_ground_land.dart';
import 'mod_json.dart';

const List<String> _parameters = <String>['temperature', 'humidity', 'continentalness', 'erosion', 'depth', 'weirdness'];

/// Which biome a climate gets in a [part] of a dimension.
abstract class ClimateLayout {
  final double part;
  const ClimateLayout(this.part);

  /// How many places tell the shares.
  int get places => 6000;

  /// The biomes that only lie below the ground.
  Set<String> get caves => const <String>{};
  String at(Float64List climate);
}

/// The boxes of a list of biomes. TerraBlender has several such lists in one dimension.
class BoxLayout extends ClimateLayout {
  static const int _depth = 4, _leaf = 6;

  /// Stands where a region leaves the place to the list of the dimension, which is [below].
  static const String deferred = 'terrablender:deferred_placeholder';
  final BoxLayout? below;
  final List<String> biomes = <String>[];
  late final Float64List _low, _high, _offset;

  /// The boxes in the order of the tree, and the tree: halves of halves of them, each with the box around it.
  late final List<int> _order;
  final List<_Half> _halves = <_Half>[];

  BoxLayout(super.part, List<Object?> entries, {this.below}) {
    final List<Json> boxes = <Json>[
      for (final Object? entry in entries)
        if (asJson(entry) case final Json box when box['biome'] is String && asJson(box['parameters']) != null) box,
    ];
    _low = Float64List(boxes.length * 6);
    _high = Float64List(boxes.length * 6);
    _offset = Float64List(boxes.length);
    for (int i = 0; i < boxes.length; i++) {
      biomes.add(fullId(boxes[i]['biome'] as String));
      final Json parameters = asJson(boxes[i]['parameters'])!;
      for (int p = 0; p < 6; p++) {
        final Object? value = parameters[_parameters[p]];
        final Json? named = asJson(value);
        _low[i * 6 + p] = asNumber(named?['min'] ?? asList(value).firstOrNull) ?? 0;
        _high[i * 6 + p] = asNumber(named?['max'] ?? asList(value).lastOrNull) ?? 0;
      }
      _offset[i] = math.pow(asNumber(parameters['offset']) ?? 0, 2).toDouble();
    }
    _order = List<int>.generate(boxes.length, (int i) => i);
    if (boxes.isNotEmpty) _halve(0, boxes.length);
  }

  int _halve(int from, int to) {
    final Float64List low = Float64List(6)..fillRange(0, 6, double.infinity);
    final Float64List high = Float64List(6)..fillRange(0, 6, double.negativeInfinity);
    int widest = 0;
    double wide = -1;
    for (int p = 0; p < 6; p++) {
      double least = double.infinity, most = double.negativeInfinity;
      for (int i = from; i < to; i++) {
        final int at = _order[i] * 6 + p;
        low[p] = math.min(low[p], _low[at]);
        high[p] = math.max(high[p], _high[at]);
        final double middle = _low[at] + _high[at];
        least = math.min(least, middle);
        most = math.max(most, middle);
      }
      if (most - least > wide) {
        wide = most - least;
        widest = p;
      }
    }
    final int index = _halves.length;
    final _Half half = _Half(low, high, from, to);
    _halves.add(half);
    if (to - from <= _leaf) return index;
    double middle(int box) => _low[box * 6 + widest] + _high[box * 6 + widest];
    _order.setRange(
      from,
      to,
      _order.sublist(from, to)..sort((int a, int b) => switch (middle(a).compareTo(middle(b))) {
        0 => a - b,
        final int by => by,
      }),
    );
    half.one = _halve(from, (from + to) ~/ 2);
    half.two = _halve((from + to) ~/ 2, to);
    return index;
  }

  static double _far(Float64List low, Float64List high, int from, Float64List at) {
    double sum = 0;
    for (int p = 0, i = from; p < 6; p++, i++) {
      final double value = at[p], out = value > high[i] ? value - high[i] : value < low[i] ? low[i] - value : 0;
      sum += out * out;
    }
    return sum;
  }

  int _best = 0;
  double _least = 0;

  /// The biome whose box lies nearest to a climate.
  @override
  String at(Float64List climate) {
    // Neighbours often lie in the same box, so the last one comes first.
    _least = _offset[_best] + _far(_low, _high, _best * 6, climate);
    if (_least > 0) _search(_halves.first, climate);
    return biomes[_best] == deferred ? below?.at(climate) ?? deferred : biomes[_best];
  }

  void _search(_Half half, Float64List climate) {
    if (half.one < 0) {
      for (int i = half.from; i < half.to; i++) {
        final int box = _order[i];
        final double far = _offset[box] + _far(_low, _high, box * 6, climate);
        if (far >= _least) continue;
        _least = far;
        _best = box;
      }
      return;
    }
    final _Half one = _halves[half.one], two = _halves[half.two];
    final double toOne = _far(one.low, one.high, 0, climate), toTwo = _far(two.low, two.high, 0, climate);
    final bool swap = toTwo < toOne;
    if ((swap ? toTwo : toOne) < _least) _search(swap ? two : one, climate);
    if ((swap ? toOne : toTwo) < _least) _search(swap ? one : two, climate);
  }

  @override
  late final Set<String> caves = () {
    final Set<String> above = <String>{
      for (int i = 0; i < biomes.length; i++)
        if (_low[i * 6 + _depth] <= .05) biomes[i],
    };
    return biomes.toSet().difference(above);
  }();
}

class _Half {
  final Float64List low, high;
  final int from, to;
  int one = -1, two = -1;
  _Half(this.low, this.high, this.from, this.to);
}

/// The layouts of a dimension with a list of biomes, and of the End. Every other [source] has none.
List<ClimateLayout> layoutsOf(LandFiles files, String dimension, Json source) {
  final Json? placed = placementOf(files, dimension);
  if (source['type'] == 'minecraft:the_end') return <ClimateLayout>[EndLayout(asList(placed?['end']))];
  final Json? listed = switch (source['preset']) {
    final String preset => files.entry('multi_noise_biome_source_parameter_list', fullId(preset)),
    _ => source,
  };
  final List<Object?> own = asList(listed?['biomes']);
  final List<Json> regions = asList(asJson(placed?['regions'])?['list']).whereType<Json>().toList();
  double weight(Json region) => math.max(0, asNumber(region['weight']) ?? 1);
  final double all = regions.fold(0, (double sum, Json region) => sum + weight(region));
  final BoxLayout whole = BoxLayout(1, own);
  final BoxLayout? below = whole.biomes.isEmpty ? null : whole;
  return <BoxLayout>[
    if (all <= 0) whole else for (final Json region in regions) BoxLayout(weight(region) / all, asList(region['biomes'] ?? own), below: below),
  ].where((BoxLayout layout) => layout.biomes.isNotEmpty && layout.part > 0).toList();
}
