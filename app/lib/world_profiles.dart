part of 'creation.dart';

const Json _iceCracks = <String, dynamic>{
  'lid': <String, dynamic>{
    'style': <String, dynamic>{'style': 'SIMPLEX', 'zoom': .4},
    'palette': <Json>[
      <String, dynamic>{'block': 'minecraft:brittle_ice', 'weight': 5},
      <String, dynamic>{'block': 'minecraft:snow_block'},
    ],
  },
  'walls': <String, dynamic>{
    'style': <String, dynamic>{'style': 'SIMPLEX'},
    'palette': <Json>[
      <String, dynamic>{'block': 'minecraft:packed_ice', 'weight': 2},
      <String, dynamic>{'block': 'minecraft:blue_ice'},
    ],
  },
};

/// The presets write ordinary resources. Only foundation-specific features
/// belong here. A change of landscape never depends on a remote template.
extension WorldProfile on Foundation {
  List<String> get habitats => switch (this) {
    Foundation.blank => [],
    Foundation.overworld => ['orchards', 'redwoods'],
    Foundation.standard => [
      'orchards',
      'redwoods',
      'marsh',
      'summits',
      'rainforest',
    ],
    Foundation.continental => ['summits', 'redwoods', 'mesas', 'marsh'],
    Foundation.islands => ['reefs', 'rainforest', 'marsh'],
    Foundation.tropical => ['rainforest', 'reefs', 'caldera', 'marsh'],
    Foundation.cavernous => ['fungi', 'geodes', 'glass'],
    Foundation.underworld => ['embers', 'souls', 'warped', 'basalt'],
    Foundation.fantasy => ['orchid', 'needles', 'glass', 'geodes'],
    Foundation.frozen => ['rime', 'taiga'],
    Foundation.desert => ['dunes', 'mesas'],
    Foundation.volcanic => ['caldera', 'glass'],
    Foundation.skylands => ['needles', 'orchid'],
    Foundation.end => ['galaxy', 'helix', 'groves', 'hours', 'orrery', 'organ'],
  };
  String get summary => switch (this) {
    Foundation.blank => 'Four starter resources',
    Foundation.overworld => 'Orchards and redwood foothills',
    Foundation.standard => 'Five climates and carved valleys',
    Foundation.continental => 'Vast landmasses and coasts',
    Foundation.islands => 'Sandy islands and deep ocean',
    Foundation.skylands => 'Floating meadows over low hills',
    Foundation.cavernous => 'Pillar halls and a vaulted roof',
    Foundation.volcanic => 'Basalt ridges and lava basins',
    Foundation.frozen => 'Glaciers and packed ice',
    Foundation.tropical => 'Jungle canopy and warm shores',
    Foundation.desert => 'Sand dunes over sandstone',
    Foundation.fantasy => 'Pink trees, ledges and spires',
    Foundation.underworld => 'Emberbark, soul glass and lava',
    Foundation.end => 'Spires and rings over the void',
  };
  bool get roof =>
      this == Foundation.cavernous || this == Foundation.underworld;
  bool get hasCoast => const [
    Foundation.standard,
    Foundation.continental,
    Foundation.tropical,
    Foundation.islands,
    Foundation.frozen,
    Foundation.underworld,
    Foundation.volcanic,
  ].contains(this);
  double get chance => switch (this) {
    Foundation.blank => .625,
    Foundation.islands => .31,
    Foundation.skylands || Foundation.cavernous || Foundation.end => 1,
    Foundation.desert => .94,
    Foundation.underworld => .54,
    Foundation.continental => .83,
    Foundation.tropical => .57,
    _ => .68,
  };
  double get scale => switch (this) {
    Foundation.continental => 2.6,
    Foundation.islands => .48,
    Foundation.fantasy => 1.6,
    Foundation.tropical => .81,
    _ => 1,
  };
  int get sea => switch (this) {
    Foundation.underworld => 36,
    Foundation.end => floor,
    _ => 63,
  };
  int get floor => this == Foundation.end ? -128 : -64;
  int get ceiling => this == Foundation.end ? 448 : 320;

  /// The heights of the floating land.
  int get skyLow => this == Foundation.end ? 52 : 155;
  int get skyHigh => this == Foundation.end ? 84 : 196;
  bool get caves =>
      roof ||
      const [
        Foundation.standard,
        Foundation.volcanic,
        Foundation.desert,
        Foundation.frozen,
        Foundation.fantasy,
        Foundation.tropical,
        Foundation.continental,
        Foundation.islands,
      ].contains(this);
  String get cave => switch (this) {
    Foundation.volcanic || Foundation.underworld => 'Magma tubes',
    Foundation.cavernous => 'Fungal caverns',
    _ => 'Pillar halls',
  };
  bool get trees => const [
    Foundation.tropical,
    Foundation.fantasy,
    Foundation.standard,
  ].contains(this);
  int get treeHeight => this == Foundation.tropical
      ? 16
      : this == Foundation.fantasy
      ? 12
      : 8;
  String get trunk => this == Foundation.tropical
      ? 'jungle_log'
      : this == Foundation.fantasy
      ? 'cherry_log'
      : 'oak_log';
  String get leaves => this == Foundation.tropical
      ? 'jungle_leaves'
      : this == Foundation.fantasy
      ? 'cherry_leaves'
      : 'oak_leaves';
  double get rainfall => this == Foundation.tropical
      ? 1.56
      : this == Foundation.desert
      ? .12
      : 1;
  bool get rivers => waters.isNotEmpty;

  /// Water templates that are on from the start.
  Set<String> get waters => switch (this) {
    Foundation.overworld => const <String>{'Winding river'},
    Foundation.standard => const <String>{'Winding river', 'Tidal caves'},
    Foundation.continental => const <String>{'River delta'},
    Foundation.islands => const <String>{'Tidal caves'},
    Foundation.tropical => const <String>{'Winding river', 'Tidal caves'},
    Foundation.frozen => const <String>{'Mountain stream'},
    _ => const <String>{},
  };
  String get environment => switch (this) {
    Foundation.underworld => 'NETHER',
    Foundation.end => 'THE_END',
    _ => 'NORMAL',
  };
  String get fluid => switch (this) {
    Foundation.underworld || Foundation.volcanic => 'lava',
    Foundation.end => 'air',
    _ => 'water',
  };
  String get rock => switch (this) {
    Foundation.underworld => 'netherrack',
    Foundation.desert => 'sandstone',
    Foundation.volcanic => 'blackstone',
    Foundation.cavernous => 'deepslate',
    Foundation.fantasy => 'calcite',
    Foundation.end => 'end_stone',
    _ => 'stone',
  };
  String? get noise => switch (this) {
    Foundation.desert => 'Dunes',
    Foundation.volcanic || Foundation.frozen => 'Ridges',
    Foundation.continental => 'Continents',
    Foundation.fantasy => 'Eroded cliffs',
    _ => null,
  };
  String? get layers => switch (this) {
    Foundation.desert || Foundation.islands => 'Sandstone',
    Foundation.volcanic => 'Volcanic stone',
    Foundation.frozen => 'Glacial shelf',
    Foundation.tropical || Foundation.standard => 'Forest floor',
    Foundation.cavernous => 'Sedimentary rock',
    _ => null,
  };
  List<Json> strata(String visible, Map<String, String> states) {
    final head = Creation.palette(visible, states);
    if (layers == null) return [head];
    final stack = materialLayers(layers!);
    if (visible != surface ||
        states.isNotEmpty ||
        stack.first['palette'][0]['block'] != 'minecraft:$visible') {
      stack[0] = {...stack[0], ...head};
    }
    return stack;
  }

  List<Json> get decorations => switch (this) {
    Foundation.tropical => [
      {'chance': .15, ...Creation.palette('fern')},
      {'chance': .07, ...Creation.palette('jungle_sapling')},
    ],
    Foundation.fantasy => [
      {'chance': .09, ...Creation.palette('allium')},
    ],
    Foundation.standard => [
      {'chance': .19, ...Creation.palette('short_grass')},
    ],
    Foundation.underworld => [
      {'chance': .12, ...Creation.palette('crimson_roots')},
    ],
    Foundation.cavernous => [
      {'chance': .07, ...Creation.palette('red_mushroom')},
    ],
    Foundation.end => [
      {'chance': .003, ...Creation.palette('chorus_flower')},
    ],
    _ => [],
  };
  Json get biomeFeatures => {
    if (this == Foundation.fantasy || this == Foundation.volcanic)
      'terrain3D': {
        'enabled': true,
        'amplitude': this == Foundation.fantasy ? 36 : 16,
        'horizontalScale': 72,
        'verticalScale': 19,
        'crackDepth': this == Foundation.fantasy ? 7 : 24,
        'crackWidth': 3,
        'minimumSlope': .075,
        'fluidClearance': 6,
      },
  };
}

extension StarterWorld on Creation {
  List<String> assigned(String region, int i, List<String> land) {
    final selected = assignments[region]?.where(land.contains).toList();
    if (selected != null && selected.isNotEmpty) return selected;
    return i == 0 ? land : [land[i % land.length]];
  }

  Json get floating => {
    'biome': 'starter',
    'footprintStyle': {'style': 'SIMPLEX', 'zoom': 1.65},
    'footprintThreshold': footprint,
    'altitudeStyle': {'style': 'SIMPLEX', 'zoom': 8},
    'minHeightAboveSurface': skyBottom,
    'maxHeightAboveSurface': skyTop,
    'bottomDepthMin': 7,
    'bottomDepthMax': 24,
    'maxTopHeight': 19,
    'topShapeMode': 'NOISE',
    'topShapeStyle': {'style': 'SIMPLEX', 'zoom': 1.6},
    'edgeTaperWidth': 9,
  };

  Json seaBiome(String generator) {
    final lava = fluid == 'lava', cold = base == Foundation.frozen;
    final target = lava
        ? 'nether_wastes'
        : cold
        ? 'frozen_ocean'
        : base == Foundation.tropical
        ? 'warm_ocean'
        : 'deep_ocean';
    return {
      'name': lava ? 'Lava basin' : 'Ocean',
      'color': lava ? '#CD522B' : '#385D9E',
      'derivative': 'minecraft:$target',
      'vanillaDerivative': 'minecraft:$target',
      'generators': [
        {'generator': generator, 'min': -deepDepth, 'max': -shallowDepth},
      ],
      'layers': materialLayers(seaLayers),
    };
  }

  Json shoreBiome(String generator) {
    final lava = fluid == 'lava', cold = base == Foundation.frozen;
    final target = lava
        ? 'basalt_deltas'
        : cold
        ? 'snowy_beach'
        : 'beach';
    return {
      'name': lava ? 'Basalt margin' : 'Shore',
      'color': lava ? '#815C58' : '#E4C88D',
      'derivative': 'minecraft:$target',
      'vanillaDerivative': 'minecraft:$target',
      'generators': [
        {'generator': generator, 'min': -1, 'max': 2},
      ],
      'layers': materialLayers(shoreLayers),
    };
  }
}
