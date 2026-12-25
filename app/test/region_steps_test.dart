import 'dart:math' as math;
import 'dart:typed_data';

import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/bundle_io.dart';
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/landscapes.dart';
import 'package:iris_studio/live_region.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/pack_noise.dart';
import 'package:iris_studio/preview_inputs.dart';
import 'package:iris_studio/region.dart';
import 'package:iris_studio/region_steps.dart';
import 'package:iris_studio/sketches.dart';
import 'package:test/test.dart';

import 'pack_edits.dart';
import 'smooth_iris.dart';

List<int> _prints(RegionVolume volume, ChunkPrint kind) =>
    Uint32List.sublistView(volume.prints, kind.index * RegionStream.chunks, (kind.index + 1) * RegionStream.chunks);

void main() {
  final PackNoise noise = smoothNoise();
  const String biome = 'biomes/temperate/meadows.json';
  final Pack overworld = (Creation(Foundation.standard, catalog: LandscapeCatalog(repositoryBundle('..', 'landscapes')))
        ..key = 'example'
        ..name = 'Example')
      .build();
  final Pack meadows = terrainSource(overworld, biome);
  Pack edit(Pack pack, String path, void Function(Json doc) change) {
    final Json doc = pack.read(path);
    change(doc);
    return pack.write(path, doc);
  }

  group('a kept step', () {
    late KeptStep<int> step;
    late int made;
    setUp(() {
      step = KeptStep<int>();
      made = 0;
    });
    Future<int> run(Pack pack, {Object key = 1, bool holds = true}) => step.of(key, PackTrace(pack), (PackTrace pack) async {
          pack.read(pack.dimension)['fluidHeight'];
          return ++made;
        }, holds: (int _) async => holds);

    test('is made again once a value that it read changes', () async {
      expect(await run(meadows), 1);
      expect(await run(edit(meadows, meadows.dimension, (Json d) => d['name'] = 'Other')), 1);
      expect(await run(edit(meadows, meadows.dimension, (Json d) => d['fluidHeight'] = 40)), 2);
      expect(await run(meadows), 3);
    });

    test('is made again for another place or a condition that no longer holds', () async {
      expect(await run(meadows), 1);
      expect(await run(meadows, key: 2), 2);
      expect(await run(meadows, key: 2, holds: false), 3);
    });

    test('is not kept when it fails', () async {
      final PackTrace pack = PackTrace(meadows);
      await expectLater(step.of(1, pack, (_) async => throw const FormatException('Estimate cancelled')), throwsFormatException);
      expect(await run(meadows), 1);
    });

    test('tells a later estimate what it read', () async {
      await run(meadows);
      final PackTrace pack = PackTrace(meadows);
      await step.of(1, pack, (_) async => 9);
      step.report(pack);
      expect(pack.inputs.matches(edit(meadows, meadows.dimension, (Json d) => d['fluidHeight'] = 40)), isFalse);
      expect(pack.inputs.matches(edit(meadows, meadows.dimension, (Json d) => d['name'] = 'Other')), isTrue);
    });
  });

  test('an edit of the ground cover keeps the land and the caves', () async {
    final RegionSteps steps = RegionSteps();
    final List<RegionVolume> land = <RegionVolume>[];
    Future<RegionVolume> visit(Pack pack) => estimateRegion((pack: pack, seed: 5, x: 32, z: -64), () => true,
        noise: noise, steps: steps, onLand: land.add);
    final RegionVolume plain = await visit(meadows);
    final int first = land.length;
    expect(first, isPositive);
    final Pack covered = edit(meadows, biome, (Json d) => (d['layers'] as List<dynamic>).first['minHeight'] = 9);
    final RegionVolume grown = await visit(covered);
    // Kept land has no outline, so its only picture is the one with rivers.
    expect(land.length - first, 1);
    expect(grown.knows(ChunkPrint.outline), isTrue);
    expect(_prints(grown, ChunkPrint.outline), _prints(plain, ChunkPrint.outline));
    expect(_prints(grown, ChunkPrint.estimate), isNot(_prints(plain, ChunkPrint.estimate)));
    expect(land.last.palette.length, greaterThan(land.first.palette.length));
    await visit(edit(meadows, meadows.dimension, (Json d) => d['fluidHeight'] = 80));
    expect(land[first + 1].palette, land.first.palette);
  }, timeout: const Timeout(Duration(minutes: 3)));

  test('an edit of a biome only changes the prints of the chunks that show it', () async {
    const String grove = 'biomes/temperate/golden-poplar-grove.json', gem = 'minecraft:emerald_block';
    Future<RegionVolume> draw(Pack pack) => estimateRegion((pack: pack, seed: 5, x: 32, z: -64), () => true, noise: noise);
    final RegionVolume before = await draw(overworld);
    final RegionVolume after = await draw(edit(overworld, grove, (Json d) => d['layers'] = <Json>[
          <String, dynamic>{'minHeight': 1, 'maxHeight': 1, 'palette': <Json>[<String, dynamic>{'block': gem}]},
        ]));
    final int id = after.palette.indexOf(gem);
    final List<int> old = _prints(before, ChunkPrint.estimate), now = _prints(after, ChunkPrint.estimate);
    final List<int> changed = <int>[for (int i = 0; i < RegionStream.chunks; i++) if (now[i] != old[i]) i];
    expect(changed, <int>[
      for (int i = 0; i < RegionStream.chunks; i++)
        if (Uint32List.sublistView(after.runs, after.offsets[i << 8], after.offsets[i + 1 << 8]).any((int run) => run >>> 16 == id)) i,
    ]);
    expect(changed, isNotEmpty);
  }, timeout: const Timeout(Duration(minutes: 3)));

  test('a region after a chain of edits equals a fresh one', () async {
    final math.Random random = math.Random(20261224);
    LocalSketches fresh() => smoothSketches();
    final LocalSketches kept = fresh();
    for (final (Pack start, int x, int z) in <(Pack, int, int)>[(meadows, 32, -64), (overworld, 0, 32)]) {
      Pack pack = start;
      String text = 'start';
      for (int i = 0; i < 6; i++) {
        final RegionInput input = (pack: pack, seed: 1337, x: x, z: z);
        try {
          final SketchJob<RegionSketch> job = kept.region(input), other = fresh().region(input);
          final List<RegionSketch> both = await Future.wait(<Future<RegionSketch>>[job.result, other.result]);
          expect(regionDigest(both.first), regionDigest(both.last), reason: text);
          final Json reads = job.inputs!.toJson()['reads'], needed = other.inputs!.toJson()['reads'];
          expect(needed.entries.where((MapEntry<String, dynamic> file) {
            if (!reads.containsKey(file.key)) return true;
            final Object? fields = reads[file.key];
            return fields is List<dynamic> && (file.value == null || !fields.toSet().containsAll(file.value as List<dynamic>));
          }), isEmpty, reason: text);
          PackEdit change;
          do {
            change = PackEdit.random(pack, job.inputs!, random);
          } while (job.inputs!.matches(change.pack));
          text = change.text;
          pack = change.pack;
        } on FormatException {
          // The edit broke the pack.
          pack = start;
          text = 'start';
        }
      }
    }
  }, timeout: const Timeout(Duration(minutes: 5)));

  test('caves are dressed again when one of their object files changes', () async {
    final Pack hills = (Creation(Foundation.blank)
          ..key = 'hills'
          ..name = 'Hills'
          ..caves = true)
        .build();
    final Iterable<String> objects = overworld.files.keys.where((String path) => path.startsWith('objects/')).take(2);
    final Uint8List one = overworld.files[objects.first]!, two = overworld.files[objects.last]!;
    final Pack pack = hills.write('regions/starter.json', <String, dynamic>{
      ...hills.read('regions/starter.json'),
      'caveBiomes': <String>['den'],
    }).write('biomes/den.json', <String, dynamic>{
      'name': 'Den',
      'objects': <Json>[
        <String, dynamic>{'place': <String>['thing'], 'chance': 1, 'density': 3, 'carvingSupport': 'CARVING_ONLY'},
      ],
    }).edit(<String, Uint8List?>{'objects/thing.iob': one});
    Uint8List file = one;
    ModelSource source() => (Set<String> paths) async => <String, Uint8List>{for (final String path in paths) path: file};
    final LocalSketches kept = smoothSketches(models: source());
    Future<String> draw(LocalSketches sketches) async => regionDigest(await sketches.region((pack: pack, seed: 3, x: 0, z: 0)).result);
    final String before = await draw(kept);
    expect(await draw(kept), before);
    file = two;
    final String after = await draw(kept);
    expect(after, isNot(before));
    expect(after, await draw(smoothSketches(models: source())));
  }, timeout: const Timeout(Duration(minutes: 3)));
}
