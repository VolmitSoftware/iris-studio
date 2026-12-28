@Timeout.factor(6)
library;

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:iris_studio/atlas.dart' show Atlas, Json;
import 'package:iris_studio/bundle_io.dart';
import 'package:iris_studio/cave_scene.dart';
import 'package:iris_studio/caves.dart';
import 'package:iris_studio/host.dart';
import 'package:iris_studio/iob.dart';
import 'package:iris_studio/iris_noise.dart';
import 'package:iris_studio/leaf_fix.dart';
import 'package:iris_studio/live_region.dart';
import 'package:iris_studio/object_build.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/pixels.dart';
import 'package:iris_studio/preview.dart' show Voxel;
import 'package:iris_studio/problem.dart';
import 'package:iris_studio/region.dart';
import 'package:iris_studio/resources.dart';
import 'package:iris_studio/schema.dart';
import 'package:iris_studio/sketch_codec.dart';
import 'package:iris_studio/sketch_server.dart';
import 'package:iris_studio/sketch_thread.dart';
import 'package:iris_studio/sketches.dart';
import 'package:test/test.dart';

import 'object_fixture.dart';
import 'smooth_iris.dart';
import 'water_fixture.dart';

Future<IrisNoise> _open() async => SmoothIris();

/// What a transfer does: the other side gets the bytes and the sender's are gone.
Parcel _transfer(Parcel parcel) {
  final Parcel copy = Parcel(jsonDecode(jsonEncode(parcel.meta)), <TypedData>[
    for (final TypedData array in parcel.arrays)
      switch (array) {
        Uint32List() => Uint32List.fromList(array),
        Int32List() => Int32List.fromList(array),
        Int16List() => Int16List.fromList(array),
        Uint16List() => Uint16List.fromList(array),
        Float32List() => Float32List.fromList(array),
        Uint8List() => Uint8List.fromList(array),
        ByteData() => ByteData.sublistView(Uint8List.fromList(Uint8List.sublistView(array))),
        _ => throw StateError('${array.runtimeType}'),
      },
  ]);
  for (final TypedData array in parcel.arrays) {
    final Uint8List bytes = array.buffer.asUint8List();
    bytes.fillRange(0, bytes.length, 0xa5);
  }
  return copy;
}

class _Wire implements SketchPort {
  final List<(String, int, Parcel)> sent = <(String, int, Parcel)>[], answered = <(String, int, Parcel)>[];
  final SketchPost _receive;
  late final SketchServer server = SketchServer((String op, int id, Parcel parcel) {
    final Parcel copy = _transfer(parcel);
    answered.add((op, id, copy));
    Timer.run(() => _receive(op, id, copy));
  }, _open, fresh: () {
    fresh++;
    return _open();
  });

  /// How often the noise code was started only to measure it.
  int fresh = 0;
  _Wire(this._receive);
  @override
  void post(String op, int id, Parcel parcel) {
    final Parcel copy = _transfer(parcel);
    sent.add((op, id, copy));
    Timer.run(() => server.receive(op, id, copy));
  }

  List<List<String>> get asked => <List<String>>[
    for (final (String op, int _, Parcel parcel) in answered)
      if (op == 'models') List<String>.from(parcel.meta['names']),
  ];
  @override
  void close() {}
}

class _Sketches {
  late _Wire wire;
  late final RemoteSketches remote = RemoteSketches(LocalSketches(_open), () {
    return SketchThread((SketchPost receive, void Function() broken) async => wire = _Wire(receive));
  });
}

Uint8List _object(String block) => encodeFixedObject(1, 1, 1, <Voxel>[(x: 0, y: 0, z: 0, block: block)]);

Pack _forest(String block) {
  final Pack pack = create().write('objects/test.iob', _object(block));
  return rule(pack, chance: 1, density: 4).draft;
}

/// A world of one region with the land of the overworld.
Pack _borrowing() {
  final Pack pack = create();
  final String region = pack.files.keys.firstWhere((String path) => path.startsWith('regions/'));
  return pack
      .write(region, <String, dynamic>{'name': 'Borrowed', 'land': <String, dynamic>{'dimension': 'minecraft:overworld'}})
      .write(pack.dimension, <String, dynamic>{...pack.read(pack.dimension), 'regions': <String>[region.substring(8, region.length - 5)]});
}

void main() {
  test('the nearest land comes from the thread', () async {
    final _Sketches s = _Sketches();
    final Pack flat = create();
    expect(await s.remote.nearestLand(flat, 7, -3, 4).result, (-3, 4));
    expect(s.wire.answered.last.$1, 'done');
  });

  test('costs arrive while they are measured, and a noise that Iris cannot run stops no other', () async {
    final _Sketches s = _Sketches();
    final Pack pack = mixedWaterPack();
    final String field = pack.files.keys.firstWhere((String f) => f.startsWith('generators/'));
    final Map<String, double?> costs = <String, double?>{};
    final List<double> progress = <double>[];
    final List<String> wanted = <String>['generators/gone.json', field, 'SIMPLEX'];
    expect(
      await s.remote.costs(pack, (wanted: wanted, all: wanted), (String source, double? cost, double done) {
        costs[source] = cost;
        progress.add(done);
      }).result,
      isTrue,
    );
    expect(costs.keys, wanted);
    expect(costs['generators/gone.json'], isNull);
    expect(progress.first, closeTo(1 / 6, .001));
    expect(progress.last, 1);
    expect(s.wire.answered.where(((String, int, Parcel) sent) => sent.$1 == 'part'), hasLength(progress.length));
  });

  test('every measurement has a fresh start of the noise code', () async {
    final _Sketches s = _Sketches();
    final Pack pack = mixedWaterPack();
    final String field = pack.files.keys.firstWhere((String f) => f.startsWith('generators/'));
    await s.remote.noise(pack, 1, NoiseRequest(field, size: 16)).result;
    expect(s.wire.fresh, 0);
    for (int i = 1; i < 3; i++) {
      await s.remote.costs(pack, (wanted: <String>[], all: <String>[]), (String source, double? cost, double done) {}).result;
      expect(s.wire.fresh, i);
    }
  });

  test('every sketch matches the one drawn on the page', () async {
    final _Sketches s = _Sketches();
    final LocalSketches local = LocalSketches(_open);
    final Pack pack = mixedWaterPack();
    final RegionInput input = (pack: pack, seed: 1337, x: 0, z: 0);
    final RegionSketch a = await s.remote.region(input).result, b = await local.region(input).result;
    expect(a.volume.runs, b.volume.runs);
    expect(a.volume.offsets, b.volume.offsets);
    expect(a.volume.palette, b.volume.palette);
    const MapRequest river = MapRequest('RIVER', size: 128, scale: 1);
    expect((await s.remote.map(pack, 1337, river).result).image.pixels().rgba,
        (await local.map(pack, 1337, river).result).image.pixels().rgba);
    final String field = pack.files.keys.firstWhere((String f) => f.startsWith('generators/'));
    final NoiseRequest request = NoiseRequest(field, size: 48);
    expect((await s.remote.noise(pack, 7, request).result).data, (await local.noise(pack, 7, request).result).data);
    s.remote.stop();
  });

  test('a region sends its land before the rest, which stays the same', () async {
    final _Sketches s = _Sketches();
    final LocalSketches local = LocalSketches(_open);
    for (final Pack pack in <Pack>[_forest('minecraft:oak_log'), mixedWaterPack(), create(caves: true)]) {
      final RegionInput input = (pack: pack, seed: 1337, x: 0, z: 0);
      final List<RegionVolume> land = <RegionVolume>[];
      final RegionSketch sketch = await s.remote.region(input, onLand: land.add).result;
      final RegionVolume plain = (await local.region(input).result).volume;
      expect(sketch.volume.palette, plain.palette);
      expect(sketch.volume.runs, plain.runs);
      expect(sketch.volume.offsets, plain.offsets);
      expect(land, isNotEmpty);
      for (final RegionVolume early in land) {
        expect((early.x, early.z, early.floor, early.height), (plain.x, plain.z, plain.floor, plain.height));
        expect(early.palette, isNot(contains('minecraft:oak_log')));
      }
    }
    final Pack bare = create(caves: true);
    final RegionInput input = (pack: bare, seed: 1337, x: 0, z: 0);
    final List<RegionVolume> land = <RegionVolume>[];
    // The first thread has kept this land and would send no outline of it.
    final _Sketches other = _Sketches();
    final RegionVolume whole = (await other.remote.region(input, onLand: land.add).result).volume;
    expect((land.first.outline, whole.outline), (true, false));
    other.remote.stop();
    int ground(RegionVolume volume, int at) {
      int y = volume.floor + volume.height - 1;
      while (volume.block(at, at, y) == 'minecraft:air') {
        y--;
      }
      return y;
    }

    for (int at = 0; at < 512; at += 37) {
      // The whole region may have a plant on top.
      final int top = ground(land.first, at);
      expect(land.first.block(at, at, top), whole.block(at, at, top), reason: 'column $at');
      expect(ground(whole, at) - top, inInclusiveRange(0, 2), reason: 'column $at');
    }
    s.remote.stop();
  });

  test('a dressed cave and the room of a biome match the ones drawn on the page', () async {
    final _Sketches s = _Sketches();
    final LocalSketches local = LocalSketches(_open);
    final Pack pack = create(caves: true);
    final CaveVolume halls = await local.cave(pack, 5, const CavePosition('caves/halls.json'), pack.read('caves/halls.json')).result;
    for (final CaveVolume? cave in <CaveVolume?>[halls, null]) {
      const CaveHome home = (biome: 'starter', region: 'starter');
      final CaveScene a = await s.remote.dress(pack, 5, cave, home: home).result;
      final CaveScene b = await local.dress(pack, 5, cave, home: home).result;
      expect((a.x, a.y, a.z), (b.x, b.y, b.z));
      expect(a.palette, b.palette);
      expect(a.blocks, b.blocks);
    }
    s.remote.stop();
  });

  test('a map leaves the tiles behind it intact', () async {
    final _Sketches s = _Sketches();
    final LocalSketches local = LocalSketches(_open);
    final Pack pack = mixedWaterPack(), other = mixedWaterPack();
    for (final (int size, double scale) in <(int, double)>[(512, 1), (256, .5), (512, 1), (256, 1)]) {
      final MapRequest request = MapRequest('RIVER', x: 256, z: 256, size: size, scale: scale);
      final WorldMap a = await s.remote.map(pack, 1337, request).result;
      final WorldMap b = await local.map(other, 1337, request).result;
      expect(a.image.pixels().rgba, b.image.pixels().rgba, reason: '$size at $scale');
      expect(a.waterMaterials!.palette, b.waterMaterials!.palette);
      expect(Uint8List.sublistView(a.waterMaterials!.indices), Uint8List.sublistView(b.waterMaterials!.indices));
      expect(a.shares.map((Share e) => (e.subject.path, e.fraction)),
          b.shares.map((Share e) => (e.subject.path, e.fraction)));
    }
    s.remote.stop();
  });

  test('a queued job keeps its pack after the page drops that revision', () async {
    final _Sketches s = _Sketches();
    const MapRequest request = MapRequest('RIVER', size: 128, scale: 1);
    final Pack pack = mixedWaterPack();
    final Future<WorldMap> slow = s.remote.map(pack, 1, request).result;
    final Future<WorldMap> queued = s.remote.map(pack, 2, request).result;
    for (int i = 0; i < 5; i++) {
      final Json dimension = pack.read(pack.dimension)..['fluidHeight'] = 70 + i;
      s.remote.map(pack.write(pack.dimension, dimension), 1, request).result.ignore();
    }
    await slow;
    expect((await queued).image.pixels().rgba,
        (await LocalSketches(_open).map(pack, 2, request).result).image.pixels().rgba);
    s.remote.stop();
  });

  test('an object replaced while a region runs reaches the next region', () async {
    final _Sketches s = _Sketches();
    final Pack oak = _forest('minecraft:oak_log'), birch = oak.write('objects/test.iob', _object('minecraft:birch_log'));
    final Future<RegionSketch> first = s.remote.region((pack: oak, seed: 1, x: 0, z: 0)).result;
    final Future<RegionSketch> second = s.remote.region((pack: birch, seed: 1, x: 0, z: 0)).result;
    expect((await first).volume.palette, contains('minecraft:oak_log'));
    final List<String> palette = (await second).volume.palette;
    expect(palette, contains('minecraft:birch_log'));
    expect(palette, isNot(contains('minecraft:oak_log')));
    final RegionSketch undone = await s.remote.region((pack: oak, seed: 1, x: 32, z: 0)).result;
    expect(undone.volume.palette, contains('minecraft:oak_log'));
    expect(s.wire.asked, hasLength(2), reason: 'undo reuses the first copy');
    s.remote.stop();
  });

  test('an object added twice after an undo is not mistaken for the first', () async {
    final _Sketches s = _Sketches();
    final Pack oak = _forest('minecraft:oak_log');
    final Pack bare = oak.remove('objects/test.iob');
    Future<List<String>> palette(Pack pack) async =>
        (await s.remote.region((pack: pack, seed: 1, x: 0, z: 0)).result).volume.palette;
    await palette(bare);
    expect(await palette(bare.write('objects/test.iob', _object('minecraft:oak_log'))), contains('minecraft:oak_log'));
    await palette(bare);
    expect(await palette(bare.write('objects/test.iob', _object('minecraft:birch_log'))), contains('minecraft:birch_log'));
    s.remote.stop();
  });

  test('a survey reads a pack for the page and makes way for the next job', () async {
    final _Sketches s = _Sketches();
    final Schemas schemas = Schemas(repositoryBundle('..', 'iris/editor'));
    final Pack pack = _forest('minecraft:oak_log');
    final SketchJob<Parcel?> dropped = s.remote.survey(pack, schemas);
    final Future<void> cancelled = expectLater(dropped.result, throwsA(isA<SketchCancelled>()));
    dropped.cancel();
    await cancelled;
    final PackInspector inspector = PackInspector(schemas);
    final SketchJob<Parcel?> survey = s.remote.survey(pack, schemas);
    await survey.result;
    await inspector.prepare(pack, survey);
    final ResourceIndex index = inspector.index(pack), plain = PackInspector(schemas).index(pack);
    expect(index.uses.keys, plain.uses.keys);
    expect(index.exportErrors, plain.exportErrors);
    expect(index.warnings, plain.warnings);
    s.remote.stop();
  });

  test('object files stay below the limit, oldest first', () {
    final ObjectStore store = ObjectStore(limit: 100);
    store.add('a', 1, Uint8List(40));
    store.add('b', 1, Uint8List(40));
    expect(store.take('a', 1), hasLength(40));
    store.add('c', 1, Uint8List(40));
    expect(store.bytes, 80);
    expect(store.take('b', 1), isNull);
    expect(store.take('a', 1), hasLength(40));
    expect(store.take('a', 2), isNull);
    store.add('big', 1, Uint8List(101));
    expect(store.bytes, lessThanOrEqualTo(100));
  });

  test('stored objects do not hold on to the message they came in', () {
    final Uint8List message = Uint8List(1000);
    final ObjectStore store = ObjectStore(limit: 100);
    store.add('a', 0, Uint8List.sublistView(message, 0, 10));
    expect(store.take('a', 0)!.buffer.lengthInBytes, 10);
  });

  test('chests come from the thread as from the page, and so does their problem', () async {
    final _Sketches s = _Sketches();
    Pack table(int rarity) => create().write('loot/barn.json', <String, Object>{
      'loot': <Object>[<String, Object>{'type': 'bread'}, <String, Object>{'type': 'egg', 'rarity': rarity}],
    });
    final Int32List there = await s.remote.chests(table(3), 'loot/barn.json', 0, 300, const <int>[1, 16]).result;
    expect(there, await LocalSketches(_open).chests(table(3), 'loot/barn.json', 0, 300, const <int>[1, 16]).result);
    expect(there.sublist(54), <int>[300, 100]);
    await expectLater(s.remote.chests(table(0), 'loot/barn.json', 0, 300, const <int>[]).result,
        throwsA(isA<NoiseProblem>().having((NoiseProblem it) => it.trail, 'trail', <Object>['loot', 1, 'rarity'])));
    s.remote.stop();
  });

  test('land from another dimension reaches a thread once, until the sketches stop', () async {
    final _Sketches s = _Sketches();
    final List<String> asked = <String>[];
    List<String> biomes = <String>['minecraft:plains'];
    s.remote.lands = (String file) async {
      asked.add(file);
      return landFile(biomes);
    };
    Pack pack = _borrowing();
    Future<Iterable<String>> paths(int x) async => (await s.remote.map(pack, 1337, MapRequest('BIOME', x: x, z: 0, size: 32, scale: 4)).result)
        .shares.map((Share share) => share.subject.path);
    expect(await paths(0), <String>['biomes/minecraft:plains.json']);
    expect(await paths(4096), <String>['biomes/minecraft:plains.json']);
    expect(asked.toSet(), <String>{'land/minecraft/overworld.land'});
    final int threads = asked.length;

    biomes = <String>['minecraft:desert'];
    pack = History(pack).reland(1).$1.current;
    expect(await paths(0), <String>['biomes/minecraft:desert.json']);
    expect(asked, hasLength(greaterThan(threads)));
  });

  test('a map says why the land of its region is not there', () async {
    final _Sketches s = _Sketches();
    Future<void> fails(String reason) => expectLater(
        s.remote.map(_borrowing(), 1337, const MapRequest('BIOME', x: 0, z: 0, size: 32, scale: 4)).result,
        throwsA(predicate((Object error) => problemText(error).contains(reason))));
    s.remote.lands = (String file) async => throw StateError('No connection');
    await fails('No connection');
    s.remote.lands = (String file) async => null;
    await fails('The dimension trial has no land of minecraft:overworld');
  });

  test('a failed sketch keeps the text of its problem', () async {
    final _Sketches s = _Sketches();
    final Pack pack = create();
    await expectLater(s.remote.noise(pack, 1, const NoiseRequest('generators/missing.json', size: 16)).result,
        throwsA(isNotNull));
    s.remote.stop();
  });

  test('caves keep their cells, biomes and density', () async {
    final _Sketches s = _Sketches();
    final Pack pack = create();
    for (final String name in <String>['Pillar halls', 'Noise network']) {
      final Json doc = <String, dynamic>{...caveTemplates[name]!, 'biome': 'deep'};
      for (final CavePosition at in const <CavePosition>[
        CavePosition('caves/a.json', x: 3, y: -20, z: 9, offset: 4),
        CavePosition.open('caves/a.json', offset: 4),
      ]) {
        final CaveVolume a = await s.remote.cave(pack, 5, at, doc).result;
        final CaveVolume b = await smoothSketches().cave(pack, 5, at, doc).result;
        expect(a.cells, b.cells);
        expect(a.labels, b.labels);
        expect(a.density, b.density);
        expect((a.x, a.y, a.z, a.seed, a.ground), (b.x, b.y, b.z, b.seed, b.ground));
        expect(a.biomes, b.biomes);
      }
      expect((await s.remote.cavePicture(pack, 5, 'caves/a.json', doc, 88).result)!.rgba,
          (await smoothSketches().cavePicture(pack, 5, 'caves/a.json', doc, 88).result)!.rgba);
    }
    final Json solid = <String, dynamic>{'cavern': <String, dynamic>{'coverage': 0}};
    expect(await s.remote.cavePicture(pack, 5, 'caves/a.json', solid, 88).result, isNull);
    s.remote.stop();
  });

  test('object jobs answer as the page does', () async {
    final _Sketches s = _Sketches();
    final LocalSketches local = LocalSketches(_open);
    final Uint8List object = encodeFixedObject(1, 2, 1, <Voxel>[
      (x: 0, y: -1, z: 0, block: 'minecraft:stone'), (x: 0, y: 0, z: 0, block: 'minecraft:poppy'),
    ]);
    final Uint8List before = Uint8List.fromList(object);
    final Atlas atlas = Atlas(repositoryBundle('..', 'iris/shapes'), const <String, Uint8List>{}, sourceLabel: ''),
        other = atlas.withImages(const <String, Uint8List>{}, sourceLabel: 'other');
    final Pixels page = (await local.objectPicture(object, atlas, 64).result)!;
    for (final Atlas each in <Atlas>[atlas, atlas, other]) {
      expect((await s.remote.objectPicture(object, each, 64).result)!.rgba, page.rgba);
    }
    expect(s.wire.sent.where(((String, int, Parcel) message) => message.$1 == 'atlas'), hasLength(2));
    expect(await s.remote.objectPicture(encodeFixedObject(1, 1, 1, const <Voxel>[]), atlas, 64).result, isNull);

    final Uint8List schematic = await s.remote.schematic(object).result;
    final ObjectBuild build = await s.remote.build('a.schem', schematic, air: false).result;
    expect(build.states, <String, int>{'minecraft:stone': 1, 'minecraft:poppy': 1});
    expect(build.object, (await local.build('a.schem', schematic, air: false).result).object);
    expect((await s.remote.build('a.schem', schematic, air: false, renamed: const <String, String>{'minecraft:poppy': 'minecraft:rose'}).result).states,
        <String, int>{'minecraft:stone': 1, 'minecraft:rose': 1});
    await expectLater(s.remote.build('a.schem', object, air: false).result, throwsFormatException);

    final Uint8List tree = encodeFixedObject(32, 8, 1, <Voxel>[
      for (int y = 0; y < 3; y++) (x: 0, y: y, z: 0, block: 'minecraft:oak_log[axis=y]'),
      (x: 8, y: 2, z: 0, block: 'minecraft:oak_leaves[distance=7,persistent=true,waterlogged=false]'),
    ]);
    final LeafFix fixed = await s.remote.leaves('trees/a', tree, 12).result, onPage = await local.leaves('trees/a', tree, 12).result;
    expect(fixed.needed, isTrue);
    expect(fixed.counts, onPage.counts);
    expect(fixed.object, onPage.object);
    final LeafFix kept = await s.remote.leaves('trees/a', tree, 3).result;
    expect((kept.needed, kept.unreached, kept.left), (false, 1, 1));
    // The whole file does not come back for nothing.
    expect(kept.object, same(tree));
    expect(object, before);
    s.remote.stop();
  });

  test('a variant asks for the objects it builds in and says what it read', () async {
    final _Sketches s = _Sketches();
    final Pack pack = create().write('objects/test.iob', _object('minecraft:gold_block')).write('procedural/hut.json', <String, dynamic>{
      'materials': <dynamic>[<String, dynamic>{'role': 'wall', 'palette': <String, dynamic>{'palette': <dynamic>[<String, dynamic>{'block': 'minecraft:stone'}]}}],
      'parts': <dynamic>[<String, dynamic>{'object': <String, dynamic>{'place': <dynamic>['test']}}],
    });
    final SketchJob<Uint8List> job = s.remote.variant(pack, 'procedural/hut.json', 0);
    expect(objectBlocks(await job.result), <String>['minecraft:gold_block']);
    expect(s.wire.asked, <List<String>>[<String>['objects/test.iob']]);
    expect(job.inputs!.matches(pack.write('biomes/other.json', <String, dynamic>{})), isTrue);
    expect(job.inputs!.matches(pack.write('objects/test.iob', _object('minecraft:stone'))), isFalse);
    s.remote.stop();
  });
}
