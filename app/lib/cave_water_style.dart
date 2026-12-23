import 'dart:math' as math;

import 'atlas.dart' show Json;
import 'cave_dressing.dart';
import 'iris_engine.dart';
import 'iris_values.dart';
import 'pack.dart';
import 'water_config.dart' show flagOr, mantleWaterEnabled, numberOr, objectOrEmpty, waterRows;

typedef CaveSpan = (int least, int most);

CaveSpan _span(Object? raw, List<num> usual) => switch (raw) {
      <dynamic>[final num least, final num most] => (least.round(), math.max(least, most).round()),
      final num one => (one.round(), one.round()),
      _ => (usual.first.round(), usual.last.round()),
    };

/// What the places around a cave say about its water, nearest place first: the
/// cave biome, its region, the dimension. Pools inherit each value on its own.
class CaveWaterScopes {
  final List<(String file, Json policy)> _policies;
  final Json hydrology;

  /// Whether the dimension has water at all. Nothing cracks open without it.
  final bool flows;

  CaveWaterScopes(Pack pack, Iterable<String> files)
      : _policies = <(String, Json)>[
          for (final String file in files)
            if (pack.files.containsKey(file)) (file, objectOrEmpty(pack.read(file)['hydrologyPolicy'])),
        ],
        hydrology = objectOrEmpty(pack.read(pack.dimension)['hydrology']),
        flows = mantleWaterEnabled(pack.read(pack.dimension)) &&
            flagOr(objectOrEmpty(pack.read(pack.dimension)['hydrology'])['enabled'], IrisHydrology.enabled);

  Json get _base => objectOrEmpty(objectOrEmpty(hydrology['underground'])['cavePools']);
  String get dimension => _policies.isEmpty ? '' : _policies.last.$1;

  /// The value of a pool setting and the file that sets it.
  (Object value, String file)? pool(String key) {
    for (final (String file, Json policy) in _policies) {
      if (objectOrEmpty(policy['cavePools'])[key] case final Object value) return (value, file);
    }
    final Object? base = _base[key];
    return base == null ? null : (base, dimension);
  }

  /// Whether a policy says anything about the pools here.
  bool get ownsPools => _policies.any(((String, Json) scope) => scope.$2['cavePools'] is Json);

  (Json value, String file)? get crevasses {
    for (final (String file, Json policy) in _policies) {
      if (policy['crevasses'] case final Json value) return (value, file);
    }
    return null;
  }

  String? get fluid {
    for (final (_, Json policy) in _policies) {
      if (policy['fluid'] case final String name) return name;
    }
    return null;
  }

  /// What fills a pool that no policy fills.
  String get poolFluid => fluid ?? '${_base['fluid'] ?? IrisCavePools.fluid}';

  bool get fillsPools => flows && flagOr(_base['enabled'], IrisCavePools.enabled);
}

class CavePoolStyle {
  /// Set by a policy: such a place tries each site on all of its floors.
  final bool own;
  final double density, streamChance, crustCover;
  final int minArea, maxArea, maxDepth, cut, steps, rimWidth;
  final CaveSpan radius, freeboard;
  final CavePalette? bed, rim, crust;
  final List<CaveGrowth> plants;
  final String? fluid;

  CavePoolStyle._(this.own, this.fluid, this.density, this.streamChance, this.crustCover, this.minArea, this.maxArea, this.maxDepth, this.cut,
      this.steps, this.rimWidth, this.radius, this.freeboard, this.bed, this.rim, this.crust, this.plants);

  /// Lengths and areas are in cells that are [step] blocks wide.
  factory CavePoolStyle(CaveMaterials materials, CaveWaterScopes scopes, {String? fluid, int step = 1}) {
    Object? value(String key) => scopes.pool(key)?.$1;
    int whole(String key, num usual, ({num min, num max}) range) => numberOr(value(key), usual).round().clamp(range.min, range.max).toInt();
    double share(String key, num usual) => numberOr(value(key), usual).toDouble();
    CavePalette? palette(String key) => materials.palette(value(key));
    int area(String key, num usual, ({num min, num max}) range) => (whole(key, usual, range) / (step * step)).ceil();
    final int maxArea = area('maxArea', IrisCavePools.maxArea, IrisCavePoolPolicy.maxAreaRange);
    final int maxDepth = whole('maxDepth', IrisCavePools.maxDepth, IrisCavePoolPolicy.maxDepthRange);
    final CaveSpan radius = _span(value('radius'), const <num>[IrisCavePools.radius, IrisCavePools.radius]);
    final CaveSpan freeboard = _span(value('freeboard'), IrisCavePools.freeboard);
    int reach(int radius) => (radius.clamp(IrisCavePools.radiusRange.min, IrisCavePools.radiusRange.max) / step).ceil();
    return CavePoolStyle._(
      scopes.ownsPools,
      fluid,
      share('density', IrisCavePools.density),
      share('streamChance', IrisCavePools.streamChance),
      share('crustCover', CavePoolUnset.crustCover),
      math.min(maxArea, area('minArea', IrisCavePools.minArea, IrisCavePoolPolicy.minAreaRange)),
      maxArea,
      maxDepth,
      whole('cut', CavePoolUnset.cut, IrisCavePoolPolicy.cutRange),
      whole('steps', CavePoolUnset.steps, IrisCavePoolPolicy.stepsRange),
      (whole('rimWidth', CavePoolUnset.rimWidth, IrisCavePoolPolicy.rimWidthRange) / step).ceil(),
      (reach(radius.$1), reach(radius.$2)),
      (freeboard.$1.clamp(0, maxDepth - 1), freeboard.$2.clamp(0, maxDepth - 1)),
      palette('bed'),
      palette('rim'),
      palette('crust'),
      materials.growth(value('decorators')),
    );
  }
}

CaveSpan _cells(CaveSpan blocks, int step) => ((blocks.$1 / step).ceil(), (blocks.$2 / step).ceil());

class CrevasseStyle {
  final double chance, forkChance, lidCover;
  final CaveSpan length, width, depth, filling;
  final CavePalette? lid, walls, fill, floor;
  final String? fluid;

  CrevasseStyle(CaveMaterials materials, Json doc, {int step = 1})
      : chance = numberOr(doc['chance'], IrisCrevasses.chance).toDouble(),
        forkChance = numberOr(doc['forkChance'], IrisCrevasses.forkChance).toDouble(),
        lidCover = numberOr(doc['lidCover'], IrisCrevasses.lidCover).toDouble(),
        length = _cells(_span(doc['length'], IrisCrevasses.length), step),
        width = _cells(_span(doc['width'], IrisCrevasses.width), step),
        depth = _span(doc['depth'], IrisCrevasses.depth),
        filling = _span(objectOrEmpty(doc['bottom'])['depth'], IrisCrevasseBottom.depth),
        lid = materials.palette(doc['lid']),
        walls = materials.palette(doc['walls']),
        fill = materials.palette(objectOrEmpty(doc['bottom'])['fill']),
        floor = materials.palette(objectOrEmpty(doc['bottom'])['floor']),
        fluid = objectOrEmpty(doc['bottom'])['fluid'] as String?;
}

typedef CaveWaterStyle = ({CavePoolStyle? pools, CrevasseStyle? crevasses});

/// Reads the water of each cave biome and region once.
class CaveWaterStyles {
  final CaveMaterials materials;
  final int step;
  final Map<(String, String, String), CaveWaterStyle> _known = <(String, String, String), CaveWaterStyle>{};
  final Map<String, CrevasseStyle> _crevasses = <String, CrevasseStyle>{};
  final Map<String, int> _fluids = <String, int>{};
  late final Json _hydrology = objectOrEmpty(materials.pack.read(materials.pack.dimension)['hydrology']);

  CaveWaterStyles(this.materials, {this.step = 1});

  CaveWaterScopes _scopes(String biome, String region) =>
      CaveWaterScopes(materials.pack, <String>['biomes/$biome.json', 'regions/$region.json', materials.pack.dimension]);

  /// The water where a cave is painted with [biome]. The fluid still comes from
  /// the biome of the region map, which is [under] the paint.
  CaveWaterStyle at(String biome, String region, {String? under}) => _known.putIfAbsent((biome, region, under ?? biome), () {
        final CaveWaterScopes scopes = _scopes(biome, region);
        final (Json, String)? crevasses = scopes.flows ? scopes.crevasses : null;
        return (
          pools: scopes.fillsPools
              ? CavePoolStyle(materials, scopes, fluid: under == null ? scopes.fluid : _scopes(under, region).fluid, step: step)
              : null,
          crevasses: crevasses == null ? null : _crevasses.putIfAbsent(crevasses.$2, () => CrevasseStyle(materials, crevasses.$1, step: step)),
        );
      });

  /// Sites are thinned by the density of all water.
  double get thinning => numberOr(_hydrology['density'], IrisHydrology.density).toDouble();

  int? fluid(String? name, int worldY) {
    final Json pools = objectOrEmpty(objectOrEmpty(_hydrology['underground'])['cavePools']);
    final bool deep = pools['deepFluid'] != null && worldY <= numberOr(pools['deepFluidMaxY'], IrisCavePools.deepFluidMaxY);
    final String wanted = '${name ?? (deep ? pools['deepFluid'] : pools['fluid'] ?? IrisCavePools.fluid)}';
    if (_fluids.isEmpty) {
      for (final Json profile in waterRows(_hydrology, 'fluids')) {
        final CavePalette? palette = materials.palette(profile['palette']);
        if (palette != null) _fluids['${profile['name'] ?? IrisFluidProfile.name}'] = palette.first;
      }
    }
    return _fluids[wanted];
  }
}
