import 'dart:collection';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'assembly_templates.dart';
import 'atlas.dart';
import 'pack.dart';
import 'pack_keys.dart';
import 'pack_kinds.dart' show words;
import 'caves.dart';
import 'iris_values.dart';
import 'materials.dart';
import 'landscapes.dart';
import 'noise_graph.dart';
import 'recipes.dart' show layoutTemplate, layoutTemplates;
import 'structure_placement.dart';
import 'water_config.dart';
import 'water_presets.dart';
part 'end_islands.dart';
part 'world_profiles.dart';

enum Foundation {
  blank('Blank', 'grass_block', 'plains', 96, 96),
  overworld('Rolling hills', 'grass_block', 'plains', 3, 32),
  desert('Desert', 'sand', 'desert', 4, 42),
  frozen('Frozen', 'snow_block', 'snowy_plains', 10, 78),
  volcanic('Volcanic', 'basalt', 'badlands', 8, 116),
  islands('Archipelago', 'sand', 'beach', 1, 27),
  standard('Standard Overworld', 'grass_block', 'forest', 2, 36),
  continental('Continental', 'grass_block', 'meadow', 4, 68),
  skylands('Skylands', 'grass_block', 'meadow', 3, 14),
  cavernous('Cavernous', 'moss_block', 'lush_caves', 6, 31),
  tropical('Tropical', 'grass_block', 'jungle', 1, 49),
  fantasy('Fantasy', 'moss_block', 'cherry_grove', 18, 108),
  underworld('Underworld', 'crimson_nylium', 'crimson_forest', 1, 43),
  end('End', 'end_stone', 'end_highlands', 3, 40);

  final String title, surface, derivative;
  final int low, high;
  const Foundation(
    this.title,
    this.surface,
    this.derivative,
    this.low,
    this.high,
  );
}

class Creation {
  // Iris adds the parent generator seed and subtracts the layer seed.
  // Moving both together would cancel the author's change. Keep the original
  // layer offsets so the starter and gallery retain their default terrain.
  static const _defaultSeed = 310;
  // At zoom 1 a region or a sea is about 45 blocks wide.
  static const int continentZoom = 6, regionZoom = 8, biomeZoom = 3;
  num get continents => (continentZoom * scale * 1000).round() / 1000;
  String name = '', key = '', author = '', description = '';
  Foundation base;
  String surface, rock = 'stone', environment = 'NORMAL';
  int floor = -64, ceiling = 320, sea = 63, low, high, seed = _defaultSeed;
  double scale = 1, rainfall = 1, waterDensity = .5;
  bool rivers = false,
      caves = false,
      trees = false,
      flowers = false,
      spawns = false;
  int treeHeight = 8, branches = 5, spacing = 32;
  String trunk = 'oak_log', foliage = 'oak_leaves';
  Map<String, String> surfaceState = {}, rockState = {};
  final biomes = <String, Foundation>{};
  final regions = <String>[];

  /// The names that people gave to [regions] and to [biomes], by key.
  final Map<String, String> regionNames = <String, String>{}, biomeNames = <String, String>{};
  Uint8List? model;

  /// Whether [model] is a structure, and not one of the objects of the biomes.
  bool asStructure = false;

  /// One of [layoutTemplates].
  String? template;
  String get templateKey => slug(template!);
  final landmarks = <String>{};
  bool get hasStructures =>
      template != null || model != null && asStructure || landmarks.isNotEmpty;
  String caveTemplate = 'Pillar halls';
  String fluid = 'water';
  final waterStyles = <String>{};
  final biomePolicies = <String, String>{};
  String channelFluid = 'water', pondFluid = 'water';
  bool climateZones = true;
  bool? customCoast;
  bool get coast => customCoast ?? base.hasCoast;
  // Defaults follow the available water column. Keep explicit depths intact
  // so changing the build floor never silently rewrites an authored range.
  int? _shallowDepth, _deepDepth;
  int get deepDepth => _deepDepth ?? (sea - floor).clamp(1, 38);
  set deepDepth(int value) => _deepDepth = value;
  int get shallowDepth => _shallowDepth ?? deepDepth.clamp(1, 5);
  set shallowDepth(int value) => _shallowDepth = value;
  int? beachWidth;
  int get shoreWidth => beachWidth ?? (base == Foundation.tropical ? 6 : 3);
  String? seaMaterial, shoreMaterial;
  String get seaLayers =>
      seaMaterial ?? (fluid == 'lava' ? 'Volcanic stone' : 'Reef bed');
  String get shoreLayers =>
      shoreMaterial ??
      (fluid == 'lava'
          ? 'Volcanic stone'
          : base == Foundation.frozen
          ? 'Glacial shelf'
          : 'Sandstone');
  final regionClimates = <String, String>{};
  String regionName(String key) => regionNames[key] ?? words(key);
  String biomeName(String key) => biomeNames[key] ?? words(key);

  void addRegion(String name) {
    regions.add(slug(name));
    regionNames[slug(name)] = name.trim();
  }

  void addBiome(String name, Foundation kind) {
    biomes[slug(name)] = kind;
    biomeNames[slug(name)] = name.trim();
  }

  void removeRegion(String id) {
    regions.remove(id);
    regionNames.remove(id);
    assignments.remove(id);
    regionClimates.remove(id);
  }

  void removeBiome(String id) {
    biomes.remove(id);
    biomeNames.remove(id);
    biomePolicies.remove(id);
    for (final choices in assignments.values) {
      choices.remove(id);
    }
  }

  double? landShare;
  int skyBottom = 155, skyTop = 196;
  double footprint = .52;
  final Map<String, Set<String>> assignments = {};
  final LandscapeCatalog? catalog;

  /// What the templates of assemblies are made of.
  final AssemblyTemplates? assemblies;
  final habitats = <String>{};
  bool decorateHabitats = true, regionalSpawns = true, regionalLoot = true, regionalStructures = true;
  final Set<String> excludedRooms = <String>{};
  Set<String>? _excludedMinerals;
  static final Object _bare = Creation(Foundation.blank)._land;

  /// An untouched Blank project equals the starter files of Iris, which have no deposits.
  Set<String> get excludedMinerals => UnmodifiableSetView<String>(
    _excludedMinerals ?? (_land == _bare ? mineralBands.keys.toSet() : const <String>{}),
  );
  set excludedMinerals(Set<String> value) => _excludedMinerals = value;
  Map<String, List<Json>> get mineralBands =>
      catalog?.minerals(edition, ceiling - floor) ?? const <String, List<Json>>{};
  Iterable<Json> get regionalRooms => !caves || habitats.isEmpty
      ? const []
      : catalog!.formations(edition, selectedHabitats, floor, sea);
  String get edition =>
      base == Foundation.underworld ? 'underworld' : end ? 'end' : 'overworld';
  Iterable<Habitat> get availableHabitats => catalog == null
      ? const []
      : [
          for (final id in base.habitats) catalog!.regions[id]!,
          for (final r in catalog!.regions.values)
            if (r.source == edition && !base.habitats.contains(r.id)) r,
        ];
  Iterable<Habitat> get selectedHabitats sync* {
    for (final id in habitats) {
      yield catalog!.regions[id]!;
    }
  }

  void restoreHabitats() {
    assignments.removeWhere((key, _) => key.startsWith('wild/'));
    habitats.clear();
    if (catalog != null) habitats.addAll(base.habitats);
  }

  Creation(this.base, {this.catalog, this.assemblies})
    : low = base.low,
      high = base.high,
      surface = base.surface {
    _defaults(Foundation.blank);
    restoreHabitats();
  }
  void _defaults(Foundation before) {
    if (rock == before.rock && rockState.isEmpty) rock = base.rock;
    if (fluid == before.fluid) fluid = base.fluid;
    if (environment == before.environment) environment = base.environment;
    if (floor == before.floor) floor = base.floor;
    if (ceiling == before.ceiling) ceiling = base.ceiling;
    if (sea == before.sea) sea = base.sea;
    if (scale == before.scale) scale = base.scale;
    if (rivers == before.rivers) rivers = base.rivers;
    if (waterStyles.length == before.waters.length && waterStyles.containsAll(before.waters)) {
      waterStyles
        ..clear()
        ..addAll(base.waters);
    }
    if (caves == before.caves) caves = base.caves;
    if (trees == before.trees) trees = base.trees;
    if (caveTemplate == before.cave) caveTemplate = base.cave;
    if (trunk == before.trunk) trunk = base.trunk;
    if (foliage == before.leaves) foliage = base.leaves;
    if (treeHeight == before.treeHeight) treeHeight = base.treeHeight;
    if (rainfall == before.rainfall) rainfall = base.rainfall;
    if (landShare == before.chance) landShare = null;
    if (skyBottom == before.skyLow) skyBottom = base.skyLow;
    if (skyTop == before.skyHigh) skyTop = base.skyHigh;
    if (!end) return;
    // Nothing holds water or caves between the islands.
    rivers = caves = false;
    customCoast = null;
    waterStyles.clear();
  }

  void preset(Foundation next) {
    surfaceState = {};
    final old = base;
    base = next;
    if (old != next) restoreHabitats();
    _defaults(old);
    low = next.low;
    high = next.high;
    surface = next.surface;
  }

  /// Ready-made regions bring their own heights, and the starter land keeps those of its foundation.
  bool get ownHeights => habitats.isEmpty && !end;
  (int, int) get heights {
    if (ownHeights) return (low, high);
    final Foundation kind = base == Foundation.blank ? Foundation.overworld : base;
    return (kind.low, kind.high);
  }

  (int, int) _heightsOf(Foundation kind) {
    final (int low, int high) = heights;
    if (kind == Foundation.blank) return (low, high);
    final int lift = low > kind.low ? low - kind.low : 0;
    final int top = math.max(low, ceiling - 1 - sea);
    return ((kind.low + lift).clamp(low, top), (kind.high + lift).clamp(low, top));
  }

  /// Flat land has steps between its heights, so any other land beside it makes all of it smooth.
  bool get _flat =>
      ownHeights && !coast && low == high && biomes.values.every((Foundation kind) => _heightsOf(kind) == heights);
  String get generator => _flat ? 'flat' : 'terrain';

  String? get nameIssue => name.trim().length < 2 ? 'Use at least two characters for the name.' : null;
  String? get keyIssue =>
      identifier.hasMatch(key) ? null : 'Use 1–64 lowercase letters, digits, underscores or hyphens for the identifier.';
  List<String> get errors => <String>[?nameIssue, ?keyIssue, ...landErrors];

  /// What keeps the design from having land, whatever its name is.
  List<String> get landErrors => [
    if (habitats.any((id) => catalog?.regions[id]?.source != edition))
      'Choose regions from the current foundation’s dimension pack.'
    else
      for (final region in selectedHabitats)
        if (assignments.containsKey(region.key) &&
            !region.keys.any(assignments[region.key]!.contains))
          'Choose a land biome for ${region.name}.',
    if (biomes.keys.any((id) => id == 'starter' || !identifier.hasMatch(id)) ||
        regions.toSet().length != regions.length ||
        regions.any((id) => id == 'starter' || !identifier.hasMatch(id)))
      'Choose distinct names for regions and biomes.',
    ?WorldHeight(floor, ceiling, ceiling - floor, sea).boundsIssue,
    if (end) ...[
      if (habitats.isNotEmpty && (floor, ceiling) != (base.floor, base.ceiling))
        'The End regions need Y ${base.floor} to ${base.ceiling}.',
      if (islandSpan case (final int low, final int high) when skyBottom < low || skyTop < skyBottom || skyTop > high)
        low < high ? 'Keep the starter islands between Y $low and $high.' : 'Leave room for islands between the floor and the ceiling.',
    ] else ...[
      if (sea < floor || sea >= ceiling) 'Sea level must be inside the world.',
      if (heights case (final int low, final int high) when low > high || low + sea < floor || high + sea >= ceiling)
        'Keep terrain above the floor and below the ceiling.',
      if (sea > IrisDimension.fluidHeightRange.max) 'Iris sea level must be at most Y ${IrisDimension.fluidHeightRange.max}.',
    ],
    if (base == Foundation.skylands &&
        (skyBottom < 0 ||
            skyTop < skyBottom ||
            skyTop + 24 >= ceiling ||
            skyBottom - 24 <= sea + heights.$2))
      'Leave room for islands above the terrain and below the ceiling.',
    if (landShare != null && (landShare! < 0 || landShare! > 1))
      'Land chance must be between 0 and 1.',
    if (caves && !caveTemplates.containsKey(caveTemplate))
      'Choose a cave template.',
    if (template != null && !layoutTemplates.containsKey(template))
      'Choose a structure template.',
    if (scale <= 0) 'Terrain scale must be positive.',
    if (landmarks.any((id) => catalog?.landmarks.containsKey(id) != true))
      'Choose a landmark from the catalog.',
    if (hasStructures && (spacing <= 8 || spacing > 4096))
      'Use structure spacing between 9 and 4096 chunks.',
    if (continents > IrisDimension.continentZoomRange.max)
      'Terrain scale must be at most ${IrisDimension.continentZoomRange.max ~/ continentZoom}.',
    if (footprint < 0 || footprint > 1) 'Use an island threshold from 0 to 1.',
    if (rivers &&
        (!waterDensity.isFinite || waterDensity < 0 || waterDensity > 1))
      'Use a water density from 0 to 1.',
    if (rivers &&
        waterStyles.any((style) => !waterTemplates.containsKey(style)))
      'Choose an available water template.',
    if (rivers &&
        biomePolicies.values.any(
          (policy) => !waterPolicies.containsKey(policy),
        ))
      'Choose an available biome water policy.',
    if (rivers &&
        !const {'water', 'lava'}.containsAll([channelFluid, pondFluid]))
      'Choose water or lava for inland features.',
    if (!rainfall.isFinite || rainfall < 0 || rainfall > 16)
      'Use a rainfall multiplier from 0 to 16.',
    if (regionClimates.values.any((name) => !climates.containsKey(name)))
      'Choose a climate for each custom region.',
    if (coast) ...[
      if (shallowDepth < 1 || deepDepth < shallowDepth || deepDepth > 2032)
        'Keep ocean depths between 1 and 2032, with shallow depth first.',
      if (sea - deepDepth < floor)
        'Ocean floor Y ${sea - deepDepth} is below the build floor Y $floor. Reduce deep depth in Water or raise sea level.',
      if (shoreWidth < 0 || shoreWidth > 64)
        'Use a minimum shore width from 0 to 64 blocks.',
      if (!materialPresets.containsKey(seaLayers) ||
          !materialPresets.containsKey(shoreLayers))
        'Choose layers for the seabed and shore.',
    ],
    if (branches < 1 || treeHeight < 2)
      'Use at least one branch and a trunk height of two or more.',
  ];

  /// A cache key for the live wizard. Imported bytes are immutable.
  Object get fingerprint => (_land, name, key, author, description, _excludedMinerals?.join(','));
  Object get _land => (
    base,
    floor,
    ceiling,
    sea,
    low,
    high,
    seed,
    scale,
    landShare,
    environment,
    surface,
    rock,
    fluid,
    surfaceState.toString(),
    rockState.toString(),
    regions.toString(),
    regionNames.toString(),
    habitats.join(","),
    decorateHabitats,
    regionalSpawns,
    regionalLoot,
    regionalStructures,
    excludedRooms.join(','),
    biomes.toString(),
    biomeNames.toString(),
    assignments.toString(),
    rainfall,
    regionClimates.toString(),
    coast,
    shallowDepth,
    deepDepth,
    shoreWidth,
    seaLayers,
    shoreLayers,
    waterDensity,
    climateZones,
    channelFluid,
    pondFluid,
    waterStyles.join(','),
    biomePolicies.toString(),
    rivers,
    caves,
    caveTemplate,
    trees,
    flowers,
    spawns,
    treeHeight,
    branches,
    trunk,
    foliage,
    model,
    asStructure,
    template,
    landmarks.join(","),
    spacing,
    skyBottom,
    skyTop,
    footprint,
  );

  // Rebuild from the selected templates in catalog order, so removing one
  // also removes its nested values without reverting independent choices.
  Json _hydrology() {
    final climate = <String, dynamic>{'enabled': climateZones};
    final hydro = <String, dynamic>{
      'enabled': true,
      'density': waterDensity,
      'climate': climate,
      // Template habitats can locally request lava even in a water world.
      if (habitats.isNotEmpty || channelFluid == 'lava' || pondFluid == 'lava')
        'fluids': [
          waterFluid('water', 'water'),
          waterFluid('lava', 'lava', 'crust'),
          waterFluid('crust', 'obsidian'),
        ],
    };
    for (final style in waterTemplates.keys.where(waterStyles.contains)) {
      applyWaterTemplate(hydro, style);
    }
    climate['enabled'] = climateZones;
    if (channelFluid != 'water') {
      final tiers = waterRows(hydro, 'tiers');
      hydro['tiers'] = tiers;
      for (final tier in tiers) {
        tier['fluid'] = channelFluid;
      }
    }
    if (pondFluid != 'water') {
      hydro.putIfAbsent('ponds', () => <String, dynamic>{})['fluid'] =
          pondFluid;
    }
    return hydro;
  }

  Pack build() {
    if (errors.isNotEmpty) throw FormatException(errors.first);
    return _build(name.trim(), key);
  }

  /// The pack before it has a valid name.
  Pack sketch() {
    if (landErrors.isNotEmpty) throw FormatException(landErrors.first);
    return _build(nameIssue == null ? name.trim() : base.title, keyIssue == null ? key : 'preview');
  }

  Pack _build(String name, String key) {
    final files = <String, Uint8List>{};
    void add(String path, Json data) =>
        files['$path.json'] = encodeDocument(data);
    final bool flat = _flat;
    final String gen = generator;
    final starter = base == Foundation.blank;
    final varied = !starter || coast || biomes.isNotEmpty || regions.isNotEmpty || habitats.isNotEmpty;
    final land = ['starter', ...biomes.keys];
    final regionKeys = ['starter', ...regions];
    final rooms = [
      for (final room in regionalRooms)
        if (!excludedRooms.contains(room['id'])) room,
    ];
    final Set<String> hidden = excludedMinerals;
    final deposits = [
      for (final group in mineralBands.entries)
        if (!hidden.contains(group.key)) ...group.value,
    ];
    add('dimensions/$key', {
      if (habitats.isNotEmpty) ...{
        'blockFallbacks': ?catalog!.fallbacks(edition),
        if (regionalLoot) 'loot': ?catalog!.loot(edition),
        if (rooms.isNotEmpty) 'subterrainFeatures': rooms,
      },
      if (deposits.isNotEmpty) 'deposits': deposits,
      'name': name,
      'version': 1,
      'mode': {'type': 'OVERWORLD'},
      if (end) ..._dimensionOfIslands(),
      'regions': _cells
          ? _listedIslands
          : [
              ...regionKeys,
              for (final region in selectedHabitats) region.key,
            ],
      'logicalHeight': ceiling - floor,
      'dimensionHeight': {'min': floor, 'max': ceiling},
      if (!starter || sea != 63) 'fluidHeight': end ? floor : sea,
      if (environment != 'NORMAL') 'environment': environment,
      if (!starter || landShare != null) 'landChance': landShare ?? base.chance,
      if (base.roof) ...{
        'upperDimension': key,
        'upperDimensionGap': base == Foundation.cavernous ? 32 : 59,
        'upperDimensionCarving': caves,
        'dimensionOptions': {
          'skylight': 'FALSE',
          'ceiling': 'TRUE',
          'ambientLight': base == Foundation.cavernous ? .13 : .08,
        },
      },
      if (fluid != 'water') 'fluidPalette': palette(fluid),
      if (varied && !end) ...{
        'continentalStyle': {'style': 'NOWHERE_CELLULAR'},
        'continentZoom': continents,
      },
      if (varied && !_cells) 'regionZoom': regionZoom,
      if (rock != 'stone' || rockState.isNotEmpty)
        'rockPalette': palette(rock, rockState),
      if (rivers) 'hydrology': _hydrology(),
      if (rivers && caves && base == Foundation.frozen) 'hydrologyPolicy': <String, dynamic>{'crevasses': _iceCracks},
      if (caves) ...{
        'carvingEnabled': true,
        'caves': ['halls'],
      },
      if (spawns) 'entitySpawners': ['night'],
      if (landmarks.isNotEmpty || model != null && asStructure)
        'structures': [
          if (landmarks.isNotEmpty)
            {
              'structures': landmarks.toList(),
              'placementId': 'wild-landmarks',
              'spacing': spacing,
              'separation': 8,
              'salt': 463075321,
              'anchor': 'SURFACE',
              if (end) 'minHeight': floor + EndWorld.clearance,
            },
          if (model != null && asStructure)
            {
              'structures': ['landmark'],
              'placementId': 'landmark',
              'spacing': spacing,
              'separation': 8,
              'anchor': 'SURFACE',
              if (end) 'minHeight': floor + EndWorld.clearance,
            },
        ],
    });
    if (end) _islandExpressions().forEach((String expression, Json data) => add('expressions/$expression', data));
    if (_cells) catalog!.addCells(files);
    if (author.isNotEmpty || description.isNotEmpty) {
      files['README.txt'] = Uint8List.fromList(
        utf8.encode('$name\n$author\n\n$description\n'),
      );
    }
    for (final (i, region) in regionKeys.indexed) {
      add('regions/$region', {
        'name': regionName(region),
        'landBiomes': assigned(region, i, land),
        'seaBiomes': [coast ? 'coast/sea' : 'starter'],
        'shoreBiomes': [coast ? 'coast/shore' : 'starter'],
        if (varied) ...{
          'landBiomeZoom': biomeZoom,
          'seaBiomeZoom': biomeZoom,
        },
        if (coast) 'shoreMinimumWidth': shoreWidth,
        if (regionClimates[region] case final climate? when !end)
          'hydrologyPolicy': climatePolicy(climate)
        else if (rivers)
          'hydrologyPolicy': {'rainfall': rainfall, 'pondDensity': rainfall},
      });
    }
    for (final entry in {'starter': base, ...biomes}.entries) {
      final primary = entry.key == 'starter', kind = entry.value;
      final (int low, int high) = primary ? heights : _heightsOf(kind);
      add('biomes/${entry.key}', {
        'name': primary ? (starter ? 'Starter Plains' : base.title) : biomeName(entry.key),
        if (end) ...{
          'terrain3D': _islandTerrain,
          'ores': [_clearFloor],
        } else
          ...kind.biomeFeatures,
        if (rivers && biomePolicies[entry.key] != null)
          'hydrologyPolicy': waterPolicies[biomePolicies[entry.key]],
        'layers': kind.strata(
          primary ? surface : kind.surface,
          primary ? surfaceState : {},
        ),
        if (primary && base == Foundation.skylands)
          'floatingChildBiomes': [floating],
        'generators': [
          {'generator': gen, 'min': end ? _islandMiddle : low, 'max': end ? _islandMiddle : high},
        ],
        'derivative': 'minecraft:${kind.derivative}',
        'vanillaDerivative': 'minecraft:${kind.derivative}',
        if (trees)
          'proceduralObjects': {
            'recipes': [
              {
                'place': ['procedural/trees/canopy'],
                'chance': .4,
                'density': 2,
                if (end) 'clamp': {'minimumHeight': EndWorld.clearance},
              },
            ],
          },
        if (flowers || kind.decorations.isNotEmpty)
          'decorators': [
            for (final Json plant in [
              ...kind.decorations,
              if (flowers) {'chance': .15, ...palette('poppy')},
            ])
              {
                ...plant,
                if (end)
                  'whitelist': [
                    {'block': 'minecraft:${primary ? surface : kind.surface}'},
                  ],
              },
          ],
        if (model != null && !asStructure)
          'objects': [
            {
              'place': ['landmark'],
              'chance': .03,
              'density': 1,
              if (end) 'clamp': {'minimumHeight': EndWorld.clearance},
            },
          ],
      });
    }
    if (coast) {
      add('biomes/coast/sea', seaBiome(gen));
      add('biomes/coast/shore', shoreBiome(gen));
    }
    final bool level = flat || end;
    add('generators/$gen', {
      'interpolator': {
        'function': level ? 'NONE' : 'BILINEAR_STARCAST_9',
        'horizontalScale': level ? 1 : 12,
      },
      'seed': seed,
      'composite': !level && base.noise != null
          ? [
              for (final (i, c) in noiseTemplates[base.noise]!.indexed)
                {...c, 'seed': _defaultSeed + i},
            ]
          : [
              {
                'seed': _defaultSeed,
                'style': {
                  'style': level ? 'FLAT' : 'SIMPLEX',
                  if (!level) 'zoom': scale,
                },
              },
            ],
    });
    if (caves) {
      add('caves/halls', caveTemplates[caveTemplate]!);
    }
    if (trees) add('procedural/trees/canopy', tree());
    if (spawns) {
      add('loot/drops', {
        'name': 'Night drops',
        'minPicked': 1,
        'maxPicked': 1,
        'maxTries': 4,
        'loot': [
          {'type': 'iron_nugget', 'rarity': 1, 'minAmount': 1, 'maxAmount': 3},
        ],
      });
      add('entities/stalker', {
        'type': 'minecraft:zombie',
        'surface': 'LAND',
        'loot': {
          'tables': ['drops'],
        },
      });
      add('spawners/night', {
        'group': 'NORMAL',
        'maxEntitiesPerChunk': 3,
        'timeBlock': {'startHour': 20, 'endHour': 5},
        'spawns': [
          {'entity': 'stalker', 'rarity': 1, 'minSpawns': 1, 'maxSpawns': 2},
        ],
      });
    }
    if (model != null) {
      files['objects/landmark.iob'] = model!;
      if (asStructure) add('structures/landmark', standingStructure(<String, Uint8List>{'landmark': model!}));
    }
    catalog?.include(
      files,
      habitats,
      caves: caves,
      decoration: decorateHabitats,
      population: regionalSpawns,
      loot: regionalLoot,
      structures: regionalStructures,
      extraBiomes: [
        for (final room in rooms)
          if (room['childBiome'] != null) room['childBiome'] as String,
      ],
      assignments: assignments,
      rivers: rivers,
      floating: base == Foundation.skylands ? floating : null,
    );
    catalog?.addLandmarks(files, landmarks);
    if (template == null) return Pack(key, files);
    Pack result = Pack(key, files);
    for (final MapEntry<String, Object> file in layoutTemplate(template!, templateKey, assemblies).entries) {
      result = result.write(file.key, file.value);
    }
    return result.placeStructure(templateKey, result.dimension, spacing: spacing, above: end ? floor + EndWorld.clearance : null);
  }

  Json tree() => {
    'seed': seed,
    'variants': 6,
    'rootRole': 'wood',
    'canopyRole': 'crown',
    'rootExtension': 3,
    'materials': [
      {'role': 'wood', 'block': 'minecraft:$trunk'},
      {'role': 'crown', 'block': 'minecraft:$foliage'},
    ],
    'parts': [
      {
        'role': 'wood',
        'stem': {
          'length': [treeHeight, treeHeight + 2],
          'radius': 1,
          'taper': [
            [0, 1.3],
            [.4, .8],
            [1, .45],
          ],
          'lean': [2, 8],
        },
        'children': [
          {
            'branches': {
              'count': branches,
              'along': {'from': .5, 'to': .95},
              'azimuth': 'GOLDEN',
              'pitch': [15, 45],
              'part': {
                'stem': {
                  'length': [3, 5],
                },
                'children': [
                  {
                    'role': 'crown',
                    'mode': 'FILL',
                    'blob': {'radius': 2.4, 'height': 2, 'depth': 1.5},
                  },
                ],
              },
            },
          },
          {
            'role': 'crown',
            'mode': 'FILL',
            'blob': {'radius': 2.5},
          },
        ],
      },
    ],
  };

  static Json palette(String block, [Map<String, String> state = const {}]) => {
    'palette': [
      {'block': 'minecraft:$block', if (state.isNotEmpty) 'data': state},
    ],
  };
}
