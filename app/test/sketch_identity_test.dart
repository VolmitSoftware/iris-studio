import 'dart:typed_data';

import 'package:iris_studio/bundle_io.dart';
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/host.dart';
import 'package:iris_studio/landscapes.dart';
import 'package:iris_studio/live_region.dart';
import 'package:iris_studio/noise.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/pixels.dart';
import 'package:iris_studio/region.dart';
import 'package:iris_studio/resources.dart';
import 'package:iris_studio/sketch.dart';
import 'package:iris_studio/terrain_grid.dart';
import 'package:test/test.dart';

import 'object_fixture.dart' as objects;
import 'render_scene.dart';

/// Recorded from the estimates before they were optimised. The assignment and
/// the terrain hold a RIVER map, whose labels are the feature codes of Iris.
const Map<String, String> recorded = <String, String>{
  'assignment': 'a9f69c1715a1d41a4681',
  'focus': '9d2797f8c2c17458ef14',
  'terrain': '937600e91db121592ddc',
  'volumes': '87a0cfba216db8ee9324',
};

void main() {
  final NoiseAtlas noise = NoiseAtlas(
    repositoryBundle('..', 'iris/noise'),
  );
  final LandscapeCatalog catalog = LandscapeCatalog(
    repositoryBundle('..', 'landscapes'),
  );
  Pack build(Foundation base) =>
      (Creation(base, catalog: catalog)
            ..key = 'example'
            ..name = 'Example')
          .build();
  final Pack overworld = build(Foundation.standard);

  void addMap(FrameDigest digest, WorldMap map) {
    final Pixels frame = map.image.pixels();
    digest
      ..add(frame)
      ..bytes(map.labels.buffer.asUint8List())
      ..bytes(<int>[
        for (final MapSubject s in map.subjects.values) ...s.path.codeUnits,
        ...?map.waterMaterials?.indices.buffer.asUint8List(),
      ]);
    if (map.heights case final Int16List heights) digest.words(heights);
  }

  void addVolume(FrameDigest digest, RegionVolume area) {
    final Map<String, int> ids = <String, int>{
      for (final (int i, String key) in area.palette.indexed) key: i,
    };
    final List<int> cells = <int>[];
    for (int x = 3; x < 512; x += 7) {
      for (int z = 5; z < 512; z += 7) {
        String last = '';
        for (int y = area.floor; y < area.floor + area.height; y++) {
          final String block = area.block(x, z, y);
          if (identical(block, last)) continue;
          last = block;
          cells
            ..add(y)
            ..add(ids[block]!);
        }
      }
    }
    digest
      ..words(cells)
      ..bytes(area.palette.join(' ').codeUnits);
  }

  void check(FrameDigest digest, String name) =>
      expect('$digest', recorded[name], reason: name);

  test('assignment layers at three scales', () {
    final FrameDigest digest = FrameDigest();
    for (final String layer in <String>[
      'BIOME',
      'REGION',
      'BIOME_LAND',
      'BIOME_SEA',
      'CAVE_LAND',
      'CONTINENT',
      'HEIGHT',
      'RIVER',
      'OBJECT_LOAD',
      'DECORATOR_LOAD',
      'LAYER_LOAD',
    ]) {
      for (final double scale in <double>[1, 4, 32]) {
        addMap(
          digest,
          sketch(
            overworld,
            MapRequest(layer, x: -900, z: 420, size: 96, scale: scale),
            1337,
          ),
        );
      }
    }
    expect(digest.colors.length, greaterThan(30));
    check(digest, 'assignment');
  });

  test('a focused region, a highlight, borders and shading', () {
    final FrameDigest digest = FrameDigest();
    final String region = overworld.files.keys.firstWhere(
      (String path) => path.startsWith('regions/'),
    );
    for (final MapRequest request in <MapRequest>[
      MapRequest('BIOME', size: 128, scale: 8, region: loadKey(region)),
      MapRequest('BIOME', size: 128, scale: 8, highlight: region),
      const MapRequest('BIOME', size: 128, scale: 8, borders: false),
      const MapRequest('HEIGHT', size: 128, scale: 2, shading: false),
      const MapRequest('BIOME', size: 128, scale: 2, water: false),
    ]) {
      addMap(digest, sketch(overworld, request, 99));
    }
    check(digest, 'focus');
  });

  test('terrain maps with rivers, shores and generator noise', () async {
    final FrameDigest digest = FrameDigest();
    for (final Foundation base in <Foundation>[
      Foundation.standard,
      Foundation.underworld,
    ]) {
      final Pack pack = base == Foundation.standard ? overworld : build(base);
      for (final String layer in <String>['BIOME', 'HEIGHT', 'RIVER']) {
        for (final double scale in <double>[1, 4, 32]) {
          final MapRequest request = MapRequest(
            layer,
            x: 256,
            z: -256,
            size: 128,
            scale: scale,
          );
          if (!usesTerrainGrid(pack, request)) continue;
          addMap(
            digest,
            await estimateTerrainMap(
              pack,
              1337,
              request,
              () => true,
              noise: noise,
            ),
          );
        }
      }
    }
    expect(digest.colors.length, greaterThan(500));
    check(digest, 'terrain');
  });

  test('volumes with objects, caves and channels', () async {
    final FrameDigest digest = FrameDigest();
    final Pack placed = objects
        .rule(objects.create(caves: true), density: 40)
        .preview;
    for (final RegionInput input in <RegionInput>[
      (pack: overworld, seed: 1337, x: 0, z: 0),
      (pack: overworld, seed: 99, x: -64, z: 32),
      (pack: placed, seed: 7, x: 32, z: -32),
    ]) {
      addVolume(digest, await estimateRegion(input, () => true, noise: noise));
    }
    check(digest, 'volumes');
  });
}
