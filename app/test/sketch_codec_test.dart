import 'dart:convert';
import 'dart:typed_data';

import 'package:iris_studio/cave_water.dart';
import 'package:iris_studio/host.dart';
import 'package:iris_studio/iris_noise.dart' show NoiseProblem;
import 'package:iris_studio/land_map.dart';
import 'package:iris_studio/noise_grid.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/pixels.dart';
import 'package:iris_studio/region.dart';
import 'package:iris_studio/sketch_codec.dart';
import 'package:iris_studio/sketches.dart';
import 'package:test/test.dart';

import 'object_fixture.dart';
import 'smooth_iris.dart';
import 'water_fixture.dart';

void main() {
  final Pack pack = mixedWaterPack();
  final LocalSketches sketches = smoothSketches();

  test('a region keeps its blocks, pools and sampling mark', () async {
    final RegionSketch source = await sketches.region((pack: pack, seed: 1337, x: 0, z: 0)).result;
    final CaveWater pools = CaveWater(0, 0)..columns.addAll(<int, String>{7: 'minecraft:lava', 900: 'minecraft:water'});
    final RegionSketch result = Parcel.region(
        (volume: source.volume, pools: pools, sampled: true, missing: const <String>['terrain3D'])).toRegion();
    expect(result.sampled, isTrue);
    expect(result.missing, <String>['terrain3D']);
    expect(result.pools!.columns, pools.columns);
    expect(result.volume.palette, source.volume.palette);
    expect(result.volume.runs, source.volume.runs);
    expect(result.volume.offsets, source.volume.offsets);
    expect(result.volume.runs.buffer.lengthInBytes, lessThan(source.volume.runs.lengthInBytes * 8 ~/ 7 + 1));
  });

  test('a river map keeps pixels, labels, heights and materials', () async {
    const MapRequest request = MapRequest('RIVER', size: 128, scale: 1);
    final WorldMap source = await sketches.map(pack, 1337, request).result;
    final Parcel asked = Parcel.mapRequest(1337, request);
    expect(asked.toMapRequest().matches(request), isTrue);
    final WorldMap result = Parcel.map(source).toMap(request);
    expect(result.image.pixels().rgba, source.image.pixels().rgba);
    expect(Uint8List.sublistView(result.labels), Uint8List.sublistView(source.labels));
    expect(result.heights, source.heights);
    expect(result.waterMaterials?.palette, source.waterMaterials?.palette);
    expect(result.shares.map((Share s) => (s.subject.path, s.fraction)),
        source.shares.map((Share s) => (s.subject.path, s.fraction)));
  });

  test('the water of a map keeps its beds and banks', () {
    MapWater sent(MapWater water) {
      final Parcel parcel = Parcel.water(water);
      return Parcel(jsonDecode(jsonEncode(parcel.meta)) as Map<String, dynamic>, parcel.arrays).toWater();
    }

    const MapSubject bank = MapSubject(7, 0x123456, 'biomes/bank.json', 'Bank');
    final Int8List features = Int8List.fromList(<int>[-1, 2]);
    final Int16List heights = Int16List.fromList(<int>[dryGround, 60]);
    final Uint16List surface = Uint16List.fromList(<int>[1, 7]);
    for (final (Int16List? beds, Uint16List? biomes) in <(Int16List?, Uint16List?)>[(null, null), (heights, null), (null, surface), (heights, surface)]) {
      final MapWater water = sent((features: features, heights: beds, surface: biomes, banks: const <MapSubject>[bank]));
      expect((water.features, water.heights, water.surface), (features, beds, biomes));
      expect((water.banks.single.id, water.banks.single.color, water.banks.single.path, water.banks.single.name), (7, 0x123456, 'biomes/bank.json', 'Bank'));
    }
  });

  test('a region brings its cavities along', () async {
    final RegionSketch source = await sketches.region((pack: create(caves: true), seed: 1337, x: 0, z: 0)).result;
    final RegionVolume sent = Parcel.region(source).toRegion().volume, own = source.volume;
    expect(sent.cavities, same(sent.cavities));
    expect(sent.cavities.runs, own.cavities.runs);
    expect(sent.cavities.offsets, own.cavities.offsets);
    expect(sent.cavities.hasOpenings, own.cavities.hasOpenings);
    expect(sent.cavities.palette, own.cavities.palette);
    expect(sent.cavities.diagnosticColors, own.cavities.diagnosticColors);
    expect(sent.hasOpenings, own.hasOpenings);
  });

  test('a shaded field matches the one drawn in place', () async {
    final NoiseGrid grid = NoiseGrid(Float32List.fromList(<double>[for (int i = 0; i < 32 * 32; i++) (i * 37 % 101) / 90 - .1]), 32);
    for (final NoiseLook look in <NoiseLook>[
      (colours: NoiseColours.signed, fit: true, relief: false, turn: 0, elevation: 1),
      (colours: NoiseColours.terrain, fit: false, relief: true, turn: 3, elevation: .5),
    ]) {
      final Parcel sent = Parcel.shade(grid, look);
      expect(sent.toLook(), look);
      final Pixels image = await sketches.shade(sent.toNoise(), sent.toLook()).result;
      expect(Parcel.pixels(image).toPixels().rgba, (look.fit ? grid.fitted() : grid).image(
          colours: look.colours, relief: look.relief, turn: look.turn, elevation: look.elevation).rgba);
    }
  });

  test('files share one buffer and keep names', () {
    final Map<String, Uint8List> files = Parcel.files(pack.files).toFiles();
    expect(files.keys, pack.files.keys);
    for (final MapEntry<String, Uint8List> e in pack.files.entries) {
      expect(files[e.key], e.value);
    }
    expect(files.values.map((Uint8List b) => b.buffer).toSet(), hasLength(1));
  });

  test('a problem arrives with its place and whether it is a limit', () {
    for (final bool limit in <bool>[true, false]) {
      final Object there = Parcel.failure(NoiseProblem('dimensions/a.json', r'$.landmarks', 'Not shown', limit: limit)).toFailure();
      expect(there, isA<NoiseProblem>()
          .having((NoiseProblem it) => (it.file, it.at, it.message), 'problem', ('dimensions/a.json', r'$.landmarks', 'Not shown'))
          .having((NoiseProblem it) => it.limit, 'limit', limit));
    }
  });

  test('a cancelled sketch fails instead of publishing', () async {
    final SketchJob<RegionSketch> job = sketches.region((pack: pack, seed: 1337, x: 32, z: 0));
    job.cancel();
    await expectLater(job.result, throwsA(isA<SketchCancelled>()));
  });
}
