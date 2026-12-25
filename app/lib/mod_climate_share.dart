/// Measures how much land each biome of a dimension takes, and which biomes lie beside it.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'atlas.dart' show Json;
import 'land_files.dart';
import 'mod_climate.dart';
import 'mod_climate_density.dart';
import 'mod_climate_layout.dart';
import 'mod_ground_land.dart';
import 'mod_ground_noise.dart';
import 'mod_json.dart';
import 'mod_values.dart';

/// The climate of every biome whose dimension lists it with its parameters. [tags] are those of biomes that the files
/// do not tell. It takes a while.
Map<String, ModClimate> climatesOf(LandFiles files, {Map<String, Iterable<String>> tags = const <String, Iterable<String>>{}}) {
  final Map<String, ModClimate> found = <String, ModClimate>{};
  final Map<String, Json> dimensions = dimensionsOf(files);
  for (final MapEntry<String, Json>(:String key, value: Json dimension) in dimensions.entries) {
    final Json generator = asJson(dimension['generator']) ?? const <String, dynamic>{};
    final List<ClimateLayout> layouts = layoutsOf(files, key, asJson(generator['biome_source']) ?? const <String, dynamic>{});
    if (layouts.isEmpty) continue;
    final Json? settings = settingsOf(files, key, generator);
    if (settings == null) continue;
    try {
      _Survey(files, settings, layouts, tags).measure().forEach((String biome, ModClimate climate) => found.putIfAbsent(biome, () => climate));
    } on Refusal {
      // The climate comes from functions that nobody can read here, so its biomes have none.
      continue;
    }
  }
  return found;
}

class _Survey {
  static const int _depth = 4;

  /// The places in caves, and how far a neighbour lies from each.
  static const int _below = 3000;
  static const double _step = 48, _world = 1e6;

  /// The blocks over a cave.
  static const double _roof = 12;

  /// The depth falls by a small part of this for each block. Where it falls at once, there is no ground.
  static const double _jump = .5;

  /// Water that is deeper than this is a sea. A river and a swamp only differ by their names.
  static const double _wade = 9;
  final List<ClimateLayout> layouts;
  final HeightLimits limits;
  final DensityReader _reader;
  final List<Density> _climate;
  final LandFiles files;
  final Map<String, Set<String>> _tags = <String, Set<String>>{};
  final Rolls _rolls = Rolls(11);
  final DensityPlace _here = DensityPlace(), _there = DensityPlace();
  int _places = 0;
  final Float64List _values = Float64List(6);

  /// The height of the ground at the place of [_values], or null where the climate does not tell.
  double? _ground;

  _Survey(LandFiles files, Json settings, List<ClimateLayout> layouts, Map<String, Iterable<String>> tags)
      : this._(files, settings, layouts, tags, DensityReader(files), asJson(settings['noise_router']) ?? const <String, dynamic>{});

  _Survey._(this.files, Json settings, this.layouts, Map<String, Iterable<String>> tags, this._reader, Json router)
      : limits = limitsOf(settings),
        _climate = <Density>[
          for (final String key in const <String>['temperature', 'vegetation', 'continents', 'erosion', 'depth', 'ridges']) _reader.read(router[key] ?? 0),
        ] {
    tags.forEach((String biome, Iterable<String> named) => _tags[biome] = <String>{for (final String tag in named) tag.replaceFirst('#', '')});
    for (final String tag in files.tags('biome')) {
      for (final String biome in files.members('biome', tag) ?? const <String>{}) {
        (_tags[biome] ??= <String>{}).add(tag);
      }
    }
  }

  /// Goes to another place, with a second one [_step] away.
  void _move() {
    for (final DensityPlace place in <DensityPlace>[_here, _there]) {
      place
        ..stamp = ++_places
        ..noises.clear();
    }
    final double turn = _rolls.next() * 2 * math.pi;
    _here
      ..x = (_rolls.next() - .5) * 2 * _world
      ..z = (_rolls.next() - .5) * 2 * _world;
    _there
      ..x = _here.x + _step * math.cos(turn)
      ..z = _here.z + _step * math.sin(turn);
    for (final (GameNoise noise, double alike) in _alike) {
      final double value = noise.at(_rolls.next());
      _here.noises.add(value);
      _there.noises.add(alike * value + math.sqrt(1 - alike * alike) * noise.at(_rolls.next()));
    }
  }

  late final List<(GameNoise, double)> _alike = <(GameNoise, double)>[
    for (final ({GameNoise noise, double scale}) each in _reader.noises) (each.noise, math.max(0, each.noise.alike(_step * each.scale))),
  ];

  /// Fills [_values] with the climate on the ground of [place].
  void _sample(DensityPlace place) {
    final Density depth = _climate[_depth];
    double low = limits.bottom.toDouble(), high = low + limits.height;
    double at(double y) {
      place.y = y;
      return depth(place);
    }

    double below = at(low), above = at(high);
    _ground = null;
    if (below > 0 && above < 0) {
      for (int i = 0; i < 10; i++) {
        final double middle = (low + high) / 2, value = at(middle);
        if (value > 0) {
          low = middle;
          below = value;
        } else {
          high = middle;
          above = value;
        }
      }
      if (below - above < _jump) _ground = low;
    }
    _look(place, _ground ?? limits.bottom + limits.height / 2);
  }

  void _look(DensityPlace place, double y) {
    place.y = y;
    for (int p = 0; p < 6; p++) {
      _values[p] = _climate[p](place);
    }
  }

  Map<String, ModClimate> measure() {
    final Map<String, _Count> counts = <String, _Count>{};
    _Count count(String biome) => counts[biome] ??= _Count();
    int grounds = 0, all = 0;
    for (final ClimateLayout layout in layouts) {
      final double each = layout.part / layout.places;
      all += layout.places;
      for (int i = 0; i < layout.places; i++) {
        _move();
        final (String here, String there) = (_stand(_here, layout, count, each / 2), _stand(_there, layout, count, each / 2));
        if (_ground != null) grounds++;
        if (here == there) continue;
        count(here).meet(there, each);
        count(there).meet(here, each);
      }
    }
    // Some dimensions have a noise in place of the depth. Then nothing lies below the ground.
    final Set<String> caves = <String>{
      if (grounds > all / 2)
        for (final ClimateLayout layout in layouts) ...layout.caves,
    };
    if (caves.isNotEmpty) {
      for (final ClimateLayout layout in layouts) {
        _dig(layout, count);
      }
    }
    final Map<String, GroundPlace> places = <String, GroundPlace>{
      for (final MapEntry<String, _Count>(key: String biome, value: _Count each) in counts.entries)
        if (each.share > 0 && biome != BoxLayout.deferred) biome: _placeOf(biome, each, caves),
    };
    return <String, ModClimate>{
      for (final MapEntry<String, GroundPlace>(key: String biome, value: GroundPlace place) in places.entries)
        biome: _climateOf(counts, places, biome, place),
    };
  }

  static ModClimate _climateOf(Map<String, _Count> counts, Map<String, GroundPlace> places, String biome, GroundPlace place) {
    final _Count count = counts[biome]!;
    // The land beside a shore or a river tells where it is, and not the next shore.
    final bool edge = place == GroundPlace.shore || place == GroundPlace.river;
    final GroundPlace near = edge ? GroundPlace.land : place;
    final List<String> alike = count.beside.where((String other) => places[other] == near).toList();
    // An island only has the sea beside it.
    final List<String> beside = (alike.isEmpty ? count.beside : alike).take(ModClimate.mostBeside).toList();
    final List<double> shares = <double>[
      for (final String other in edge ? places.keys.where((String other) => places[other] == place && other != biome) : beside) counts[other]!.share,
    ]..sort();
    final double usual = shares.isEmpty ? count.share : (shares[(shares.length - 1) ~/ 2] + shares[shares.length ~/ 2]) / 2;
    return ModClimate(place: place, share: _short(count.share), usual: _short(usual), beside: beside);
  }

  static double _short(double value) => (value * 1e5).round() / 1e5;

  String _stand(DensityPlace place, ClimateLayout layout, _Count Function(String biome) count, double part) {
    _sample(place);
    final String biome = layout.at(_values);
    count(biome).add(part, _ground == null ? 0 : math.max(0, limits.sea - 1 - _ground!));
    return biome;
  }

  /// Goes to places below the ground, as they come between the bottom of the world and the surface.
  void _dig(ClimateLayout layout, _Count Function(String biome) count) {
    final double each = layout.part / _below;
    for (int i = 0; i < _below; i++) {
      _move();
      _sample(_here);
      final double deep = (_ground ?? limits.bottom.toDouble()) - _roof - limits.bottom;
      if (deep <= 0) continue;
      final double y = limits.bottom + deep * _rolls.next();
      _look(_here, y);
      final String here = layout.at(_values);
      if (!layout.caves.contains(here)) continue;
      count(here).add(each, 0);
      _look(_there, (y + (_rolls.next() - .5) * _step).clamp(limits.bottom.toDouble(), limits.bottom + deep));
      final String there = layout.at(_values);
      if (here != there && layout.caves.contains(there)) count(here).meet(there, each);
    }
  }

  GroundPlace _placeOf(String biome, _Count count, Set<String> caves) {
    if (caves.contains(biome)) return GroundPlace.cave;
    if (placeOfTags(_tags[biome] ?? const <String>{}) case final GroundPlace place) return place;
    // Below half of its ground there would be no water. A swamp and the foot of a cliff have some, but no animals in it.
    if (count.wet < count.share / 2 || !_swims(biome)) return GroundPlace.land;
    if (count.water / count.wet > _wade) return GroundPlace.sea;
    return placeOfName(biome) == GroundPlace.river ? GroundPlace.river : GroundPlace.land;
  }

  bool _swims(String biome) {
    final Json? file = files.entry('biome', biome);
    final Json? spawns = asJson(asJson(file?['attributes'])?['minecraft:gameplay/natural_mob_spawns']);
    final Json? animals = asJson(file?['spawners']) ?? asJson((asJson(spawns?['argument']) ?? spawns)?['spawns_by_category']);
    return const <String>['water_creature', 'water_ambient'].any((String kind) => asList(animals?[kind]).isNotEmpty);
  }
}

class _Count {
  double share = 0, wet = 0, water = 0;
  final Map<String, double> _borders = <String, double>{};

  void add(double part, double depth) {
    share += part;
    if (depth <= 0) return;
    wet += part;
    water += depth * part;
  }

  void meet(String other, double part) => _borders[other] = (_borders[other] ?? 0) + part;

  /// The biomes that it borders on, those with the longest border first.
  List<String> get beside => _borders.keys.toList()
    ..sort((String a, String b) => switch (_borders[b]!.compareTo(_borders[a]!)) {
      0 => a.compareTo(b),
      final int by => by,
    });
}
