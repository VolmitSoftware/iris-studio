import 'dart:async';
import 'dart:typed_data';

import 'package:iris_studio/host.dart';
import 'package:iris_studio/live_water.dart';
import 'package:iris_studio/pixels.dart';
import 'package:test/test.dart';

void main() {
  WorldMap frame({
    bool wet = true,
    bool complete = false,
    String layer = 'RIVER',
    double scale = 1,
  }) => WorldMap(
    MapRequest(layer, size: 2, scale: scale),
    Pixels(2, 2),
    ByteData(8)..setInt16(0, wet ? 1 : 0),
    const {1: MapSubject(1, 0x60a6d6, 'water/stream', 'Stream')},
    complete: complete,
  );

  test('only settled water plans can report an entirely dry region', () async {
    final plan = [
      frame(wet: false),
      frame(),
      frame(),
      frame(wet: false, complete: true),
    ];
    final visible = <WorldMap>[];
    int calls = 0;
    final result = await followWater(
      sample: () async => plan[calls++],
      active: () => true,
      partial: visible.add,
      progressive: true,
    );
    expect(visible, plan.sublist(1, 3));
    expect(result, same(plan.last));
    expect(result.shares, isEmpty);
  });

  test(
    'unchanged batches preserve the displayed frame until new data arrives',
    () async {
      final first = frame(), next = frame(), finalMap = frame(complete: true);
      final batches = [first, first, first, next, next, finalMap].iterator;
      final visible = <WorldMap>[];
      final result = await followWater(
        sample: () async {
          expect(batches.moveNext(), isTrue);
          return batches.current;
        },
        active: () => true,
        partial: visible.add,
        progressive: true,
      );
      expect(visible, [first, next]);
      expect(result, same(finalMap));
    },
  );

  test(
    'discard a stale frame before displaying or requesting another',
    () async {
      int calls = 0;
      await expectLater(
        followWater(
          sample: () async {
            calls++;
            return frame();
          },
          active: () => false,
          partial: (_) => fail('obsolete water'),
          progressive: true,
        ),
        throwsA(isA<PreviewCancelled>()),
      );
      expect(calls, 1);
    },
  );

  test('biomes and land near the ground are followed until Iris has planned their rivers', () async {
    for (final String layer in <String>['BIOME', 'HEIGHT', 'REGION']) {
      final List<WorldMap> plan = <WorldMap>[frame(layer: layer), frame(layer: layer, complete: true)];
      int calls = 0;
      final WorldMap result = await followWater(
        sample: () async => plan[calls++],
        active: () => true,
        partial: (_) {},
        progressive: true,
      );
      expect(result, same(plan.last), reason: layer);
    }
  });

  test('a wide map keeps its first answer', () async {
    int calls = 0;
    final WorldMap result = await followWater(
      sample: () async {
        calls++;
        return frame(layer: 'BIOME', scale: 16);
      },
      active: () => true,
      partial: (_) {},
      progressive: true,
    );
    expect(result.complete, isFalse);
    expect(calls, 1);
  });

  test('a linked desktop is asked again after a pause until the map is complete', () async {
    for (final String layer in <String>['BIOME', 'RIVER']) {
      final List<WorldMap> plan = <WorldMap>[frame(layer: layer), frame(layer: layer), frame(layer: layer, complete: true)];
      final Stopwatch elapsed = Stopwatch()..start();
      int calls = 0;
      final WorldMap result = await followWater(
        sample: () async => plan[calls++],
        active: () => true,
        partial: (_) {},
        progressive: true,
        pause: const Duration(milliseconds: 30),
      );
      expect(result, same(plan.last), reason: layer);
      expect(elapsed.elapsedMilliseconds, greaterThanOrEqualTo(60));
    }
  });

  test('a view that closes during the pause asks for nothing more', () async {
    int calls = 0;
    bool open = true;
    await expectLater(
      followWater(
        sample: () async {
          calls++;
          return frame();
        },
        active: () => open,
        partial: (_) => Timer.run(() => open = false),
        progressive: true,
        pause: const Duration(milliseconds: 30),
      ),
      throwsA(isA<PreviewCancelled>()),
    );
    expect(calls, 1);
  });

  test(
    'a request on its own retries once and other layers pass through unchanged',
    () async {
      for (final layer in ['RIVER', 'BIOME']) {
        int calls = 0;
        final result = await followWater(
          sample: () async {
            calls++;
            return frame(layer: layer);
          },
          active: () => true,
          partial: (_) {},
          progressive: false,
        );
        expect(result.complete, isFalse);
        expect(calls, layer == 'RIVER' ? 2 : 1);
      }
    },
  );
}
