import 'dart:typed_data';

import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/bundle_io.dart';
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/host.dart';
import 'package:iris_studio/iris_options.dart';
import 'package:iris_studio/noise.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/sketch.dart';
import 'package:iris_studio/terrain_grid.dart';
import 'package:iris_studio/water_sketch.dart';
import 'package:test/test.dart';

void main() {
  final noise = NoiseAtlas(repositoryBundle('..', 'iris/noise'));
  Creation draft() => Creation(Foundation.blank)
    ..name = 'Height study'
    ..key = 'study'
    ..low = 24
    ..high = 108;
  test(
    'bank slope, shore depth and width stay in blocks at each zoom',
    () async {
      const size = 320;
      final course = WaterSketch({}).column(
        {},
        {
          'bankBand': 64,
          'bankStyle': 'LINEAR',
          'materials': {
            'bank': {
              'palette': [
                {'block': 'dirt'},
              ],
            },
            'shore': {
              'palette': [
                {'block': 'sand'},
              ],
            },
            'shoreDepth': 4,
          },
        },
        HydrologyFeatures.stream,
        3,
      );
      final cells = List<WaterColumn?>.filled(size * size, null);
      for (int i = 0; i < size; i++) {
        cells[i * size] = course;
      }
      for (final scale in [.25, .5, 1.0, 2.0]) {
        final heights = Int32List(cells.length)..fillRange(0, cells.length, 84);
        final coats = Uint8List(cells.length);
        await sketchBanks(
          cells,
          Int32List(cells.length)..fillRange(0, cells.length, 20),
          heights,
          {
            'deformation': {'bankSlope': 1},
          },
          () => true,
          scale: scale,
          paint: (i, palette, depth) => coats[i] = depth,
        );
        for (int x = 2; x <= 68; x += 2) {
          final i = size + (x / scale).round();
          expect(heights[i], 20 + x.clamp(0, 64), reason: 'X $x zoom $scale');
          expect(
            coats[i],
            x <= 2
                ? 4
                : x <= 64
                ? 1
                : 0,
          );
        }
      }
    },
  );

  test('the land has its slopes at each zoom', () async {
    final Pack pack = (Creation(Foundation.standard)
          ..name = 'Zoom study'
          ..key = 'study')
        .build();
    for (final bool rivers in const <bool>[true, false]) {
      final Json dimension = pack.read(pack.dimension);
      final Pack drawn = pack.write(pack.dimension, <String, dynamic>{
        ...dimension,
        'hydrology': <String, dynamic>{...?(dimension['hydrology'] as Json?), 'enabled': rivers},
      });
      for (final double scale in const <double>[.25, .5, 1, 2, 4, 8, 16, 32, 64]) {
        final TerrainGrid grid = await sampleTerrainGrid(drawn, 1337, MapRequest('BIOME', x: 256, z: -256, size: 128, scale: scale), WorldHeight.read(drawn.read(drawn.dimension), drawn),
            drawn.read(drawn.dimension), () => true, noise: noise);
        expect(grid.heights.length, 128 * 128, reason: 'scale $scale, rivers $rivers');
      }
    }
  });

  test('no thin line of beach follows the steps of nearly level land', () async {
    final Pack pack = (draft()
          ..low = 1
          ..high = 9
          ..landShare = .6
          ..customCoast = true)
        .build();
    final Json dimension = pack.read(pack.dimension);
    int thin = 0, beach = 0;
    for (final int seed in const <int>[1337, 42, 7]) {
      final TerrainGrid grid = await sampleTerrainGrid(pack, seed, const MapRequest('BIOME', x: 256, z: 256, size: 512, scale: 1),
          WorldHeight.read(dimension, pack), dimension, () => true, noise: noise);
      bool shore(int i) => grid.subjects[grid.surface[i]]!.path == 'biomes/coast/shore.json';
      for (int i = 0; i < 512 * 512; i++) {
        final int x = i % 512, z = i ~/ 512;
        if (x < 4 || z < 4 || x > 507 || z > 507 || !shore(i)) continue;
        beach++;
        if (!shore(i - 4) && !shore(i + 4) || !shore(i - 4 * 512) && !shore(i + 4 * 512)) thin++;
      }
    }
    expect(beach, greaterThan(3000));
    expect(thin / beach, lessThan(.075));
  });

  test('neighbouring regions agree on the ground along their border', () async {
    final Pack pack = draft().build();
    final Json dimension = pack.read(pack.dimension);
    Future<TerrainGrid> at(int x) => sampleTerrainGrid(pack, 1337, MapRequest('HEIGHT', x: x, z: 256, size: 512, scale: 1),
        WorldHeight.read(dimension, pack), dimension, () => true, noise: noise);
    final TerrainGrid west = await at(256), east = await at(768), across = await at(512);
    for (int z = 0; z < 512; z++) {
      for (int x = 0; x < 512; x++) {
        final int here = across.heights[z * 512 + x];
        final int there = x < 256 ? west.heights[z * 512 + x + 256] : east.heights[z * 512 + x - 256];
        if (here != there) fail('Height $here is $there in its own region at ${x + 256} $z');
      }
    }
  });

  test(
    'fractional zoom aligns the tiled terrain with Rivers at every seam',
    () async {
      final source = draft().build();
      final pack = source.write(source.dimension, {
        ...source.read(source.dimension),
        'hydrology': {
          'enabled': true,
          'density': 1,
          'climate': {'enabled': false},
          'underground': {
            for (final name in ['seaInlets', 'grottos', 'sinkingRivers']) name: {'enabled': false},
          },
        },
      });
      const r = MapRequest('RIVER', x: -256, z: 256, size: 256, scale: 1.45);
      final rivers = sketch(pack, r, 1337, styles: noise);
      final dim = pack.read(pack.dimension);
      final grid = await sampleTerrainGrid(
        pack,
        1337,
        r,
        WorldHeight.read(dim, pack),
        dim,
        () => true,
        noise: noise,
      );
      expect(rivers.shares, isNotEmpty);
      for (int i = 0; i < grid.courses.length; i++) {
        if (grid.courses[i]?.feature.code !=
            rivers.at(i % r.size, i ~/ r.size)?.id) {
          fail('Channel mismatch at pixel $i');
        }
      }
    },
  );

  test('generator seed edits survive export, preserve layer offsets and change terrain', () async {
    final design = draft();
    const path = 'generators/terrain.json';
    final first = design.build();
    design.seed = 12345;
    final second = Pack.unzip(design.build().zip());
    expect(first.read(path)['composite'], second.read(path)['composite']);
    expect(second.read(path)['seed'], 12345);
    const request = MapRequest(
      'HEIGHT',
      size: 128,
      x: -67,
      z: 509,
      scale: 1.45,
    );
    final a = await estimateTerrainMap(
      first,
      1337,
      request,
      () => true,
      noise: noise,
    );
    final b = await estimateTerrainMap(
      second,
      1337,
      request,
      () => true,
      noise: noise,
    );
    expect(a.heights, isNot(orderedEquals(b.heights!)));
    final again = await estimateTerrainMap(
      first,
      1337,
      request,
      () => true,
      noise: noise,
    );
    expect(again.heights, orderedEquals(a.heights!));
    expect(again.image.pixels().rgba, orderedEquals(a.image.pixels().rgba));
  });

  test('changing the camera interrupts the terrain calculation', () async {
    var calls = 0;
    await expectLater(
      estimateTerrainMap(
        draft().build(),
        1337,
        const MapRequest('HEIGHT', size: 512),
        () => ++calls < 3,
        noise: noise,
      ),
      throwsFormatException,
    );
    expect(calls, 3);
  });
}
