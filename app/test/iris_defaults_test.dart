import 'package:iris_studio/atlas.dart';
import 'package:iris_studio/bundle_io.dart';
import 'package:iris_studio/caves.dart';
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/host.dart';
import 'package:iris_studio/iris_values.dart';
import 'package:iris_studio/landscapes.dart';
import 'package:iris_studio/materials.dart';
import 'package:iris_studio/mojang_io.dart';
import 'package:iris_studio/noise.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/population.dart';
import 'package:iris_studio/resource_render.dart';
import 'package:iris_studio/sketch.dart';
import 'package:iris_studio/terrain_grid.dart';
import 'package:iris_studio/water_config.dart';
import 'package:test/test.dart';

/// A setting that is left out draws what Iris uses for it.
Future<void> main() async {
  final Atlas atlas = await repositoryAtlas('..');
  final NoiseAtlas noise = NoiseAtlas(repositoryBundle('..', 'iris/noise'));

  test('a 3D terrain without settings', () {
    List<int> picture(Json settings) {
      const String path = 'snippet/terrain-3d/cliffs.json';
      final Pack pack = (Creation(Foundation.blank)
            ..key = 'plain'
            ..name = 'Plain')
          .build()
          .write(path, <String, dynamic>{
        'densityStyle': <String, dynamic>{'style': 'SIMPLEX'},
        ...settings,
      });
      return ResourceRenderer(pack, atlas, noise, 1337, small: true).render(path).image.pixels().rgba;
    }

    final List<int> plain = picture(<String, dynamic>{});
    expect(
      plain,
      picture(<String, dynamic>{
        'horizontalScale': IrisTerrain3D.horizontalScale,
        'amplitude': IrisTerrain3D.amplitude,
      }),
    );
    expect(plain, isNot(picture(<String, dynamic>{'horizontalScale': 128})));
    expect(plain, isNot(picture(<String, dynamic>{'amplitude': 16})));
  });

  test('a 3D terrain without a density style', () {
    List<int> picture(Json doc) {
      const String path = 'snippet/terrain-3d/cliffs.json';
      final Pack pack = (Creation(Foundation.blank)
            ..key = 'plain'
            ..name = 'Plain')
          .build()
          .write(path, doc);
      return ResourceRenderer(pack, atlas, noise, 1337, small: true).render(path).image.pixels().rgba;
    }

    final Json iris = <String, dynamic>{'seed': IrisTerrain3D.seed, 'densityStyle': IrisTerrain3D.densityStyle};
    expect(IrisTerrain3D.densityStyle['style'], 'SIMPLEX');
    expect(picture(<String, dynamic>{}), picture(iris));
    expect(
      picture(<String, dynamic>{}),
      isNot(picture(<String, dynamic>{...iris, 'densityStyle': <String, dynamic>{'style': 'IRIS'}})),
    );
    expect(picture(<String, dynamic>{}), isNot(picture(<String, dynamic>{...iris, 'seed': 1})));
  });

  group('the map of a dimension', () {
    final LandscapeCatalog catalog = LandscapeCatalog(repositoryBundle('..', 'landscapes'));
    final Pack base = (Creation(Foundation.standard, catalog: catalog)
          ..key = 'plain'
          ..name = 'Plain')
        .build();
    List<int> map(String layer, Json settings, {double scale = 4}) {
      final Pack pack = base.write(base.dimension, <String, dynamic>{...base.read(base.dimension), ...settings});
      return sketch(pack, MapRequest(layer, x: -900, z: 420, size: 96, scale: scale), 1337).image.pixels().rgba;
    }

    test('takes the wet and dry zones of Iris', () {
      List<int> zones(Json climate) => map('RIVER', <String, dynamic>{
        'hydrology': <String, dynamic>{
          'enabled': true,
          'climate': <String, dynamic>{'enabled': true, ...climate},
        },
      });
      Json style(num zoom) => <String, dynamic>{
        'style': <String, dynamic>{'style': 'SIMPLEX', 'zoom': zoom},
      };
      // Without the object Iris has a wide style. A style without a zoom has the zoom of any style.
      expect(zones(<String, dynamic>{}), zones(style(IrisHydrologyClimate.style['zoom'] as num)));
      expect(
        zones(<String, dynamic>{
          'style': <String, dynamic>{'style': 'SIMPLEX'},
        }),
        zones(style(IrisGeneratorStyle.zoom)),
      );
      expect(zones(style(IrisGeneratorStyle.zoom)), isNot(zones(<String, dynamic>{})));
    });

    test('takes every zoom that Iris takes', () {
      for (final (String key, ({num min, num max}) range) in const <(String, ({num min, num max}))>[
        ('continentZoom', IrisDimension.continentZoomRange),
        ('regionZoom', IrisDimension.regionZoomRange),
        ('biomeZoom', IrisDimension.biomeZoomRange),
      ]) {
        List<int> zoomed(num zoom) => map('BIOME', <String, dynamic>{key: zoom}, scale: 512);
        expect(zoomed(range.min), isNot(zoomed(range.min * 4)), reason: key);
        expect(zoomed(range.min), zoomed(range.min / 4), reason: key);
        expect(zoomed(range.max), zoomed(range.max * 4), reason: key);
      }
      expect(
        map('BIOME', <String, dynamic>{'continentZoom': 40}, scale: 512),
        isNot(map('BIOME', <String, dynamic>{'continentZoom': 30}, scale: 512)),
      );
    });
  });

  group('a cave sketch', () {
    List<int> cells(Json doc, {int y = 0, Json dimension = const <String, dynamic>{}}) => caveSketch(
      doc,
      <String, dynamic>{
        'dimensionHeight': <String, dynamic>{'min': -64, 'max': 256},
        'fluidHeight': 63,
        ...dimension,
      },
      CavePosition(null, y: y),
      1337,
    ).cells;
    const Json room = <String, dynamic>{'cavern': <String, dynamic>{}};

    test('takes the heights of Iris', () {
      Json depth(Json range) => <String, dynamic>{...room, 'depth': range};
      expect(
        cells(depth(<String, dynamic>{'min': 4})),
        cells(depth(<String, dynamic>{'min': 4, 'max': CaveDepth.max})),
      );
      expect(
        cells(depth(<String, dynamic>{'max': 60})),
        cells(depth(<String, dynamic>{'min': CaveDepth.min, 'max': 60})),
      );
      Json noise(Object? range) => <String, dynamic>{
        'noise': <String, dynamic>{'enabled': true, 'verticalRange': ?range},
      };
      expect(cells(noise(null)), cells(noise(IrisCaveProfile.verticalRange)));
      expect(
        cells(noise(<String, dynamic>{'min': 8})),
        cells(noise(<String, dynamic>{'min': 8, 'max': IrisRange.max})),
      );
      expect(cells(noise(<String, dynamic>{'min': 8})), isNot(cells(noise(null))));
      expect(caveHeights(null, null, -64, 256), (-64, 256));
      expect(caveHeights(null, const <String, dynamic>{}, -64, 256), (-64, 320));
      expect(caveHeights(const <String, dynamic>{}, null, -64, 256), (CaveDepth.min, CaveDepth.max));
    });

    test('takes the lava of the dimension', () {
      const Json deep = <String, dynamic>{
        ...room,
        'depth': <String, dynamic>{'min': -90, 'max': -20},
      };
      List<int> flooded(int height) => cells(deep, y: -32, dimension: <String, dynamic>{'caveLavaHeight': height});
      List<int> level(int y) => cells(<String, dynamic>{...deep, 'lavaLevel': y}, y: -32);
      expect(cells(deep, y: -32), level(-64 + IrisDimension.caveLavaHeight));
      expect(flooded(20), level(-44));
      expect(flooded(20), isNot(cells(deep, y: -32)));
    });
  });

  test('the light of a spawner', () {
    List<String> issues(Json light) =>
        populationErrors('spawners', <String, dynamic>{'allowedLightLevels': light}).toList();
    expect(issues(<String, dynamic>{'min': 20}), isEmpty);
    expect(issues(<String, dynamic>{'max': 10}), hasLength(1), reason: 'the other end is ${IrisRange.min}');
  });

  test('a palette entry without a block', () {
    expect(blockWithState(<String, dynamic>{'weight': 2}), 'minecraft:${IrisBlockData.block}');
  });

  test('an entity without a surface', () {
    List<int> card(Json doc) {
      const String path = 'entities/cow.json';
      final Pack pack = (Creation(Foundation.blank)
            ..key = 'plain'
            ..name = 'Plain')
          .build()
          .write(path, <String, dynamic>{'type': 'COW', ...doc});
      return ResourceRenderer(pack, atlas, noise, 1337, small: true).render(path).image.pixels().rgba;
    }

    expect(card(<String, dynamic>{}), card(<String, dynamic>{'surface': IrisEntity.surface}));
  });

  test('the rivers and the water of a dimension without them', () {
    for (final (int i, Json tier) in waterRows(<String, dynamic>{}, 'tiers').indexed) {
      final Json iris = IrisHydrology.tiers[i];
      expect(tier.keys, everyElement(isIn(iris.keys)));
      expect(iris.keys.toSet().difference(tier.keys.toSet()), contains('waterfallMinDrop'));
      expect(<String, dynamic>{...IrisHydrology.tiers.first, ...tier}, iris);
    }
    final Json water = waterRows(<String, dynamic>{}, 'fluids').single;
    final Json iris = IrisHydrology.fluids.single;
    expect(water['name'], iris['name']);
    Object? block(Json fluid) => (((fluid['palette'] as Json)['palette'] as List<Object?>).single! as Json)['block'];
    expect(block(water), block(iris));
  });

  test('a biome generator without heights', () async {
    Pack world(Json heights) {
      final Pack pack = (Creation(Foundation.blank)
            ..key = 'plain'
            ..name = 'Plain')
          .build();
      final String biome = pack.files.keys.firstWhere((String key) => key.startsWith('biomes/'));
      final Json doc = pack.read(biome);
      final Json link = (doc['generators'] as List<Object?>).first as Json;
      return pack.write(biome, <String, dynamic>{
        ...doc,
        'generators': <Json>[
          <String, dynamic>{'generator': link['generator'], ...heights},
        ],
      });
    }

    const MapRequest request = MapRequest('HEIGHT', x: 0, z: 0, size: 96, scale: 4);
    Future<(List<int>, List<int>)> drawn(Json heights) async {
      final Pack pack = world(heights);
      final Json dimension = pack.read(pack.dimension);
      final TerrainGrid grid = await sampleTerrainGrid(
        pack,
        1337,
        request,
        WorldHeight.read(dimension, pack),
        dimension,
        () => true,
        noise: noise,
      );
      return (sketch(pack, request, 1337).image.pixels().rgba.toList(), grid.heights.toList());
    }

    final (List<int> map, List<int> terrain) = await drawn(<String, dynamic>{});
    final (List<int> sameMap, List<int> same) = await drawn(<String, dynamic>{
      'min': IrisBiomeGeneratorLink.min,
      'max': IrisBiomeGeneratorLink.max,
    });
    expect(map, sameMap);
    expect(terrain, same);
    final (List<int> tallMap, List<int> tall) = await drawn(<String, dynamic>{'max': 48});
    expect(terrain, isNot(tall));
    expect(map, isNot(tallMap));
  });
}
