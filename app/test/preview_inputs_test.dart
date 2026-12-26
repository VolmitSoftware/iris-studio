import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:iris_studio/caves.dart';
import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/bundle_io.dart';
import 'package:iris_studio/cave_water.dart';
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/host.dart';
import 'package:iris_studio/landscapes.dart';
import 'package:iris_studio/live_geography.dart';
import 'package:iris_studio/live_region.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/preview_inputs.dart';
import 'package:iris_studio/region.dart';
import 'package:iris_studio/sketches.dart';
import 'package:test/test.dart';

import 'pack_edits.dart';
import 'smooth_iris.dart';

Pack _pack(Map<String, Object> docs) => Pack('demo', <String, Uint8List>{
  for (final MapEntry<String, Object> e in docs.entries)
    e.key: e.value is Uint8List ? e.value as Uint8List : encodeDocument(e.value),
});

void main() {

  group('recorded reads', () {
    final Pack pack = _pack(<String, Object>{
      'dimensions/demo.json': <String, Object>{
        'name': 'Demo',
        'fluidHeight': 63,
        'nested': <String, Object>{'a': 1, 'b': 2},
      },
      'biomes/plains.json': <String, Object>{'name': 'Plains', 'color': '#00ff00'},
      'objects/tree.iob': Uint8List.fromList(<int>[1, 2, 3]),
    });
    Pack with_(String path, Object value) => pack.write(path, value);
    Json dimension() => pack.read('dimensions/demo.json');

    test('only the fields that were read can invalidate a preview', () {
      final PackTrace trace = PackTrace(pack);
      expect(trace.read(trace.dimension)['fluidHeight'], 63);
      final PreviewInputs inputs = trace.inputs;
      expect(inputs.matches(pack), isTrue);
      expect(inputs.matches(with_(pack.dimension, dimension()..['name'] = 'Other')), isTrue);
      expect(inputs.matches(with_(pack.dimension, dimension()..['fluidHeight'] = 64)), isFalse);
      expect(inputs.matches(with_(pack.dimension, dimension()..remove('fluidHeight'))), isFalse);
      expect(inputs.matches(with_('biomes/plains.json', <String, Object>{})), isTrue);
      expect(inputs.matches(pack.remove(pack.dimension)), isFalse);
      expect(inputs.matches(Pack('other', pack.files)), isFalse);
    });

    test('new land from other dimensions counts for a preview of the land alone', () {
      final (History next, _) = History(pack).reland(1);
      final PackTrace all = PackTrace(pack)..useLand(), some = PackTrace(pack)..read(pack.dimension);
      expect(all.inputs.matches(pack), isTrue);
      expect(all.inputs.matches(next.current), isFalse);
      expect(some.inputs.matches(next.current), isTrue);
      expect(PreviewInputs.read(all.inputs.toJson(), pack).matches(next.current), isFalse);
    });

    test('a field that was absent counts once it appears', () {
      final PackTrace trace = PackTrace(pack);
      expect(trace.read(trace.dimension).containsKey('dimensionHeight'), isFalse);
      expect(trace.read(trace.dimension)['focus'], isNull);
      final PreviewInputs inputs = trace.inputs;
      expect(inputs.matches(with_(pack.dimension, dimension()..['focus'] = null)), isFalse);
      expect(
        inputs.matches(with_(pack.dimension, dimension()..['dimensionHeight'] = <String, int>{'min': 0})),
        isFalse,
      );
    });

    test('a missing file counts once it is added, a present one once it is gone', () {
      final PackTrace trace = PackTrace(pack);
      expect(trace.files.containsKey('caves/main.json'), isFalse);
      expect(trace.files['images/map.png'], isNull);
      expect(trace.files.containsKey('biomes/plains.json'), isTrue);
      final PreviewInputs inputs = trace.inputs;
      expect(inputs.matches(with_('caves/main.json', <String, Object>{})), isFalse);
      expect(inputs.matches(with_('images/map.png', Uint8List(4))), isFalse);
      expect(inputs.matches(with_('biomes/plains.json', <String, Object>{'name': 'New'})), isTrue);
      expect(inputs.matches(pack.remove('biomes/plains.json')), isFalse);
    });

    test('bytes, whole documents and the order of nested keys count', () {
      final PackTrace trace = PackTrace(pack);
      expect(trace.files['objects/tree.iob'], hasLength(3));
      expect(trace.read('biomes/plains.json').keys, hasLength(2));
      expect(trace.read(trace.dimension)['nested'], isA<Json>());
      final PreviewInputs inputs = trace.inputs;
      expect(inputs.matches(with_('objects/tree.iob', Uint8List.fromList(<int>[1, 2, 3]))), isTrue);
      expect(inputs.matches(with_('objects/tree.iob', Uint8List.fromList(<int>[1, 2, 4]))), isFalse);
      expect(
        inputs.matches(with_('biomes/plains.json', <String, Object>{'name': 'Plains', 'color': '#00ff00', 'x': 1})),
        isFalse,
      );
      expect(
        inputs.matches(with_(pack.dimension, dimension()..['nested'] = <String, Object>{'b': 2, 'a': 1})),
        isFalse,
      );
    });

    test('a document that stops parsing no longer matches', () {
      final PackTrace trace = PackTrace(pack);
      expect(trace.read(trace.dimension)['name'], 'Demo');
      expect(trace.inputs.matches(with_(pack.dimension, utf8.encode('{'))), isFalse);

      final Pack broken = with_(pack.dimension, utf8.encode('{'));
      final PackTrace failed = PackTrace(broken);
      expect(() => failed.read(failed.dimension), throwsFormatException);
      expect(failed.inputs.matches(broken), isTrue);
      expect(failed.inputs.matches(pack), isFalse);

      final PackTrace opened = PackTrace(pack)..read(pack.dimension);
      expect(opened.inputs.matches(with_(pack.dimension, <String, Object>{})), isTrue);
      expect(opened.inputs.matches(broken), isFalse);
    });

    test('several edits in a row compare with the last accepted revision', () {
      final PackTrace trace = PackTrace(pack);
      expect(trace.read(trace.dimension)['fluidHeight'], 63);
      final PreviewInputs inputs = trace.inputs;
      Pack next = pack;
      for (int i = 0; i < 5; i++) {
        next = next.write(next.dimension, next.read(next.dimension)..['name'] = 'Name $i');
        expect(inputs.matches(next), isTrue);
      }
      expect(inputs.matches(pack), isTrue);
      expect(inputs.matches(next.write(next.dimension, next.read(next.dimension)..['fluidHeight'] = 1)), isFalse);
      expect(inputs.matches(next), isTrue);
    });

    test('listing or rewriting the pack ties a preview to that snapshot', () {
      for (final void Function(Pack) use in <void Function(Pack)>[
        (Pack p) => p.files.keys.toList(),
        (Pack p) => p.write('a.json', <String, Object>{}),
        (Pack p) => p.remove('objects/tree.iob'),
        (Pack p) => p.edit(<String, Uint8List?>{'a.json': null}),
        (Pack p) => p.zip(),
      ]) {
        final PackTrace trace = PackTrace(pack);
        use(trace);
        expect(trace.inputs.matches(with_('loot/a.json', <String, Object>{})), isFalse);
      }
    });

    test('reads cross a thread by name and bind to the sender', () {
      final PackTrace trace = PackTrace(pack);
      expect(trace.read(trace.dimension)['fluidHeight'], 63);
      expect(trace.read('biomes/plains.json').length, 2);
      expect(trace.files.containsKey('caves/main.json'), isFalse);
      trace.use(<String>{'objects/tree.iob'});
      final Json sent = jsonDecode(jsonEncode(trace.inputs.toJson()));
      final PreviewInputs inputs = PreviewInputs.read(sent, pack);
      expect(inputs.matches(with_(pack.dimension, dimension()..['name'] = 'Other')), isTrue);
      expect(inputs.matches(with_(pack.dimension, dimension()..['fluidHeight'] = 64)), isFalse);
      expect(inputs.matches(with_('biomes/plains.json', <String, Object>{'name': 'Plains'})), isFalse);
      expect(inputs.matches(with_('caves/main.json', <String, Object>{})), isFalse);
      expect(inputs.matches(with_('objects/tree.iob', Uint8List(3))), isFalse);
    });

    test('a changed field in a copy of a document stays out of the pack', () {
      final PackTrace trace = PackTrace(pack);
      final Json doc = trace.read(trace.dimension)..remove('nested');
      doc['fluidHeight'] = 10;
      expect(doc, isNot(contains('nested')));
      expect(trace.read(trace.dimension)['fluidHeight'], 63);
      expect(jsonDecode(jsonEncode(trace.read(trace.dimension))), dimension());
    });
  });

  group('estimates', () {
    final LandscapeCatalog catalog = LandscapeCatalog(repositoryBundle('..', 'landscapes'));
    Pack build(Foundation base) => (Creation(base, catalog: catalog)
          ..key = 'example'
          ..name = 'Example')
        .build();
    final Pack overworld = build(Foundation.standard);
    final Pack meadows = terrainSource(overworld, 'biomes/temperate/meadows.json');
    final LocalSketches sketches = smoothSketches();
    // Another one keeps the land of the first estimate out of the second.
    LocalSketches fresh() => smoothSketches();
    Pack edit(Pack pack, String path, void Function(Json doc) change) {
      final Json doc = pack.read(path);
      change(doc);
      return pack.write(path, doc);
    }

    test('a region follows its terrain and nothing else', () async {
      final SketchJob<RegionSketch> job = sketches.region((pack: meadows, seed: 1337, x: 0, z: 0));
      await job.result;
      final PreviewInputs inputs = job.inputs!;
      const String biome = 'biomes/temperate/meadows.json';
      final Json doc = meadows.read(biome);
      final String generator = 'generators/${(doc['generators'] as List<dynamic>).first['generator']}.json';
      final Map<String, Pack> same = <String, Pack>{
        'biome name': edit(meadows, biome, (Json d) => d['name'] = 'Meadow'),
        'biome colour': edit(meadows, biome, (Json d) => d['color'] = '#123456'),
        'loot': meadows.write('loot/unused.json', <String, Object>{'name': 'Unused'}),
        'light': edit(meadows, meadows.dimension, (Json d) => d['fullbright'] = true),
        'dimension name': edit(meadows, meadows.dimension, (Json d) => d['name'] = 'Other'),
      };
      final Map<String, Pack> other = <String, Pack>{
        'range': edit(meadows, biome, (Json d) => (d['generators'] as List<dynamic>).first['max'] = 77),
        'layer': edit(meadows, biome, (Json d) => (d['layers'] as List<dynamic>).first['minHeight'] = 9),
        'sea level': edit(meadows, meadows.dimension, (Json d) => d['fluidHeight'] = 80),
        'generator': edit(meadows, generator, (Json d) => d['composite'] = <Object>[]),
        'removed generator': meadows.remove(generator),
      };
      same.forEach((String name, Pack next) => expect(inputs.matches(next), isTrue, reason: name));
      other.forEach((String name, Pack next) => expect(inputs.matches(next), isFalse, reason: name));
    }, timeout: const Timeout(Duration(minutes: 2)));

    test('a map also follows names and colours', () async {
      final SketchJob<WorldMap> job =
          sketches.map(meadows, 1337, const MapRequest('BIOME', size: 64, scale: 4));
      await job.result;
      const String biome = 'biomes/temperate/meadows.json';
      expect(job.inputs!.matches(edit(meadows, biome, (Json d) => d['name'] = 'Meadow')), isFalse);
      expect(job.inputs!.matches(edit(meadows, biome, (Json d) => d['color'] = '#123456')), isFalse);
      expect(job.inputs!.matches(edit(meadows, meadows.dimension, (Json d) => d['fullbright'] = true)), isTrue);
    });

    test('nothing a map did not read can change it', () async {
      for (final Pack pack in <Pack>[overworld, meadows]) {
        for (final String layer in <String>[
          'BIOME',
          'HEIGHT',
          'RIVER',
          'REGION',
          'BIOME_LAND',
          'BIOME_SEA',
          'CAVE_LAND',
          'CONTINENT',
          'OBJECT_LOAD',
          'DECORATOR_LOAD',
          'LAYER_LOAD',
        ]) {
          for (final double scale in <double>[1, 8]) {
            final MapRequest request = MapRequest(layer, x: 96, z: -160, size: 64, scale: scale);
            final SketchJob<WorldMap> job = sketches.map(pack, 11, request);
            final String before = mapDigest(await job.result);
            final Pack other = scrambled(pack, job.inputs!);
            expect(job.inputs!.matches(other), isTrue, reason: layer);
            expect(mapDigest(await fresh().map(other, 11, request).result), before, reason: '$layer $scale');
          }
        }
      }
    }, timeout: const Timeout(Duration(minutes: 3)));

    test('nothing a volume did not read can change it', () async {
      for (final RegionInput input in <RegionInput>[
        (pack: meadows, seed: 5, x: 32, z: -64),
        (pack: overworld, seed: 1337, x: 0, z: 32),
      ]) {
        final SketchJob<RegionSketch> job = sketches.region(input);
        final String before = regionDigest(await job.result);
        final Pack other = scrambled(input.pack, job.inputs!);
        expect(job.inputs!.matches(other), isTrue);
        final RegionInput next = (pack: other, seed: input.seed, x: input.x, z: input.z);
        expect(regionDigest(await fresh().region(next).result), before);
      }
    }, timeout: const Timeout(Duration(minutes: 3)));

    test('a reused map equals a fresh one after random edits', () async {
      final math.Random random = math.Random(20261222);
      for (final String layer in <String>['BIOME', 'HEIGHT', 'RIVER', 'REGION', 'CAVE_LAND', 'OBJECT_LOAD']) {
        final MapRequest request = MapRequest(layer, x: 300, z: -700, size: 64, scale: 4);
        for (final Pack pack in <Pack>[overworld, meadows]) {
          final SketchJob<WorldMap> job = sketches.map(pack, 42, request);
          final String before = mapDigest(await job.result);
          int reused = 0;
          while (reused < 2) {
            final PackEdit change = PackEdit.random(pack, job.inputs!, random);
            if (!job.inputs!.matches(change.pack)) continue;
            reused++;
            final String after = mapDigest(await fresh().map(change.pack, 42, request).result);
            expect(after, before, reason: '$layer · ${change.text}');
          }
        }
      }
    }, timeout: const Timeout(Duration(minutes: 3)));

    test('a reused volume equals a fresh one after random edits', () async {
      final math.Random random = math.Random(7);
      final RegionInput input = (pack: meadows, seed: 5, x: 32, z: -64);
      final SketchJob<RegionSketch> job = sketches.region(input);
      final String before = regionDigest(await job.result);
      int reused = 0;
      while (reused < 6) {
        final PackEdit change = PackEdit.random(meadows, job.inputs!, random);
        if (!job.inputs!.matches(change.pack)) continue;
        reused++;
        final RegionInput next = (pack: change.pack, seed: 5, x: 32, z: -64);
        expect(regionDigest(await fresh().region(next).result), before, reason: change.text);
      }
    }, timeout: const Timeout(Duration(minutes: 3)));

    test('a cave design depends on its own file and not on unrelated ones', () async {
      const String path = 'caves/test.json';
      Json hall(int size) => <String, dynamic>{
        'cavern': <String, dynamic>{'size': size, 'style': 'snippet/style/walls'},
      };
      final Pack pack = meadows.write(path, hall(60)).write('snippet/style/walls.json', <String, dynamic>{'style': 'SIMPLEX'});
      Pack below(Json change) => pack.write(pack.dimension, <String, dynamic>{...pack.read(pack.dimension), ...change});
      for (final SketchJob<Object?> job in <SketchJob<Object?>>[
        sketches.cave(pack, 1, const CavePosition(path), pack.read(path)),
        sketches.cavePicture(pack, 1, path, pack.read(path), 88),
      ]) {
        await job.result;
        bool kept(Pack next) => job.inputs!.matches(next);
        expect(kept(pack.write('biomes/unrelated.json', <String, dynamic>{'name': 'Other'})), isTrue);
        for (final Json land in const <Json>[
          <String, dynamic>{'name': 'Other'}, <String, dynamic>{'regions': <String>['far']}, <String, dynamic>{'biomeZoom': 7}, //
          <String, dynamic>{'landChance': .1}, <String, dynamic>{'regionStyle': <String, dynamic>{'style': 'SIMPLEX'}},
          <String, dynamic>{'hydrology': <String, dynamic>{'enabled': false}},
        ]) {
          expect(kept(below(land)), isTrue, reason: '$land');
        }
        expect(kept(pack.write(path, hall(90))), isFalse);
        expect(kept(pack.write('snippet/style/walls.json', <String, dynamic>{'style': 'PERLIN'})), isFalse);
        for (final Json world in const <Json>[
          <String, dynamic>{'fluidHeight': 40}, <String, dynamic>{'caveLavaHeight': 31}, <String, dynamic>{'varyCaveWalls': true}, //
          <String, dynamic>{'caveDensitySamplingStep': 3}, <String, dynamic>{'dimensionHeight': <String, dynamic>{'min': -128, 'max': 320}},
        ]) {
          expect(kept(below(world)), isFalse, reason: '$world');
        }
      }
    });

    test('no estimate starts before its caller has returned', () async {
      final String generator = meadows.files.keys.firstWhere((String path) => path.startsWith('generators/'));
      for (final SketchJob<Object> Function(Pack) start in <SketchJob<Object> Function(Pack)>[
        for (final String layer in <String>['REGION', 'BIOME_LAND', 'CONTINENT', 'OBJECT_LOAD', 'BIOME', 'RIVER'])
          (Pack pack) => sketches.map(pack, 1, MapRequest(layer, size: 32, scale: 4)),
        (Pack pack) => sketches.region((pack: pack, seed: 1, x: 0, z: 0)),
        (Pack pack) => sketches.noise(pack, 1, NoiseRequest(generator, size: 32)),
      ]) {
        final PackTrace pack = PackTrace(meadows);
        final SketchJob<Object> job = start(pack);
        expect(pack.inputs.paths, everyElement(pack.dimension), reason: 'whether it has rivers');
        job.cancel();
        await expectLater(job.result, throwsA(isA<SketchCancelled>()));
      }
    });

    test('undoing an edit does not leave tiles of the other revision', () async {
      final Pack wet = edit(meadows, meadows.dimension, (Json d) {
        (d['hydrology'] as Json)['density'] = 1.4;
      });
      const MapRequest request = MapRequest('RIVER', x: 256, z: 256, size: 512, scale: 1);
      final String before = mapDigest(await sketches.map(meadows, 3, request).result);
      final String after = mapDigest(await sketches.map(wet, 3, request).result);
      expect(after, isNot(before));
      expect(mapDigest(await sketches.map(meadows, 3, request).result), before);
      expect(mapDigest(await sketches.map(wet, 3, request).result), after);
    }, timeout: const Timeout(Duration(minutes: 2)));
  });

  group('a live region', () {
    final Pack pack = (Creation(Foundation.blank)
          ..key = 'live'
          ..name = 'Live')
        .build();
    const String biome = 'biomes/starter.json';
    Pack rename(String name) => pack.write(biome, pack.read(biome)..['name'] = name);
    Pack raise(int max) => pack.write(biome, pack.read(biome)
      ..['generators'] = <Object>[
        <String, Object>{'generator': 'none', 'min': 1, 'max': max},
      ]);
    late _Counting sketches;
    late LiveRegion live;
    Future<void> settle() async {
      for (int i = 0; i < 4000 && !live.ready && live.error == null; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
    }

    setUp(() {
      sketches = _Counting();
      live = LiveRegion(_Offline(), () {}, sketches);
    });
    tearDown(() => live.dispose());

    test('keeps its volume through edits it does not read', () async {
      live.follow(pack, 1, 0, 0);
      await settle();
      final RegionVolume? shown = live.area;
      expect(shown, isNotNull);
      final Pack renamed = rename('Other');
      live.follow(renamed, 1, 0, 0);
      expect(live.ready, isTrue);
      expect(live.area, same(shown));
      expect(live.input!.pack, same(renamed));
      expect(sketches.regions, 1);
      live.follow(raise(20), 1, 0, 0);
      expect(live.ready, isFalse);
      await settle();
      expect(sketches.regions, 2);
      expect(live.area, isNot(same(shown)));
    });

    test('returns to a recent region without another estimate', () async {
      live.follow(pack, 1, 0, 0);
      await settle();
      final RegionVolume? first = live.area;
      live.follow(pack, 1, 32, 0);
      expect(live.ready, isFalse);
      await settle();
      live.follow(rename('Again'), 1, 0, 0);
      expect(live.ready, isTrue);
      expect(live.area, same(first));
      expect(sketches.regions, 2);
      live.follow(pack, 2, 0, 0);
      expect(live.ready, isFalse);
    });

    test('a new session starts from the volume of the last one', () async {
      live.follow(pack, 1, 0, 0);
      await settle();
      final RegionVolume? first = live.area;
      live.dispose();
      live = LiveRegion(_Offline(), () {}, sketches);
      live.follow(pack, 1, 0, 0);
      expect(live.ready, isTrue);
      expect(live.area, same(first));
      expect(sketches.regions, 1);
    });

    test('a map preview keeps its frame through edits it does not read', () async {
      const String region = 'regions/starter.json';
      LiveGeography open() =>
          LiveGeography(_Offline(), region, 0, 0, sketches: sketches, delay: Duration.zero);
      Future<WorldMap> frame(LiveGeography preview) async {
        for (int i = 0; i < 4000 && preview.pending; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 5));
        }
        return preview.frame!;
      }

      LiveGeography preview = open()..follow(pack, 1);
      final WorldMap shown = await frame(preview);
      expect(sketches.maps, 1);
      final Json dimension = pack.read(pack.dimension)..['fullbright'] = true;
      preview.follow(pack.write(pack.dimension, dimension), 1);
      expect(preview.pending, isFalse);
      expect(preview.frame, same(shown));

      preview.follow(raise(30), 1);
      expect(await frame(preview), isNot(same(shown)));
      expect(sketches.maps, 2);
      preview.dispose();
      preview = open()..follow(pack, 1);
      expect(preview.frame, same(shown));
      expect(sketches.maps, 2);
      preview.dispose();
    });

    test('a connected engine still follows every revision', () async {
      final _Engine engine = _Engine();
      live.dispose();
      live = LiveRegion(engine, () {}, sketches);
      live.follow(pack, 1, 0, 0);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(engine.packs, <Pack>[pack]);
      final Pack renamed = rename('Other');
      live.follow(renamed, 1, 0, 0);
      for (int i = 0; i < 400 && engine.packs.length < 2; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      expect(engine.packs, <Pack>[pack, renamed]);
    });
  });
}

class _Counting extends LocalSketches {
  _Counting() : super(() async => SmoothIris());
  int regions = 0, maps = 0;
  @override
  SketchJob<WorldMap> map(Pack pack, int seed, MapRequest request,
      {CaveWater? pools, void Function(WorldMap part)? onPart}) {
    maps++;
    return super.map(pack, seed, request, pools: pools, onPart: onPart);
  }

  @override
  SketchJob<RegionSketch> region(RegionInput input, {void Function(RegionVolume land)? onLand}) {
    regions++;
    return super.region(input, onLand: onLand);
  }
}

class _Offline implements RegionWorker {
  @override
  bool get hasEngine => false;
  @override
  void cancelLiveRegion() {}
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Engine extends _Offline {
  final List<Pack> packs = <Pack>[];
  @override
  bool get hasEngine => true;
  @override
  Future<void> liveRegion(Pack pack, int seed, int x, int z, RegionTake take) {
    packs.add(pack);
    throw const FormatException('No engine in this test');
  }
}
