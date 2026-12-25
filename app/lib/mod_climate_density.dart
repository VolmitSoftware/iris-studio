/// The functions with which a dimension of Minecraft turns noises into climate and height.
library;

import 'dart:math' as math;

import 'atlas.dart' show Json;
import 'land_files.dart';
import 'mod_climate_end.dart';
import 'mod_ground_noise.dart';
import 'mod_json.dart';
import 'mod_values.dart';

/// A place in the world, by the values that the noises have there.
class DensityPlace {
  double x = 0, y = 0, z = 0;

  /// One value for every noise of the [DensityReader].
  final List<double> noises = <double>[];

  /// Counts the places, so that a function knows when its value is old.
  int stamp = 0;
}

typedef Density = double Function(DensityPlace place);

class DensityReader {
  static const int _maxNodes = 20000;
  final LandFiles files;

  /// Each noise at each of its scales.
  final List<({GameNoise noise, double scale})> noises = <({GameNoise noise, double scale})>[];
  final Map<String, int> _slots = <String, int>{};
  final Map<String, Density> _named = <String, Density>{};
  final Set<String> _open = <String>{};
  int _nodes = 0;
  DensityReader(this.files);

  static double _fixed(double value, double low, double high) => math.min(high, math.max(low, value));

  /// Throws a [Refusal] for a function that nothing is known about.
  Density read(Object? value) {
    if (++_nodes > _maxNodes) throw const Refusal('Its climate has too many functions');
    if (value is num) {
      final double constant = value.toDouble();
      return (DensityPlace _) => constant;
    }
    if (value is String) return _reference(fullId(value));
    final Json? json = asJson(value);
    if (json == null) throw const Refusal('Its climate is damaged');
    Density one() => read(json['input'] ?? json['argument']);
    (Density, Density) two() => (read(json['left'] ?? json['argument1']), read(json['right'] ?? json['argument2']));
    switch (typeOf(json)) {
      case 'constant':
        return read(asNumber(json['argument'] ?? json['value']) ?? 0);
      case 'cache' || 'flat_cache' || 'cache_2d' || 'cache_once' || 'cache_all_in_cell' || 'interpolated' || 'blend_density':
        return one();
      case 'slice':
        final Density a = one();
        if (json['axis'] != 'y') return a;
        final double y = numberOf(json['coordinate']);
        return (DensityPlace at) {
          final double before = at.y;
          at.y = y;
          final double value = a(at);
          at.y = before;
          return value;
        };
      case 'blend_alpha':
        return (DensityPlace _) => 1;
      case 'blend_offset':
        return (DensityPlace _) => 0;
      case 'add':
        final (Density a, Density b) = two();
        return (DensityPlace at) => a(at) + b(at);
      case 'sub':
        final (Density a, Density b) = two();
        return (DensityPlace at) => a(at) - b(at);
      case 'mul':
        final (Density a, Density b) = two();
        return (DensityPlace at) => a(at) * b(at);
      case 'min':
        final (Density a, Density b) = two();
        return (DensityPlace at) => math.min(a(at), b(at));
      case 'max':
        final (Density a, Density b) = two();
        return (DensityPlace at) => math.max(a(at), b(at));
      case 'abs':
        final Density a = one();
        return (DensityPlace at) => a(at).abs();
      case 'square':
        final Density a = one();
        return (DensityPlace at) => math.pow(a(at), 2).toDouble();
      case 'cube':
        final Density a = one();
        return (DensityPlace at) => math.pow(a(at), 3).toDouble();
      case 'clamp':
        final Density a = one();
        final double low = numberOf(json['min']), high = numberOf(json['max']);
        return (DensityPlace at) => _fixed(a(at), low, high);
      case 'lerp':
        final Density alpha = read(json['alpha']), a = read(json['first']), b = read(json['second']);
        return (DensityPlace at) {
          final double part = alpha(at), from = a(at);
          return from + (b(at) - from) * part;
        };
      case 'range_choice':
        final Density input = one(), inside = read(json['when_in_range']), outside = read(json['when_out_of_range']);
        final double low = numberOf(json['min_inclusive']), high = numberOf(json['max_exclusive']);
        return (DensityPlace at) {
          final double value = input(at);
          return value >= low && value < high ? inside(at) : outside(at);
        };
      case 'gradient':
        return _gradient('${json['axis']}', numberOf(json['from_coordinate']), numberOf(json['to_coordinate']), json);
      case 'y_clamped_gradient':
        return _gradient('y', numberOf(json['from_y']), numberOf(json['to_y']), json);
      case 'distance_to_point':
        final List<Object?> point = asList(json['point']);
        final double x = asNumber(point.firstOrNull) ?? 0, z = asNumber(point.lastOrNull) ?? 0;
        return (DensityPlace at) => math.sqrt(math.pow(at.x - x, 2) + math.pow(at.z - z, 2));
      case 'noise' || 'shifted_noise':
        return _noise(json);
      case 'spline':
        return _spline(json['spline']);
      case 'end_islands' || 'end_outer_islands':
        final EndIslands islands = EndIslands();
        return (DensityPlace at) => islands.at(at.x, at.z);
      case final String type:
        throw Refusal('Its climate has the unknown function $type');
    }
  }

  Density _reference(String key) {
    if (_named[key] case final Density known) return known;
    if (key == 'minecraft:y') return (DensityPlace at) => at.y;
    final Json? file = files.entry('density_function', key);
    if (file == null) throw Refusal('The function $key of its climate is missing');
    if (!_open.add(key)) throw const Refusal('Its climate refers to itself');
    final Density function = read(file);
    _open.remove(key);
    int stamp = -1;
    double y = 0, value = 0;
    return _named[key] = (DensityPlace at) {
      if (stamp != at.stamp || y != at.y) {
        value = function(at);
        stamp = at.stamp;
        y = at.y;
      }
      return value;
    };
  }

  static Density _gradient(String axis, double from, double to, Json json) {
    final double low = numberOf(json['from_value']), high = numberOf(json['to_value']);
    if (from == to) return (DensityPlace _) => low;
    return (DensityPlace at) {
      final double value = switch (axis) {
        'x' => at.x,
        'z' => at.z,
        _ => at.y,
      };
      return low + (high - low) * _fixed((value - from) / (to - from), 0, 1);
    };
  }

  Density _noise(Json json) {
    final Object? source = json['noise'];
    final GameNoise? noise = GameNoise.read(source is String ? files.entry('noise', fullId(source)) : asJson(source));
    if (noise == null) throw Refusal('The noise $source of its climate is missing');
    final double scale = asNumber(json['xz_scale']) ?? 1;
    final int slot = _slots.putIfAbsent('$source $scale ${json['y_scale']}', () {
      noises.add((noise: noise, scale: scale));
      return noises.length - 1;
    });
    return (DensityPlace at) => at.noises[slot];
  }

  /// A curve through points, whose values can be curves again.
  Density _spline(Object? value) {
    final Json? json = asJson(value);
    if (json == null) return read(value);
    final Density input = read(json['coordinate']);
    final List<Json> points = asList(json['points']).whereType<Json>().toList();
    if (points.isEmpty) throw const Refusal('Its climate is damaged');
    final List<double> places = <double>[for (final Json point in points) numberOf(point['location'])];
    final List<double> slopes = <double>[for (final Json point in points) numberOf(point['derivative'], 0)];
    final List<Density> values = <Density>[for (final Json point in points) _spline(point['value'])];
    final int last = places.length - 1;
    return (DensityPlace at) {
      final double x = input(at);
      int i = last;
      while (i >= 0 && places[i] > x) {
        i--;
      }
      if (i < 0) return values[0](at) + slopes[0] * (x - places[0]);
      if (i == last) return values[last](at) + slopes[last] * (x - places[last]);
      final double wide = places[i + 1] - places[i], t = (x - places[i]) / wide, from = values[i](at), to = values[i + 1](at);
      final double a = slopes[i] * wide - (to - from), b = to - from - slopes[i + 1] * wide;
      return from + (to - from) * t + t * (1 - t) * (a + (b - a) * t);
    };
  }
}
