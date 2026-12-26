import 'dart:typed_data';

import 'package:iris_studio/creation.dart';
import 'package:iris_studio/iris_noise.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/pack_noise.dart';
import 'package:test/test.dart';

import 'smooth_iris.dart';

/// [pack] with the land of the overworld in its first region.
Pack _borrowing(Pack pack) {
  final String region = pack.files.keys.firstWhere((String path) => path.startsWith('regions/'));
  return pack.write(region, <String, dynamic>{'name': 'Borrowed', 'land': <String, dynamic>{'dimension': 'minecraft:overworld'}});
}

void main() {
  late SmoothIris iris;
  late PackNoise noise;
  late Pack pack;
  setUp(() {
    iris = SmoothIris();
    noise = PackNoise(iris);
    pack = (Creation(Foundation.overworld)
          ..key = 'test'
          ..name = 'Test')
        .build();
  });
  String first(String folder) => pack.files.keys.firstWhere((String path) => path.startsWith(folder));

  test('a problem leads to its place in the file', () {
    List<Object> trail(String at) => NoiseProblem('', at, '').trail;
    expect(trail(r'$.composite[2].style'), <Object>['composite', 2, 'style']);
    expect(trail(r"$['odd.key'][0].min"), <Object>['odd.key', 0, 'min']);
    expect(trail(r'$'), isEmpty);
    expect(trail(''), isEmpty);
  });

  test('Iris gets the files that it reads, once, and then only changes', () {
    noise.land(pack, 1);
    expect(iris.put.toSet(), pack.files.keys.where(IrisNoise.reads).toSet());
    expect(iris.put, hasLength(iris.put.toSet().length));
    expect(iris.put.any((String path) => path.startsWith('objects/')), isFalse);

    iris.put.clear();
    noise.land(pack.write('pack.json', <String, dynamic>{'name': 'Other'}), 1);
    expect(iris.put, isEmpty);
    final String region = first('regions/');
    noise.land(pack.write(region, <String, dynamic>{...pack.read(region), 'name': 'Other'}), 1);
    expect(iris.put, <String>[region]);
    expect(iris.packs, 1);
  });

  test('land stays while an edit does not change it', () {
    final Land land = noise.land(pack, 1);
    final String region = first('regions/'), generator = first('generators/');
    expect(noise.land(pack.write(region, <String, dynamic>{...pack.read(region), 'name': 'Other'}), 1), same(land));
    expect(noise.land(pack.write(generator, <String, dynamic>{...pack.read(generator), 'zoom': 9}), 1), isNot(same(land)));
    expect(noise.land(pack, 2), isNot(same(land)));
  });

  test('a field is opened again only after its files changed', () {
    final String generator = first('generators/'), key = generator.split('/').last.split('.').first;
    final IrisField field = noise.field(pack, NoiseKind.generator, key, 5);
    final String biome = first('biomes/');
    final Pack named = pack.write(biome, <String, dynamic>{...pack.read(biome), 'name': 'Other'});
    expect(noise.field(named, NoiseKind.generator, key, 5), same(field));
    expect(noise.field(named, NoiseKind.generator, key, 6), isNot(same(field)));
    final Pack edited = named.write(generator, <String, dynamic>{...pack.read(generator), 'zoom': 9});
    expect(noise.field(edited, NoiseKind.generator, key, 5), isNot(same(field)));
  });

  test('land from another dimension comes once, before Iris opens the world', () async {
    final Pack borrowing = _borrowing(pack);
    expect(() => noise.land(borrowing, 1), throwsA(isA<NoiseProblem>()));
    final List<String> asked = <String>[];
    Future<Uint8List?> source(String file) async {
      asked.add(file);
      return landFile(<String>['minecraft:snowy_plains', 'sky:deep/isle']);
    }

    await noise.borrow(pack, source);
    expect(asked, isEmpty);
    await noise.borrow(borrowing, source);
    await noise.borrow(borrowing, source);
    expect(asked, <String>['land/minecraft/overworld.land']);
    final Land land = noise.land(borrowing, 1);
    expect(land.world.biomes, contains('minecraft:snowy_plains'));
    expect(land.read(borrowing, 'biomes/minecraft:snowy_plains.json')['name'], 'Snowy plains');
    expect(land.read(borrowing, 'biomes/sky:deep/isle.json')['name'], 'Deep isle');
    expect(land.read(borrowing, 'biomes/minecraft:snowy_plains.json')['color'], startsWith('#'));
    final String own = first('biomes/');
    expect(land.read(borrowing, own), pack.read(own));
  });

  test('land that changed comes again, and land that is gone goes', () async {
    List<String> biomes = <String>['minecraft:plains'];
    Future<Uint8List?> source(String file) async => biomes.isEmpty ? null : landFile(biomes);
    Pack borrowing = _borrowing(pack);
    await noise.borrow(borrowing, source);
    expect(noise.land(borrowing, 1).world.biomes, contains('minecraft:plains'));

    biomes = <String>['minecraft:desert'];
    borrowing = History(borrowing).reland(1).$1.current;
    await noise.borrow(borrowing, source);
    expect(noise.land(borrowing, 1).world.biomes, contains('minecraft:desert'));

    biomes = const <String>[];
    borrowing = History(borrowing).reland(2).$1.current;
    await noise.borrow(borrowing, source);
    expect(() => noise.land(borrowing, 1), throwsA(isA<NoiseProblem>()));
  });

  test('land that nobody has is asked for again', () async {
    int asked = 0;
    Future<Uint8List?> nothing(String file) async {
      asked++;
      return null;
    }

    await noise.borrow(_borrowing(pack), nothing);
    await noise.borrow(_borrowing(pack), nothing);
    expect(asked, 2);
  });

  test('Iris gets a loot table for its chests, without a change to the land', () async {
    final Land land = noise.land(pack, 1);
    iris.put.clear();
    Future<Int32List?> chests(Pack pack, {bool on = true}) =>
        noise.chests(pack, 'loot/deep/barn.json', 5, 1005, const <int>[], () => on);
    await expectLater(chests(pack), throwsA(isA<NoiseProblem>()));
    Pack with_(int rarity) => pack.write('loot/deep/barn.json', <String, Object>{
      'loot': <Object>[<String, Object>{'type': 'bread'}, <String, Object>{'type': 'egg', 'rarity': rarity}],
    });
    final Pack looted = with_(5);
    final Int32List first = (await chests(looted))!;
    expect(first.sublist(54), <int>[1000, 200]);
    expect(first[5 * 2], 0, reason: 'the slots are those of chest 5');
    await chests(looted);
    expect(iris.put, <String>['loot/deep/barn.json']);
    expect(noise.land(looted, 1), same(land));

    expect((await chests(with_(4)))!.last, 250);
    expect(noise.land(with_(4), 1), same(land));
    expect(await chests(looted, on: false), isNull);
    await expectLater(chests(pack), throwsA(isA<NoiseProblem>()));
  });

  test('one region alone leaves the world of the dimension open', () {
    final Land all = noise.land(pack, 1);
    final String region = all.world.regions.last;
    final Land one = noise.land(pack, 1, region: region);
    expect(one.world.regions, <String>[region]);
    expect(noise.land(pack, 1), same(all));
    expect(noise.land(pack, 1, region: region), same(one));
  });

  test('a region alone that Iris refuses names the dimension of the pack', () {
    final Pack borrowing = _borrowing(pack);
    final String region = borrowing.files.keys.firstWhere((String path) => path.startsWith('regions/')).split(RegExp('[/.]'))[1];
    final Matcher named = throwsA(isA<NoiseProblem>()
        .having((NoiseProblem problem) => problem.message, 'message', 'The dimension test has no land of minecraft:overworld')
        .having((NoiseProblem problem) => problem.file, 'file', 'regions/$region.json')
        .having((NoiseProblem problem) => problem.at, 'at', r'$.land.dimension'));
    expect(() => noise.land(borrowing, 1), named);
    expect(() => noise.land(borrowing, 1, region: region), named);
  });

  test('neighbouring cells of land are read once', () async {
    final Land land = noise.land(pack, 1);
    final LandCells here = (await land.cells(4, 0, 0, 64, () => true))!;
    final int read = iris.cells;
    final LandCells there = (await land.cells(4, 16, 0, 48, () => true))!;
    expect(iris.cells, read);
    for (int z = 0; z < 48; z += 7) {
      expect(there.heights[z * 48 + 5], here.heights[z * 64 + 21]);
      expect(there.biomes[z * 48 + 5], here.biomes[z * 64 + 21]);
    }
    expect(await land.cells(4, 999, 0, 64, () => false), isNull);
  });

  test('a reader gives the values of the field', () {
    final IrisField field = noise.field(pack, NoiseKind.style, 'SIMPLEX', 5);
    final FieldReader reader = FieldReader(field, 2);
    final Float32List one = Float32List(1);
    for (final (int i, int j, double y) in <(int, int, double)>[(3, -5, 0), (4, -5, 0), (3, -5, 12), (-40, 77, 12)]) {
      field.read(one, Float64List.fromList(<double>[i * 2, j * 2, y]));
      expect(reader.at(i, j, y), one[0]);
      expect(reader.all(Float64List.fromList(<double>[i.toDouble(), j.toDouble(), y])), one);
    }
  });

  test('a reader takes expected places in one go', () {
    final IrisField field = noise.field(pack, NoiseKind.style, 'SIMPLEX', 5);
    final List<(int, int, double)> places = <(int, int, double)>[
      for (int i = -9; i < 9; i++) (i, 3 * i, i + .5),
      (2, 2, 7), (3, 3, 7),
    ];
    final FieldReader alone = FieldReader(field, 2), told = FieldReader(field, 2);
    final List<double> values = <double>[for (final (int i, int j, double y) in places) alone.at(i, j, y)];
    told.expect(Float64List.fromList(<double>[for (final (int i, int j, double y) in places) ...<double>[i.toDouble(), j.toDouble(), y]]));
    final int read = iris.cells;
    expect(<double>[for (final (int i, int j, double y) in places) told.at(i, j, y)], values);
    expect(iris.cells, read);
  });

  test('a source names every file it reads, also the missing ones', () {
    final Pack linked = pack
        .write('generators/linked.json', <String, dynamic>{
          'composite': <Object>[
            'snippet/generator/warp',
            <String, dynamic>{'style': 'snippet/soft'},
            <String, dynamic>{'style': 'snippet/style/gone'},
          ],
        })
        .write('snippet/generator/warp.json', <String, dynamic>{
          'style': <String, dynamic>{'expression': 'swell'},
        })
        .write('snippet/style/soft.json', <String, dynamic>{'style': 'SIMPLEX'})
        .write('expressions/swell.json', <String, dynamic>{'expression': 'x + z'});
    expect(noiseFiles(linked, NoiseKind.generator, 'linked'), <String>{
      'generators/linked.json',
      'snippet/generator/warp.json',
      'expressions/swell.json',
      'snippet/style/soft.json',
      'snippet/soft.json',
      'snippet/style/gone.json',
    });
    expect(noiseFiles(linked, NoiseKind.style, 'SIMPLEX'), isEmpty);
    expect(noiseFiles(linked, NoiseKind.generator, 'nowhere'), <String>{'generators/nowhere.json'});
  });
}
