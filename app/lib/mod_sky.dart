/// Land that floats in the sky of a biome. Minecraft has no terrain there, and builds it out of features.
library;

import 'dart:math' as math;

import 'atlas.dart' show Json;
import 'iris_values.dart';
import 'mod_content.dart';
import 'mod_ground.dart' show frostOf;
import 'mod_ground_layers.dart';
import 'mod_ground_noise.dart';
import 'mod_ground_rules.dart';
import 'mod_ground_spread.dart';
import 'mod_ground_tree.dart';
import 'mod_jar.dart';
import 'mod_land.dart' show decorationSteps;
import 'mod_placement.dart';
import 'mod_shape_blocks.dart';
import 'mod_shape_features.dart';
import 'mod_shape_parts.dart' show inTheSky, shapeJson;
import 'mod_shape_random.dart';
import 'mod_shape_rules.dart';
import 'mod_shape_run.dart';
import 'mod_values.dart';

/// What a feature has to do with the land in the sky of its biome.
enum SkyRole {
  /// The land is made of it, so that nothing places it on its own.
  builds,

  /// It is on top of the land.
  stands,

  /// It belongs to the land or the sea below.
  below,
}

/// The land in the sky of a biome, for a floating child of the biome of Iris.
class ModSky {
  /// How much of the biome lies below it.
  final double share;

  /// The entry in `floatingChildBiomes`, without its biome.
  final Json island;

  /// The layers of the biome on top of it.
  final List<Json> layers;

  /// Decorators that cover it, such as snow.
  final List<Json> cover;

  /// Formulas that [layers] names, by their paths in the pack.
  final Map<String, Json> files;

  /// What differs from the original, one short fact each.
  final List<String> notes;
  const ModSky({required this.share, required this.island, required this.layers, required this.cover, required this.files, required this.notes});

  /// Where the biome on top of the land of [biome] goes, both as their paths in the pack.
  static String pathOf(String biome) => '$biome/sky';
}

/// The land in the sky of [biome], or null when it has none, or only single rocks. Its formulas go to `expressions/[folder]`.
ModSky? skyOf(ModBiome biome, ModLand land, HeightLimits limits, {required String folder, ModJar? jar}) =>
    _Sky(biome, land, limits, ShapeBlocks(land, jar), folder).read();

/// The part of [feature] in a biome that has a [ModSky].
SkyRole skyRoleOf(ModFeature feature, ModLand land, HeightLimits limits) {
  final int sky = limits.sea + inTheSky;
  // These heights are from before the first feature.
  if (feature.placement.any((Json step) => '${step['heightmap']}'.endsWith('_WG'))) return SkyRole.below;
  try {
    final ModPlacement place = ModPlacement.read(feature.placement, limits, blockTags: land.blockTags);
    final bool high = (place.band?.least ?? limits.bottom) > sky;
    return switch (place.spot) {
      ModSpot.anywhere || ModSpot.ceiling => high ? SkyRole.builds : SkyRole.below,
      ModSpot.floor => high ? SkyRole.stands : SkyRole.below,
      ModSpot.ground when place.water == ModWater.under || place.water == ModWater.surface => SkyRole.below,
      ModSpot.ground => place.sinks ? SkyRole.builds : SkyRole.stands,
    };
  } on Refusal {
    return SkyRole.below;
  }
}

typedef _Body = ({int low, int high});
typedef _Part = ({int from, int to, Map<String, double> blocks});

class _Sky {
  /// How many chunks are built in each direction. The outer ones are not measured, since they have no neighbours.
  static const int _chunks = 6, _from = 16, _to = (_chunks - 1) * 16, _wide = _to - _from;

  /// Below this part of the biome there are single rocks, which are objects, and other blocks than snow lie on the land.
  static const double _least = .2;

  /// From this part on there are no gaps.
  static const double _whole = .97;

  /// Blocks rarer than this in a layer are left out.
  static const double _rare = .015;

  /// More air than this inside the land are caves, and not gaps between two rocks.
  static const double _holes = .05;

  /// How much alike neighbours have to be for patches instead of single blocks.
  static const double _patchy = .4;

  /// From this likeness on, two depths have the same blocks.
  static const double _same = .9, _similar = .8;
  static const int _mostWeight = 100, _depths = 8, _tail = 24;
  final ModBiome biome;
  final ModLand land;
  final HeightLimits limits;
  final ShapeBlocks blocks;
  final Map<int, String> _cells = <int, String>{};
  final Map<Json, ShapeNoise> _noises = Map<Json, ShapeNoise>.identity();
  int _middle = 0, _top = 0;
  final String folder;
  final Map<String, Json> _files = <String, Json>{};
  _Sky(this.biome, this.land, this.limits, this.blocks, this.folder);

  int get _sky => limits.sea + inTheSky;

  static int _key(int x, int y, int z) => ((y + 512) * 1024 + z + 512) * 1024 + x + 512;
  String _at(int x, int y, int z) => _cells[_key(x, y, z)] ?? (y + _middle < limits.sea ? 'minecraft:water' : air);

  /// Builds [feature] in one chunk, on what the features before it left. Gives false when nobody can.
  bool _build(ModFeature feature, Json json, int chunk) {
    final ShapeWorld world = ShapeWorld(ShapeScene(_at, _top, x: 0, y: _middle, z: 0));
    try {
      ShapeRun(world, blocks, ShapeRandom('${biome.key}/${feature.key}/$chunk'), limits, <String>{}, _noises, shapeFeatures)
          .chain(feature.placement, json, chunk % _chunks * 16, 0, chunk ~/ _chunks * 16);
    } on Refusal {
      return false;
    }
    for (final (int x, int y, int z, String state) in world.cells) {
      if (y + _middle <= _sky) continue;
      state == carved ? _cells.remove(_key(x, y, z)) : _cells[_key(x, y, z)] = state;
      _top = math.max(_top, y + 1);
    }
    return true;
  }

  static bool _isLand(String state) => isFull(state) && !isLeaves(state) && !isAir(state) && !isFluid(state);

  /// The land of each column that is measured, in rows from west to east.
  late final List<_Body?> _bodies = <_Body?>[
    for (int z = _from; z < _to; z++)
      for (int x = _from; x < _to; x++) _body(x, z),
  ];

  _Body? _body(int x, int z) {
    int? low, high;
    for (int y = _top; y + _middle > _sky; y--) {
      if (!_isLand(_at(x, y, z))) continue;
      high ??= y;
      low = y;
    }
    return high == null ? null : (low: low!, high: high);
  }

  bool get _hollow {
    int free = 0, all = 0;
    for (int i = 0; i < _bodies.length; i++) {
      final _Body? body = _bodies[i];
      if (body == null) continue;
      all += body.high - body.low + 1;
      for (int y = body.low; y < body.high; y++) {
        if (!_isLand(_at(i % _wide + _from, y, i ~/ _wide + _from))) free++;
      }
    }
    return free > _holes * all;
  }

  _Body? _beside(int i, int distance, bool south) {
    if (south) return i + distance * _wide < _bodies.length ? _bodies[i + distance * _wide] : null;
    return i % _wide + distance < _wide ? _bodies[i + distance] : null;
  }

  /// The distance at which [value] is half as much alike as it can be.
  double _reach(double? Function(_Body? body) value) {
    final List<double> all = <double>[for (final _Body? body in _bodies) ?value(body)];
    final double mean = all.fold(0.0, (double sum, double each) => sum + each) / all.length;
    final double spread = all.fold(0.0, (double sum, double each) => sum + (each - mean) * (each - mean)) / all.length;
    if (spread < .01) return 0;
    double last = 1;
    for (int distance = 1; distance < _wide ~/ 2; distance++) {
      double off = 0;
      int count = 0;
      for (int i = 0; i < _bodies.length; i++) {
        final double? here = value(_bodies[i]);
        for (final bool south in const <bool>[false, true]) {
          final double? there = value(_beside(i, distance, south));
          if (here == null || there == null) continue;
          off += (here - there) * (here - there);
          count++;
        }
      }
      final double alike = count == 0 ? 0 : 1 - off / count / 2 / spread;
      if (alike < .5) return distance - (.5 - alike) / math.max(.001, last - alike);
      last = alike;
    }
    return _wide / 2;
  }

  static Json _style(double reach) => <String, dynamic>{
    'style': IrisSpread.style,
    if (reach > 0) 'zoom': (reach / IrisSpread.reach(1) * 100).round() / 100,
  };

  Json _island(double share) {
    final List<_Body> bodies = _bodies.nonNulls.toList();
    final ({double least, double most}) top = IrisSpread.span(<double>[for (final _Body body in bodies) (body.high + _middle).toDouble()]);
    final int base = top.least.round();
    final ({double least, double most}) deep = IrisSpread.span(<double>[for (final _Body body in bodies) (base - body.low - _middle).toDouble()]);
    final int least = math.max(0, deep.least.round()), most = math.max(least, deep.most.round()), high = (top.most - top.least).round();
    return <String, dynamic>{
      'footprintStyle': _style(share > _whole ? 0 : _reach((_Body? body) => body == null ? 0 : 1)),
      'footprintThreshold': share > _whole ? 0 : (IrisSpread.value(1 - share, 1) * 1000).round() / 1000,
      'minHeightAboveSurface': base,
      'maxHeightAboveSurface': base,
      'topShapeMode': 'NOISE',
      'maxTopHeight': high,
      'topShapeStyle': _style(_reach((_Body? body) => body?.high.toDouble())),
      'bottomDepthMin': least,
      'bottomDepthMax': most,
      'bottomStyle': _style(_reach((_Body? body) => body?.low.toDouble())),
      if (high + most >= IrisFloatingChildBiomes.maxThickness) 'maxThickness': high + most + 1,
    };
  }

  /// How often each block lies [depth] blocks below the top, or above the bottom.
  Map<String, double> _blocks(int depth, bool under) {
    final Map<String, double> found = <String, double>{};
    int count = 0;
    for (int i = 0; i < _bodies.length; i++) {
      if (_blockAt(i, _bodies[i], depth, under) case final String state) {
        found[state] = (found[state] ?? 0) + 1;
        count++;
      }
    }
    if (count < _least * _bodies.nonNulls.length) return const <String, double>{};
    found.removeWhere((String _, double times) => times < _rare * count);
    final double all = found.values.fold(0, (double sum, double each) => sum + each);
    return found.map((String state, double times) => MapEntry<String, double>(state, times / all));
  }

  /// Iris paints the lower half of an island from below.
  String? _blockAt(int i, _Body? body, int depth, bool under) {
    if (body == null || depth > (under ? (body.high - body.low) ~/ 2 : body.high - body.low)) return null;
    final String state = _at(i % _wide + _from, under ? body.low + depth : body.high - depth, i ~/ _wide + _from);
    return _isLand(state) ? state : null;
  }

  static double _alike(Map<String, double> a, Map<String, double> b) =>
      a.entries.fold(0, (double sum, MapEntry<String, double> each) => sum + math.min(each.value, b[each.key] ?? 0));

  List<_Part> _parts({required bool under}) {
    final List<_Part> parts = <_Part>[];
    for (int depth = 0; depth < (under ? _tail : _depths); depth++) {
      final Map<String, double> here = _blocks(depth, under);
      if (here.isEmpty) break;
      if (parts.lastOrNull case final _Part last when _alike(last.blocks, here) > (under ? _similar : _same)) {
        parts.last = (from: last.from, to: depth + 1, blocks: last.blocks);
      } else {
        parts.add((from: depth, to: depth + 1, blocks: here));
      }
    }
    return parts;
  }

  List<Json> _layers(List<_Part> parts, int thick, {required bool under}) {
    return <Json>[
      for (final _Part part in parts)
        _layer(
          part.blocks,
          part.from,
          identical(part, parts.last) ? thick - part.from : part.to - part.from,
          last: identical(part, parts.last),
          under: under,
        ),
    ];
  }

  Json _layer(Map<String, double> blocks, int depth, int high, {required bool last, required bool under}) {
    // Iris goes on with the last block of a layer that is too thin.
    final int height = last && blocks.length == 1 ? 1 : high.clamp(1, IrisBiomePaletteLayer.maxHeightRange.max.toInt());
    final GroundMix mix = _mix(blocks, depth, last: last, under: under);
    return <String, dynamic>{
      if (height != IrisBiomePaletteLayer.minHeight) 'minHeight': height,
      if (height != IrisBiomePaletteLayer.maxHeight) 'maxHeight': height,
      if (mix.style != null) ...<String, dynamic>{'style': mix.style, 'zoom': 1},
      'palette': mix.palette,
    };
  }

  /// The blocks in patches where they lie in patches, and one by one otherwise.
  GroundMix _mix(Map<String, double> blocks, int depth, {required bool last, required bool under}) {
    final double chance = blocks.values.fold(0, (double sum, double each) => sum + each * each);
    final Map<String, int> meet = <String, int>{};
    double same(int distance) {
      int count = 0, equal = 0;
      for (int i = 0; i < _bodies.length; i++) {
        final String? here = _blockAt(i, _bodies[i], depth, under);
        for (final bool south in const <bool>[false, true]) {
          final int j = i + distance * (south ? _wide : 1);
          final String? there = _beside(i, distance, south) == null ? null : _blockAt(j, _bodies[j], depth, under);
          if (here == null || there == null || !blocks.containsKey(here) || !blocks.containsKey(there)) continue;
          count++;
          if (here == there) equal++;
          if (distance == 1) meet.update('$here $there', (int times) => times + 1, ifAbsent: () => 1);
        }
      }
      return count == 0 ? 0 : (equal / count - chance) / math.max(.001, 1 - chance);
    }

    if (blocks.length == 1 || same(1) < _patchy) {
      final double rarest = blocks.values.reduce(math.min);
      return GroundMix(<Json>[
        for (final MapEntry<String, double>(:String key, :double value) in blocks.entries)
          _weighted(irisBlock(key), (value / rarest).round().clamp(1, _mostWeight)),
      ]);
    }
    int reach = 1;
    while (reach < 24 && same(reach) > .5) {
      reach++;
    }
    // One noise passes the blocks in a row, so those that touch each other come one after the other.
    int touch(String a, String b) => (meet['$a $b'] ?? 0) + (meet['$b $a'] ?? 0);
    final List<String> order = blocks.keys.toList()..sort((String a, String b) => blocks[b]!.compareTo(blocks[a]!));
    final List<String> row = <String>[order.first];
    for (final String block in order.skip(1)) {
      touch(block, row.first) > touch(block, row.last) ? row.insert(0, block) : row.add(block);
    }
    final GameNoise noise = GameNoise.near(reach.toDouble());
    final String name = under ? 'under$depth' : '$depth', key = '${biome.key}/sky/$name';
    GroundTree tree = GroundLeaf(GroundBlock(irisBlock(row.last)));
    double end = 1;
    for (int i = row.length - 1; i > 0; i--) {
      end -= blocks[row[i]]!;
      tree = GroundSplit(key, noise.at(end), GroundLeaf(GroundBlock(irisBlock(row[i - 1]))), tree);
    }
    final GroundPainter painter =
        GroundPainter((String _) => noise, sea: limits.sea, rock: irisBlock(row.first), folder: '$folder/$name', solid: <String>{if (last) key});
    final GroundMix mix = painter.mix(tree);
    painter.files.forEach((String name, Json file) => _files['expressions/$name.json'] = file);
    return mix;
  }

  static Json _weighted(Json block, int weight) => <String, dynamic>{...block, if (weight != IrisBlockData.weight) 'weight': weight};

  /// What lies on most of the land, or the snow of a cold biome.
  List<Json> _cover(int base) {
    final Map<String, int> found = <String, int>{};
    int all = 0;
    for (int i = 0; i < _bodies.length; i++) {
      final _Body? body = _bodies[i];
      if (body == null) continue;
      all++;
      final String state = _at(i % _wide + _from, body.high + 1, i ~/ _wide + _from);
      if (!isAir(state) && !isFluid(state)) found.update(state, (int times) => times + 1, ifAbsent: () => 1);
    }
    found.removeWhere((String _, int times) => times < _least * all);
    if (found.isEmpty && biome.precipitation && frostOf(biome, limits.sea) <= base) found['minecraft:snow'] = all;
    return <Json>[
      for (final MapEntry<String, int>(:String key, :int value) in found.entries)
        <String, dynamic>{'chance': (value / all * 100).round() / 100, 'palette': <Json>[irisBlock(key)]},
    ];
  }

  ModSky? read() {
    final List<(ModFeature, Json)> parts = <(ModFeature, Json)>[];
    bool hangs = false;
    for (int step = 0; step < biome.features.length; step++) {
      final String? name = decorationSteps.elementAtOrNull(step);
      // Ores change nothing about the form.
      if (name == 'underground_ores') continue;
      for (final String key in biome.features[step]) {
        final ModFeature? feature = land.features[key];
        if (feature == null || skyRoleOf(feature, land, limits) != SkyRole.builds) continue;
        final ModPlacement place = ModPlacement.read(feature.placement, limits, blockTags: land.blockTags);
        // What grows there comes after the land.
        if (place.spot == ModSpot.ceiling && name == 'vegetal_decoration') {
          hangs = true;
          continue;
        }
        if (parts.isEmpty) {
          if (place.spot != ModSpot.anywhere) continue;
          _middle = (place.band!.least + place.band!.most) ~/ 2;
        }
        final Json json = shapeJson(feature);
        if (shapeFeatures.containsKey(typeOf(json))) parts.add((feature, json));
      }
    }
    for (int chunk = 0; chunk < _chunks * _chunks; chunk++) {
      parts.removeWhere(((ModFeature, Json) part) => !_build(part.$1, part.$2, chunk));
    }
    if (_cells.isEmpty) return null;
    final double share = _bodies.nonNulls.length / _bodies.length;
    if (share < _least) return null;
    final Json island = _island(share);
    final int thick = (island['maxTopHeight'] as int) + (island['bottomDepthMax'] as int) + 1;
    final List<_Part> top = _parts(under: false), under = _parts(under: true);
    if (_alike(top.last.blocks, under.first.blocks) < _similar) {
      island['bottomPaletteMode'] = 'CUSTOM';
      island['bottomPalette'] = _layers(under, thick ~/ 2, under: true);
    }
    return ModSky(
      share: share,
      island: island,
      layers: _layers(top, thick, under: false),
      files: _files,
      cover: _cover(island['minHeightAboveSurface'] as int),
      notes: <String>[if (hangs) 'What hangs below its islands is left out', if (_hollow) 'Its islands are not hollow'],
    );
  }
}
