import 'package:iris_studio/atlas.dart';
import 'package:iris_studio/bundle_io.dart';
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/host.dart';
import 'package:iris_studio/iris_values.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/live_region.dart';
import 'package:iris_studio/resources.dart';
import 'package:iris_studio/schema.dart';
import 'package:iris_studio/setting_options.dart';
import 'package:iris_studio/water.dart';
import 'package:test/test.dart';

import 'smooth_iris.dart';

void main() {
  final pack =
      (Creation(Foundation.overworld)
            ..name = 'Hills'
            ..key = 'hills'
            ..rivers = false
            ..regions.add('summer'))
          .build();
  final schemas = Schemas(repositoryBundle('..', 'iris/editor'));
  final inspector = PackInspector(schemas);
  test('water presets patch existing fields without resetting other tiers or settings', () {
    final h = <String, dynamic>{'density': .72, 'persist': false};
    for (final name in waterTemplates.keys) {
      applyWaterTemplate(h, name);
      expect(waterIssues(h), isEmpty, reason: name);
      expect(h['enabled'], true);
      expect(h['density'], .72);
      expect(h['persist'], isFalse);
    }
    expect(h['tiers'], hasLength(3));
    expect(h['tiers'][1], containsPair('edge', 'CONTOUR'));
    expect(h['tiers'][1]['riverbed']['enabled'], isTrue);
    expect(h['tiers'].map((dynamic tier) => tier['stepHeight'] ?? 2), <int>[1, 1, 2]);
    expect(h['tiers'][2]['delta']['channels'], 3);
    expect(h['tiers'][0]['waterfallMinDrop'], 4);
    expect(riverTiers[0].containsKey('waterfallMinDrop'), isFalse);
    expect(h['underground']['cavePools']['streamChance'], .65);
    expect(h['underground']['grottos'], containsPair('arms', greaterThan(IrisGrottos.arms)));
    expect(h['underground']['sinkingRivers'], containsPair('chance', 1));
    final water = waterSection(pack, h, {}, h['tiers'][0], 72);
    expect(
      water.materials.keys,
      containsAll(['minecraft:gravel', 'minecraft:water']),
    );
    expect(water.voxels, waterSection(pack, h, {}, h['tiers'][0], 72).voxels);
  });
  test('a river in a wide bed keeps its water narrow and paints the dry bed', () {
    Json tier({bool bed = false, bool valley = false}) => <String, dynamic>{
      'name': 'river',
      'halfWidth': <num>[10, 10],
      'inset': 4,
      'edge': 'CONTOUR',
      'riverbed': <String, dynamic>{'enabled': bed, 'water': .4},
      'valley': <String, dynamic>{'enabled': valley},
      'materials': <String, dynamic>{
        'bed': <String, dynamic>{
          'palette': <Json>[
            <String, dynamic>{'block': 'minecraft:gravel'},
          ],
        },
      },
    };
    int wet(Json tier) => waterSection(pack, <String, dynamic>{}, <String, dynamic>{}, tier, 7).voxels
        .where((cell) => cell.z == 0 && cell.y == 0 && cell.block == 'minecraft:water')
        .length;
    Map<int, ({int y, String block})> tops(Json tier) {
      final Map<int, ({int y, String block})> top = <int, ({int y, String block})>{};
      for (final cell in waterSection(pack, <String, dynamic>{}, <String, dynamic>{}, tier, 7).voxels) {
        if (cell.z == 0 && cell.y >= (top[cell.x]?.y ?? -99)) top[cell.x] = (y: cell.y, block: cell.block);
      }
      return top;
    }

    expect(wet(tier()), greaterThan(17));
    expect(wet(tier(bed: true)), lessThan(9));
    expect(tops(tier(bed: true))[7], (y: 0, block: 'minecraft:gravel'));
    expect(tops(tier(valley: true))[12]!.y, lessThanOrEqualTo(1));
    expect(tops(tier())[14]!.y, greaterThan(1));
  });
  test('pond materials fill every layer under the water and honor the seeded shape', () {
    final config = <String, dynamic>{
      'ponds': {
        'seeded': {
          'radius': [6, 6],
          'depth': [5, 5],
        },
        'materials': {
          'bed': {
            'palette': [
              {'block': 'minecraft:clay'},
            ],
          },
        },
      },
      'fluids': [waterFluid('hot', 'lava')],
    };
    final pond = waterSection(
      pack,
      config,
      {'fluid': 'hot'},
      riverTiers.first,
      42,
      pond: true,
    );
    final column = {
      for (final cell in pond.voxels)
        if (cell.x == 0 && cell.z == 0) cell.y: cell.block,
    };
    expect(column.length, 9);
    expect(column[-5], 'minecraft:clay');
    for (int y = -4; y <= 0; y++) {
      expect(column[y], 'minecraft:lava');
    }
    for (final x in [0, 4, 6, 8]) {
      final ys = pond.voxels
          .where((c) => c.x == x && c.z == 0)
          .map((c) => c.y)
          .toSet();
      expect(ys, containsAll([for (int y = -8; y <= 0; y++) y]));
    }
  });

  test(
    'biome source policies apply to the same water mask as the river map',
    () async {
      final wet = pack.write(pack.dimension, {
        ...pack.read(pack.dimension),
        'landChance': 1,
        'hydrology': {'enabled': true, 'density': 1},
      });
      final empty = wet.write('biomes/starter.json', {
        ...wet.read('biomes/starter.json'),
        'hydrologyPolicy': waterPolicies['No local sources'],
      });
      const request = MapRequest('RIVER', size: 128, x: 256, z: 256, scale: 4);
      expect((await mapOf(wet, 1337, request)).shares, isNotEmpty);
      expect((await mapOf(empty, 1337, request)).shares, isEmpty);
    },
  );

  test('child policies inherit along the selected path, using complete wetness bounds and explicit empty lists', () {
    const starter = 'biomes/starter.json', child = 'biomes/tree-line.json';
    final sample = pack
        .write(pack.dimension, {
          ...pack.read(pack.dimension),
          'hydrologyPolicy': {
            'rainfall': .8,
            'shoreBiomes': ['sandy'],
          },
        })
        .write('regions/starter.json', {
          'landBiomes': ['starter'],
          'hydrologyPolicy': {'rainfall': 1.2},
        })
        .write('regions/summer.json', {
          'landBiomes': ['starter'],
          'hydrologyPolicy': {'rainfall': 1.9},
        })
        .write(starter, {
          'children': ['tree-line'],
          'hydrologyPolicy': {
            'wetness': {'max': .35},
            'pondDensity': 2,
          },
        })
        .write(child, {
          'hydrologyPolicy': {
            'wetness': {'min': .7},
            'shoreBiomes': [],
          },
        });
    final index = inspector.index(sample);
    final a = WaterPolicy(index, child, {}),
        b = WaterPolicy(index, child, {starter: 'regions/summer.json'});
    expect(a.values['rainfall'], 1.2);
    expect(b.values['rainfall'], 1.9);
    expect(a.sources['pondDensity'], starter);
    expect(a.values['shoreBiomes'], isEmpty);
    expect(a.viaValue(starter), 'regions/starter.json');
    final h = {
      'climate': {'enabled': true},
    };
    final wet = a.at(1, h), dry = a.at(.2, h);
    expect(wet.wetness, 1);
    expect(dry.wetness, .7);
    expect(dry.drawdown, 2);
    expect(dry.rain, closeTo(.84, .001));
    expect(dry.ponds, 1.4);
  });
  test('invalid profiles, tier limits, freeboard and wetness are reported separately', () {
    final h = <String, dynamic>{
      'fluids': [
        waterFluid('water', 'water'),
        waterFluid('lava', 'lava', 'edge'),
        waterFluid('edge', 'obsidian'),
      ],
      'tiers': [
        {'minCatchment': 2, 'stepHeight': 2},
        {
          'minCatchment': 2,
          'stepHeight': 1,
          'delta': {'channels': 1},
        },
      ],
      'underground': {
        'cavePools': {
          'maxDepth': 2,
          'freeboard': [1, 2],
        },
      },
    };
    expect(activeFluids(h), {'water', 'lava'});
    final issues = waterIssues(h, {
      'fluid': 'edge',
      'wetness': {'min': .8, 'max': .4},
    });
    expect(issues, hasLength(6));
    expect(issues.join(' '), contains('freeboard'));
    expect(issues.join(' '), contains('edge'));
  });
  test(
    'schema controls pick named profiles, including deep pools and seams',
    () {
      final doc = {
        'hydrology': {
          'tiers': [
            {'fluid': 'water'},
          ],
          'fluids': [
            {'seam': 'edge'},
          ],
          'underground': {
            'cavePools': {'deepFluid': 'lava'},
          },
        },
      };
      for (final keys in [
        ['hydrology', 'tiers', 0, 'fluid'],
        ['hydrology', 'fluids', 0, 'seam'],
        ['hydrology', 'underground', 'cavePools', 'deepFluid'],
      ]) {
        expect(
          schemas.resolve(schemas.at('dimensions', doc, keys)).options!.sources.single,
          isA<LocalSource>().having((LocalSource source) => source.path, 'path', endsWith('hydrology.fluids[].name')),
        );
      }
    },
  );
  test('river sketches return water labels and respect disabled hydrology, density and scale', () async {
    const request = MapRequest('RIVER', size: 160, scale: 6);
    final empty = await mapOf(pack, 310, request);
    expect(empty.shares, isEmpty);
    final draft = pack.write(pack.dimension, {
      ...pack.read(pack.dimension),
      'hydrology': {'enabled': true, 'density': 0},
    });
    expect((await mapOf(draft, 310, request)).shares, isEmpty);
    final wet = pack.write(pack.dimension, {
      ...pack.read(pack.dimension),
      'hydrology': {'enabled': true, 'density': 1},
    });
    final sample = await mapOf(wet, 310, request);
    expect(sample.shares, isNotEmpty);
    expect(
      sample.shares.every((s) => s.subject.path.startsWith('water/')),
      isTrue,
    );
    expect(
      (await mapOf(wet, 310, const MapRequest('RIVER', size: 32, scale: 32))).shares,
      isEmpty,
    );
  });

  test(
    'region navigation uses the center sample and floors negative coordinates',
    () async {
      final map = await mapOf(pack, 42, const MapRequest('RIVER', size: 32, scale: 1, x: -512, z: 0));
      expect(map.regionAt(null), (-1, 0));
      expect(map.regionAt(const MapBounds(15, 15, 16, 16)), (-2, -1));
      expect(map.regionAt(const MapBounds(16, 16, 22, 22)), (-1, 0));
    },
  );

  test('sea assignments respect positive and negative generator heights', () async {
    for (final offset in [12,-12]) {
      final source = (Creation(Foundation.blank)
        ..name='Tide'
        ..key='tide'
        ..landShare=0
        ..low=offset
        ..high=offset).build();
      final sea=WorldHeight.read(source.read(source.dimension),source).sea;
      final grid=await mapOf(source, 1337, const MapRequest('HEIGHT',size:32));
      expect(grid.heights!.toSet(),{sea+offset});
      final region=await estimateRegion((pack:source,seed:1337,x:0,z:0),()=>true,noise:smoothNoise());
      expect(region.block(128,128,sea)=='minecraft:water',offset<0);
      expect(region.block(128,128,sea+offset),isNot('minecraft:water'));
      expect(region.block(128,128,sea+offset+1),offset<0 ? 'minecraft:water' : 'minecraft:air');
    }
  });

  for (final rx in [-1, 0]) {
    test(
      'offline channels match every mapped column in region $rx,0',
      () async {
        final draft = pack.write(pack.dimension, {
          ...pack.read(pack.dimension),
          'landChance': 1,
          'hydrologyPolicy': {'ponds': 'BLOCK', 'fluid': 'hot'},
          'hydrology': {
            'enabled': true,
            'fluids': [waterFluid('hot', 'lava')],
            'tiers': [
              {
                'name': 'major',
                'minCatchment': 0,
                'halfWidth': [10, 10],
                'depthRatio': .6,
                'inset': 1,
                'bankBand': 8,
                'materials': {
                  'shoreDepth': 3,
                  'shore': {
                    'palette': [
                      {'block': 'minecraft:red_sandstone'},
                    ],
                  },
                  'bank': {
                    'palette': [
                      {'block': 'minecraft:calcite'},
                    ],
                  },
                  'bed': {
                    'palette': [
                      {'block': 'minecraft:obsidian'},
                    ],
                  },
                },
              },
            ],
          },
        });
        final map = await mapOf(draft, 1337, MapRequest('RIVER', x: rx * 512 + 256, z: 256, size: 512, scale: 1));
        final region = await estimateRegion((
          pack: draft,
          seed: 1337,
          x: rx * 32,
          z: 0,
        ), () => true, noise: smoothNoise());
        int expected = 0, matched = 0, deep = 0, extra = 0;
        int shores = 0, banks = 0;
        for (int z = 0; z < 512; z++) {
          for (int x = 0; x < 512; x++) {
            int y = region.floor + region.height - 1;
            while (y > region.floor &&
                region.block(x, z, y) == 'minecraft:air') {
              y--;
            }
            // A higher channel supplies falling lava above the still column.
            while (y > region.floor && region.block(x,z,y)=='minecraft:lava[level=8]') {
              if (map.at(x,z) == null) fail('Unexpected fall on dry land at $x $z');
              y--;
            }
            final lava = region.block(x, z, y) == 'minecraft:lava';
            if (map.at(x, z) == null) {
              if (lava) extra++;
              if (region.block(x,z,y)=='minecraft:red_sandstone') {
                shores++;
                if (region.block(x,z,y-2)!='minecraft:red_sandstone' ||
                    region.block(x,z,y-3)=='minecraft:red_sandstone') {
                  fail('Wrong shore depth at $x, $z');
                }
              } else if (region.block(x,z,y)=='minecraft:calcite') {
                banks++;
              }
              continue;
            }
            expected++;
            final level = y;
            while (y > region.floor &&
                region.block(x, z, y) == 'minecraft:lava') {
              y--;
            }
            if (lava && region.block(x, z, y) == 'minecraft:obsidian') {
              matched++;
            }
            if (level - y == 6) deep++;
          }
        }
        expect(expected, greaterThan(0));
        expect(matched, expected);
        expect(extra, 0);
        expect(shores, greaterThan(0));
        expect(banks, greaterThan(0));
        expect(deep, greaterThan(0));
      },
    );
  }
}
