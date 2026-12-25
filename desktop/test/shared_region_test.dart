import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:iris_studio/host.dart';
import 'package:iris_studio_desktop/shared_region.dart';

void main() {
  final Uint8List one = Uint8List(1), two = Uint8List(2);

  test('the next part is generated once the page asks for it', () async {
    int taken = 0;
    final SharedRegion region = SharedRegion(7, (RegionTake take) async {
      for (final Uint8List part in <Uint8List>[one, two]) {
        await take(part);
        taken++;
      }
    }, () => fail('Not cancelled'));
    expect(await region.read(0), same(one));
    await pumpEventQueue();
    expect(taken, 0);
    expect(region.read(0), isNull);
    expect(region.read(2), isNull);
    expect(await region.read(1), same(two));
    expect(taken, 1);
    expect(await region.read(2), isEmpty);
    await region.ended;
    expect(taken, 2);
  });

  test('a page that is gone stops the generator', () async {
    final Completer<void> stopped = Completer<void>();
    final SharedRegion region = SharedRegion(7, (RegionTake take) => Future.any(<Future<void>>[take(one), stopped.future]),
        () => stopped.completeError(const PreviewCancelled()), patience: const Duration(milliseconds: 20));
    expect(await region.read(0), same(one));
    await region.ended;
    await expectLater(region.read(1), throwsA(isA<PreviewCancelled>()));
  });

  test('cancelling ends a part the page waits for', () async {
    final Completer<void> stopped = Completer<void>();
    final SharedRegion region = SharedRegion(7, (RegionTake take) => stopped.future, () => stopped.completeError(const PreviewCancelled()));
    final Future<void> refused = expectLater(region.read(0), throwsA(isA<PreviewCancelled>()));
    await region.cancel();
    await refused;
  });
}
