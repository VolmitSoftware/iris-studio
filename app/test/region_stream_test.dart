import 'dart:typed_data';

import 'package:iris_studio/region.dart';
import 'package:test/test.dart';

import 'region_parts.dart';

const String _dirt = 'minecraft:dirt', _sand = 'minecraft:sand', _stone = 'minecraft:stone', _air = 'minecraft:air';

RegionVolume _whole(String block) => RegionVolume.read(filledRegion(32, -32, block));

/// A picture with [chunks] of [block] and dirt in the others.
RegionVolume _sketch(ChunkStage stage, String block, int chunks) {
  final RegionStream land = RegionStream(32, -32);
  late RegionVolume volume;
  if (chunks < 1024) volume = land.add(regionPart(32, -32, _dirt, land: chunksFrom(chunks, 1024 - chunks))).volume;
  if (chunks > 0) volume = land.add(regionPart(32, -32, block, land: chunksFrom(0, chunks))).volume;
  return RegionVolume.arrays(32, -32, volume.floor, volume.height, volume.palette, volume.runs, volume.offsets, stages: RegionVolume.staged(stage))
    ..sign(stage == ChunkStage.outline ? ChunkPrint.outline : ChunkPrint.estimate);
}

int _count(RegionVolume volume, String block) {
  int count = 0;
  for (int x = 0; x < 512; x += 16) {
    for (int z = 0; z < 512; z += 16) {
      if (volume.block(x, z, 3) == block && volume.block(x + 15, z + 15, 3) == block) count++;
    }
  }
  return count;
}

void main() {
  group('RegionStream', () {
    test('shows air where nothing is known', () {
      final RegionStep step = RegionStream(32, -32).add(regionPart(32, -32, _dirt, land: <int>[chunkAt(3, 5)]));
      expect((step.land, step.complete, step.estimated), (1, 0, false));
      expect(step.volume.block(3 * 16 + 7, 5 * 16 + 9, 15), _dirt);
      expect(_count(step.volume, _air), 1023);
      expect(step.volume.missing(3 * 16, 5 * 16), isFalse);
      expect(step.volume.missing(3 * 16, 6 * 16), isTrue);
    });

    test('content replaces the land of its chunk and earlier steps stay as they are', () {
      final RegionStream stream = RegionStream(0, 0);
      final RegionVolume land = stream.add(regionPart(0, 0, _dirt, land: <int>[1, 2])).volume;
      final RegionStep step = stream.add(regionPart(0, 0, _stone, complete: <int>[2]));
      expect((step.land, step.complete), (2, 1));
      expect(step.volume.block(0, 2 * 16, 3), _stone);
      expect(step.volume.block(0, 16, 3), _dirt);
      expect(land.block(0, 2 * 16, 3), _dirt);
    });

    test('a finished region is the same whatever it showed before', () {
      final RegionStream fresh = RegionStream(32, -32), edited = RegionStream(32, -32, behind: _whole(_sand));
      edited.estimate(_whole(_dirt));
      late RegionStep a, b;
      for (final int first in <int>[512, 0]) {
        final Uint8List part = regionPart(32, -32, _stone, complete: chunksFrom(first, 512));
        a = fresh.add(Uint8List.fromList(part));
        b = edited.add(part);
      }
      expect((b.land, b.complete, b.estimated), (1024, 1024, false));
      expect(b.volume.palette, <String>[_stone]);
      expect(b.volume.palette, a.volume.palette);
      expect(b.volume.runs, a.volume.runs);
      expect(b.volume.offsets, a.volume.offsets);
    });

    test('an estimate fills what is not generated and leaves the rest', () {
      final RegionStream stream = RegionStream(32, -32)..add(regionPart(32, -32, _stone, land: <int>[7]));
      final RegionStep step = stream.estimate(_whole(_dirt));
      expect(step.estimated, isTrue);
      expect((_count(step.volume, _stone), _count(step.volume, _dirt)), (1, 1023));
    });

    test('an estimate only replaces what an edit changed in it', () {
      final RegionStream stream = RegionStream(32, -32, behind: _whole(_stone));
      final RegionStep step = stream.estimate(_sketch(ChunkStage.estimate, _sand, 24), before: _sketch(ChunkStage.estimate, _sand, 0).prints);
      expect((_count(step.volume, _sand), _count(step.volume, _stone)), (24, 1000));
      expect(step.estimated, isTrue);
    });

    test('an estimate leaves earlier chunks alone while nothing tells what changed', () {
      final RegionStream stream = RegionStream(32, -32, behind: _whole(_stone))..estimate(_sketch(ChunkStage.outline, _sand, 30));
      final RegionStep step = stream.estimate(_sketch(ChunkStage.estimate, _sand, 30));
      expect((_count(step.volume, _stone), step.estimated), (1024, false));
    });

    test('an outline shows where it changed and gives way to every estimate', () {
      final RegionStream stream = RegionStream(32, -32, behind: _whole(_stone));
      final RegionStep step = stream.estimate(_sketch(ChunkStage.outline, _sand, 30), before: _sketch(ChunkStage.outline, _sand, 1).prints);
      expect((_count(step.volume, _sand), _count(step.volume, _stone), step.estimated), (29, 995, true));
      final RegionStream next = RegionStream(32, -32, behind: step.volume)..add(regionPart(32, -32, _dirt, land: <int>[1]));
      final RegionVolume shown = next.estimate(_sketch(ChunkStage.estimate, _air, 1024)).volume;
      expect((_count(shown, _dirt), _count(shown, _air), _count(shown, _stone)), (1, 28, 995));
    });

    test('bare land stays back until an outline tells that it changed', () {
      final RegionVolume behind = _whole(_stone)..learn(_sketch(ChunkStage.outline, _sand, 0));
      final RegionStream stream = RegionStream(32, -32, behind: behind);
      final RegionStep land = stream.add(regionPart(32, -32, _dirt, land: chunksFrom(0, 100)));
      expect((_count(land.volume, _stone), land.land), (1024, 100));
      final RegionVolume shown = stream.estimate(_sketch(ChunkStage.outline, _sand, 120)).volume;
      expect((_count(shown, _dirt), _count(shown, _sand), _count(shown, _stone)), (100, 20, 904));
      expect(_count(stream.add(regionPart(32, -32, _air, complete: chunksFrom(0, 1024))).volume, _air), 1024);
    });

    test('a second edit is compared with the land that each chunk still shows', () {
      final RegionVolume first = _whole(_stone)..learn(_sketch(ChunkStage.outline, _sand, 0));
      final RegionVolume second = RegionStream(32, -32, behind: first).estimate(_sketch(ChunkStage.outline, _sand, 90)).volume;
      final RegionVolume third = RegionStream(32, -32, behind: second).estimate(_sketch(ChunkStage.outline, _sand, 40)).volume;
      expect((_count(third, _sand), _count(third, _dirt), _count(third, _stone)), (40, 50, 934));
    });

    test('land that an edit left alone keeps the finished picture until its content comes', () {
      final RegionStream first = RegionStream(0, 0)..add(regionPart(0, 0, _dirt, land: chunksFrom(0, 1024)));
      final RegionVolume finished = first.add(regionPart(0, 0, _stone, complete: chunksFrom(0, 1024))).volume;
      final RegionStream edited = RegionStream(0, 0, behind: finished);
      final RegionStep land = edited.add(regionPart(0, 0, _dirt, land: chunksFrom(0, 512)));
      expect(_count(land.volume, _stone), 1024);
      expect((land.land, land.complete), (512, 0));
      final RegionStep other = edited.add(regionPart(0, 0, _sand, land: chunksFrom(512, 512)));
      expect((_count(other.volume, _stone), _count(other.volume, _sand)), (512, 512));
      expect(_count(edited.add(regionPart(0, 0, _dirt, complete: <int>[0])).volume, _dirt), 1);
    });

    test('a picture of another height is dropped', () {
      final RegionStream stream = RegionStream(32, -32, behind: _whole(_sand));
      final RegionStep step = stream.add(regionPart(32, -32, _dirt, land: <int>[0], height: 32));
      expect(step.volume.height, 32);
      expect((_count(step.volume, _dirt), _count(step.volume, _sand)), (1, 0));
      expect(_count(stream.estimate(_whole(_sand)).volume, _sand), 0);
    });

    test('refuses parts that do not fit', () {
      void refuses(RegionStream stream, Uint8List part) => expect(() => stream.add(part), throwsFormatException);
      Uint8List good() => regionPart(0, 0, _dirt, land: <int>[0]);
      refuses(RegionStream(0, 32), good());
      refuses(RegionStream(0, 0), Uint8List(0));
      refuses(RegionStream(0, 0), Uint8List.sublistView(good(), 0, good().length - 4));
      refuses(RegionStream(0, 0), good()..[0] = 0);
      refuses(RegionStream(0, 0), regionPart(0, 0, _dirt, land: <int>[2048]));
      refuses(RegionStream(0, 0), regionPart(0, 0, _dirt, land: <int>[0], runs: (_) => <int>[0, 5, 5]));
      refuses(RegionStream(0, 0), regionPart(0, 0, _dirt, land: <int>[0], runs: (_) => <int>[0, 16]));
      refuses(RegionStream(0, 0), regionPart(0, 0, _dirt, land: <int>[0], runs: (_) => <int>[1 << 16]));
      refuses(RegionStream(0, 0)..add(good()), good());
      refuses(RegionStream(0, 0)..add(regionPart(0, 0, _dirt, complete: <int>[0])), regionPart(0, 0, _dirt, complete: <int>[0]));
      refuses(RegionStream(0, 0)..add(good()), regionPart(0, 0, _dirt, land: <int>[1], height: 32));
    });
  });
}
