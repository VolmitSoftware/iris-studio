import 'dart:math' as math;

import 'atlas.dart';
import 'iris_values.dart';
import 'schema.dart';
import 'water_config.dart';

/// Each preset is a patch. It leaves the pack's other local overrides,
/// additional tiers and fluid profiles intact.
const waterTemplates = <String, Json>{
  'Mountain stream': {
    'tiers': [
      {
        'name': 'stream',
        'minCatchment': 900,
        'halfWidth': [.7, 2.25],
        'cascades': true,
        'waterfallMinDrop': 4,
        'bankStyle': 'CONCAVE',
        'bankBand': 9,
        'materials': {
          'bed': {
            'palette': [
              {'block': 'minecraft:gravel'},
              {'block': 'minecraft:andesite'},
            ],
          },
          'shore': {
            'palette': [
              {'block': 'minecraft:cobblestone'},
            ],
          },
        },
      },
    ],
  },
  'River delta': {
    'tiers': [
      {
        'name': 'major',
        'estuary': {'length': 100, 'flare': 1.2},
        'delta': {'channels': 3, 'spreadDegrees': 70, 'length': 120},
        'bankStyle': 'SMOOTH',
      },
    ],
  },
  'Winding river': {
    'tiers': [
      {
        'name': 'stream',
        'stepHeight': 1,
        'cascades': false,
        'edge': 'CONTOUR',
        'coverCuts': true,
        'cleanShores': true,
        'bed': {'shape': 'SHALLOW', 'noise': .6},
        'meander': {'shape': 'WINDING'},
        'valley': {'enabled': true},
      },
      {
        'name': 'river',
        'halfWidth': [4, 12],
        'stepHeight': 1,
        'cascades': false,
        'edge': 'CONTOUR',
        'coverCuts': true,
        'cleanShores': true,
        'widthVariation': .25,
        'bendAsymmetry': .6,
        'bed': {'shape': 'SHALLOW', 'noise': .6},
        'meander': {'shape': 'WINDING'},
        'riverbed': {'enabled': true, 'water': .6},
        'valley': {'enabled': true},
        'rocks': {'enabled': true},
        'falls': {'enabled': true},
        'source': {'growth': 160, 'minLength': 64},
        'materials': {
          'rock': {
            'palette': [
              {'block': 'minecraft:stone', 'weight': 4},
              {'block': 'minecraft:andesite', 'weight': 3},
              {'block': 'minecraft:cobblestone', 'weight': 2},
            ],
          },
        },
      },
    ],
  },
  'Lake country': {
    'lakes': {'enabled': true, 'minArea': 16384, 'maxArea': 4194304},
    'ponds': {
      'natural': {'enabled': true, 'maxArea': 16384},
      'shore': {'roundness': .8, 'shelf': 9, 'taper': 20, 'maxDepth': 14},
    },
  },
  'Oases': {
    'climate': {
      'enabled': true,
      'dryness': .63,
      'transition': .12,
      'dryRainfall': .15,
    },
    'ponds': {
      'seeded': {
        'enabled': true,
        'alongChannels': false,
        'density': 7,
        'radius': [7, 18],
        'depth': [3, 6],
      },
      'dryDrawdown': 1,
      'materials': {
        'shore': {
          'palette': [
            {'block': 'minecraft:sand'},
          ],
        },
      },
    },
  },
  'Underground river': {
    'underground': {
      'cavePools': {
        'enabled': true,
        'density': .6,
        'streamChance': .65,
        'inletChance': .2,
        'maxDepth': 6,
        'freeboard': [0, 1],
      },
    },
  },
  'Tidal caves': {
    'underground': {
      'seaInlets': {'enabled': true, 'spacing': 96, 'bankStyle': 'CLIFF'},
      'grottos': {
        'enabled': true,
        'spacing': 112,
        'length': [128, 384],
        'radius': [5, 9],
        'arms': 3,
        'linkChance': .85,
        'roughness': .45,
      },
    },
  },
};
const waterPolicies = <String, Json>{
  'Wetlands': {
    'rainfall': 1.6,
    'pondDensity': 2.5,
    'climateZones': true,
    'wetness': {'min': .7, 'max': 1},
    'streams': 'ALLOW',
    'ponds': 'ALLOW',
  },
  'Dry uplands': {
    'rainfall': .9,
    'pondDensity': .5,
    'climateZones': true,
    'wetness': {'min': 0, 'max': .35},
  },
  'Oasis': {
    'rainfall': 1.25,
    'pondDensity': 3,
    'climateZones': false,
    'streams': 'BLOCK',
    'ponds': 'ALLOW',
  },
  'No local sources': {'streams': 'BLOCK', 'ponds': 'BLOCK'},
  'Headwaters': {
    'rainfall': 1.8,
    'pondDensity': .5,
    'streams': 'ALLOW',
    'ponds': 'ALLOW',
  },
};

void applyWaterTemplate(Json hydro, String name) {
  final preset = waterTemplates[name]!;
  void merge(Json target, Json patch) {
    for (final e in patch.entries) {
      if (e.key == 'tiers') {
        final tiers = waterRows(target, 'tiers');
        for (final row in (e.value as List).whereType<Json>()) {
          var match = tiers.where((t) => t['name'] == row['name']).firstOrNull;
          if (match == null) {
            match = Schemas.copy(
              riverTiers.firstWhere((t) => t['name'] == row['name']),
            );
            tiers.add(match!);
          }
          merge(match, row);
        }
        target['tiers'] = tiers;
      } else if (e.value is Json) {
        if (target[e.key] != null && target[e.key] is! Json) {
          throw FormatException(
            'Open the linked ${e.key} in Settings before editing it.',
          );
        }
        merge(target.putIfAbsent(e.key, () => <String, dynamic>{}), e.value);
      } else {
        target[e.key] = Schemas.copy(e.value);
      }
    }
  }

  merge(hydro, preset);
  hydro['enabled'] = true;
}

/// Adds water, or lava with its crust, to these [fluids] and returns its name.
String addFluid(List<Json> fluids, {required bool lava}) {
  final Set<Object?> names = <Object?>{for (final Json fluid in fluids) fluid['name']};
  String free(String name) => names.contains(name) ? Iterable<String>.generate(names.length + 1, (int i) => '$name-${i + 2}').firstWhere((String each) => !names.contains(each)) : name;
  final String stem = lava ? 'lava' : 'water', name = free(stem);
  final String? crust = lava ? free('crust') : null;
  fluids.add(waterFluid(name, stem, crust));
  if (crust != null) fluids.add(waterFluid(crust, 'obsidian'));
  return name;
}

/// Turns on the lava caves of a dimension whose world begins at [floor] and ends at [top].
void startLavaCaves(Json hydrology, int floor, int top) {
  final Json underground = hydrology.putIfAbsent('underground', () => <String, dynamic>{}) as Json;
  final Json lava = underground.putIfAbsent('lavaCaves', () => <String, dynamic>{}) as Json;
  lava['enabled'] = true;
  if (!activeFluids(hydrology).contains(lava['fluid'] ?? IrisLavaCaves.fluid)) {
    final List<Json> fluids = waterRows(hydrology, 'fluids');
    final String name = addFluid(fluids, lava: true);
    hydrology['fluids'] = fluids;
    if (name != IrisLavaCaves.fluid) lava['fluid'] = name;
  }
  if (floor != _usualFloor) {
    lava.putIfAbsent('height', () => <num>[for (final num y in IrisLavaCaves.height) math.min(floor + y - _usualFloor, top)]);
  }
}

/// Where the world begins that the usual height of lava caves is for.
const int _usualFloor = -256;
