import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/iris_noise.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio_desktop/process_noise.dart';

import '../../app/test/smooth_iris.dart';
import 'smooth_maps.dart';

const NoiseArea _area = NoiseArea(x: -37.5, z: 1200, step: 4, width: 19, height: 11, column: 9, row: 5);

void main() {
  final Pack pack = (Creation(Foundation.standard)
        ..key = 'test'
        ..name = 'Test')
      .build();
  final String dimension = pack.dimension.substring('dimensions/'.length, pack.dimension.length - '.json'.length);
  final String generator = pack.files.keys.firstWhere((String path) => path.startsWith('generators/')).split('/').last.split('.').first;
  late SmoothMaps process;
  late IrisPack asked, direct;

  void give(IrisPack to) => pack.files.forEach((String path, Uint8List text) {
        if (IrisNoise.reads(path)) to.put(path, text);
      });
  setUp(() {
    process = SmoothMaps();
    asked = ProcessNoise((int pack, Uint8List line) {
      final String? answer = process.answer(line);
      return answer == null ? Uint8List(0) : latin1.encode(answer);
    }, 512).pack();
    direct = SmoothIris().pack();
    <IrisPack>[asked, direct].forEach(give);
  });

  Float32List rows(IrisField field, [double? y]) {
    final Float32List values = Float32List(4 * _area.width);
    field.fill(values, _area, 3, 7, y);
    return values;
  }

  test('a noise from the process is the noise of Iris', () {
    for (final (NoiseKind kind, Object source) in <(NoiseKind, Object)>[
      (NoiseKind.generator, generator),
      (NoiseKind.generator, pack.read('generators/$generator.json')),
      (NoiseKind.style, 'SIMPLEX'),
      (NoiseKind.style, <String, dynamic>{'style': 'CELLULAR', 'zoom': 2}),
    ]) {
      final IrisField here = asked.open(kind, source, -9007199254740991), there = direct.open(kind, source, -9007199254740991);
      expect(here.volume, there.volume);
      expect(rows(here), rows(there));
      expect(rows(here, 40), rows(there, 40));
      final Float64List places = Float64List.fromList(<double>[1.5, -2, 30, 1e6, 77, 0]);
      final Float32List one = Float32List(2), other = Float32List(2);
      here.read(one, places);
      there.read(other, places);
      expect(one, other);
    }
  });

  test('a world from the process has its lists and its ground', () {
    final IrisWorld here = asked.world(dimension, 1337), there = direct.world(dimension, 1337);
    expect((here.bottom, here.top, here.fluid, here.bendStep), (there.bottom, there.top, there.fluid, there.bendStep));
    expect(<List<String>>[here.regions, here.biomes, here.missing], <List<String>>[there.regions, there.biomes, there.missing]);
    Map<Ground, TypedData> ground(IrisWorld world, List<Ground> wanted) {
      final Map<Ground, TypedData> rows = <Ground, TypedData>{for (final Ground it in wanted) it: it.rows(4 * _area.width)};
      world.fill(rows, _area, 3, 7);
      return rows;
    }

    // The order of the request does not matter.
    for (final List<Ground> wanted in <List<Ground>>[Ground.values, <Ground>[Ground.surface, Ground.height], <Ground>[Ground.cave]]) {
      expect(ground(here, wanted), ground(there, wanted));
    }
  });

  test('solid ground and ores from the process are those of Iris', () {
    for (final String biome in pack.files.keys.where((String path) => path.startsWith('biomes/'))) {
      final Uint8List shaped = utf8.encode(jsonEncode(<String, dynamic>{...pack.read(biome), 'terrain3D': <String, dynamic>{'amplitude': 40}}));
      asked.put(biome, shaped);
      direct.put(biome, shaped);
    }
    final IrisWorld here = asked.world(dimension, 1337), there = direct.world(dimension, 1337);
    final Int32List ground = here.solids(-40, 1200, 100, 3);
    expect(ground, there.solids(-40, 1200, 100, 3));
    expect(ground.length, greaterThan(100 * 3 * 3), reason: 'some columns have a gap');
    final List<Json> rows = <Json>[
      <String, dynamic>{'threshold': 1, 'range': <String, dynamic>{'min': 0, 'max': 9}},
      <String, dynamic>{'threshold': .5, 'range': <String, dynamic>{'min': 5, 'max': 90}},
    ];
    final Int32List places = Int32List.fromList(<int>[
      for (int y = 0; y < 100; y++) ...<int>[-7 * y, 1200 + y, y],
    ]);
    final Int32List ores = asked.ores(rows, 1337).read(places);
    expect(ores, direct.ores(rows, 1337).read(places));
    expect(ores.toSet(), containsAll(<int>[-1, 0, 1]));
  });

  test('land from another dimension has the colors and the blocks of Iris', () {
    final String region = '${(pack.read(pack.dimension)['regions'] as List<dynamic>).first}';
    for (final IrisPack each in <IrisPack>[asked, direct]) {
      each
        ..put('dimensions/$dimension.json', utf8.encode('{"regions": ["$region", "plain"]}'))
        ..put('regions/plain.json', utf8.encode('{"landBiomes": []}'))
        ..put('regions/$region.json', utf8.encode('{"land": {"dimension": "minecraft:overworld"}}'))
        ..put('land/minecraft/overworld.land', landFile(<String>['minecraft:plains', 'minecraft:ocean']));
    }
    final IrisWorld here = asked.world(dimension, 1337), there = direct.world(dimension, 1337);
    expect((here.bendStep, there.bendStep), (4, 4));
    expect(here.colors, there.colors);
    expect(here.colors.where((String color) => color.isNotEmpty), hasLength(2));
    final Set<String> grounds = <String>{};
    for (int x = -2000; x < 2000; x += 100) {
      expect(here.ground(x, 70), there.ground(x, 70));
      grounds.add(here.ground(x, 70).join(' '));
    }
    expect(grounds.length, greaterThan(1));
  });

  test('a cave from the process is the cave of Iris', () async {
    const Json hall = <String, dynamic>{
      'biome': 'höhle',
      'cavern': <String, dynamic>{'pillars': <String, dynamic>{'biome': 'skin'}},
    };
    const Json network = <String, dynamic>{'noise': <String, dynamic>{'enabled': true}};
    const BlockBox box = BlockBox(-9, -60, 1200, width: 7, height: 5, depth: 3, step: 4);
    for (final Json design in <Json>[hall, network]) {
      IrisCarving open(IrisPack pack) => pack.cave(design, key: 'deep/hall', dimension: dimension, seed: -9007199254740991, offset: 3, ground: 77);
      final IrisCarving here = open(asked), there = open(direct);
      expect((here.seed, here.dense), (there.seed, there.dense));
      expect(here.biomes, there.biomes);
      Future<void> same() async {
        final CaveBlocks one = (await here.blocks(box, () => true, density: here.dense))!, other = (await there.blocks(box, () => true, density: there.dense))!;
        expect(one.cells, other.cells);
        expect(one.density, other.density);
      }

      await same();
      process.end();
      await same();
      expect(await here.blocks(box, () => false), isNull);
    }
    expect(() => asked.cave(const <String, dynamic>{}, key: '', dimension: dimension, seed: 1, ground: 77), throwsA(isA<NoiseProblem>()));
  });

  test('a problem keeps its file, its place and its reason', () {
    asked.put('generators/$generator.json', utf8.encode('{"composite": [{"style": "NÖ"}]}'));
    expect(
      () => asked.open(NoiseKind.generator, generator, 1),
      throwsA(isA<NoiseProblem>()
          .having((NoiseProblem it) => it.file, 'file', 'generators/$generator.json')
          .having((NoiseProblem it) => it.at, 'at', r'$.composite[0].style')
          .having((NoiseProblem it) => it.message, 'message', 'Style NÖ is unknown')
          .having((NoiseProblem it) => it.limit, 'limit', isFalse)),
    );
    asked.put('generators/$generator.json', utf8.encode('{"composite": [{"imageMap": {}}]}'));
    expect(() => asked.open(NoiseKind.generator, generator, 1), throwsA(isA<NoiseProblem>().having((NoiseProblem it) => it.limit, 'limit', isTrue)));
  });

  test('the process gets a file once and then its changes', () {
    asked.world(dimension, 1);
    final int all = process.iris.put.length;
    expect(all, greaterThan(3));
    asked.world(dimension, 2);
    expect(process.iris.put, hasLength(all));
    asked.put('regions/new.json', utf8.encode('{}'));
    final int revision = asked.world(dimension, 2).revision;
    expect(process.iris.put.skip(all), <String>['regions/new.json']);
    expect(asked.world(dimension, 2).revision, revision);
  });

  test('the chests of the process are those of Iris', () {
    final Uint8List table = utf8.encode('{"loot": [{"type": "bread"}, {"type": "EGG", "rarity": 4, "maxAmount": 90}]}');
    expect(() => asked.chests('barn', 0, 1, const <int>[]), throwsA(isA<NoiseProblem>()));
    for (final IrisPack pack in <IrisPack>[asked, direct]) {
      pack.put('loot/barn.json', table);
    }
    final Int32List here = asked.chests('barn', 3, 43, const <int>[64, 16]);
    expect(here, direct.chests('barn', 3, 43, const <int>[64, 16]));
    expect(here.sublist(54), <int>[40, 10]);
    expect(here, contains(16));
    process.end();
    expect(asked.chests('barn', 3, 43, const <int>[64, 16]), here);
  });

  test('the next process gets the pack again', () {
    final IrisField field = asked.open(NoiseKind.generator, generator, 5);
    final IrisWorld world = asked.world(dimension, 5);
    final Float32List before = rows(field);
    final int revision = world.revision, files = process.iris.put.length;
    process.end();
    expect(rows(field), before);
    expect(process.iris.put, hasLength(2 * files));
    final Float32List heights = Float32List(4 * _area.width), same = Float32List(heights.length);
    world.fill(<Ground, TypedData>{Ground.height: heights}, _area, 3, 7);
    direct.world(dimension, 5).fill(<Ground, TypedData>{Ground.height: same}, _area, 3, 7);
    expect(heights, same);
    expect(asked.world(dimension, 5).revision, isNot(revision));
  });

  test('a process that does not come back is an error', () {
    final IrisPack gone = ProcessNoise((int pack, Uint8List line) => Uint8List(0), 0).pack();
    expect(() => gone.open(NoiseKind.style, 'SIMPLEX', 1), throwsStateError);
  });

  test('a line names its pack', () {
    final String line = process.answer(ProcessNoise.forget(70000))!;
    expect(line, startsWith(ProcessNoise.reply));
    expect(ProcessNoise.packOf(line), 70000);
    expect(process.packs, 0);
  });
}
