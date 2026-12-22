import 'package:iris_studio/pixels.dart';
import 'package:iris_studio/ruler.dart';
import 'package:test/test.dart';

void main() {
  const int ink = 0xff46494e;
  List<int> ticks(Ruler ruler, int across) {
    final Pixels image = ruler.paint();
    final int length = ruler.length;
    return <int>[
      for (int i = 0; i < length; i++)
        if (image.rgba[ruler.horizontal
                ? across * 2 * image.width + i * 2
                : i * 2 * image.width + across * 2] !=
            0)
          i,
    ];
  }

  test('ticks sit on the layers of a vertical slider, top layer first', () {
    const Ruler ruler = Ruler(
      horizontal: false, extent: 124, margin: 12, min: 0, max: 20, color: ink);
    expect(ruler.stride, 1);
    expect(ticks(ruler, 0), <int>[12, 37, 62, 87, 112]);
    expect(ticks(ruler, 3), <int>[for (int i = 0; i <= 20; i++) 12 + i * 5]);
    expect(ticks(ruler, 6), <int>[for (int i = 12; i <= 112; i++) i]);
    expect(ruler.paint().rgba[12 * 2 * 26], Pixels.opaque(ink));
  });

  test('a horizontal slider ends at its highest layer on the right', () {
    const Ruler ruler = Ruler(
      horizontal: true, extent: 224, margin: 12, min: -100, max: 100, color: ink);
    expect(ruler.stride, 5);
    final List<int> long = ticks(ruler, 0);
    expect(long.first, 224 - 212 - 1);
    expect(long.last, 224 - 12 - 1);
    expect(ticks(ruler, 3), hasLength(41));
  });

  test('a bar too small for its margins still paints', () {
    for (final double length in <double>[3, 24]) {
      for (final bool horizontal in <bool>[true, false]) {
        final Pixels image = Ruler(
          horizontal: horizontal, extent: length, margin: 12, min: 0, max: 9, color: ink).paint();
        expect(image.width * image.height, length * 13 * 4);
      }
    }
  });

  test('a fractional size keeps the ticks on the handles', () {
    const Ruler ruler = Ruler(
      horizontal: false, extent: 125.4, margin: 12, min: 0, max: 20, color: ink);
    expect(ruler.length, 126);
    expect(ticks(ruler, 0).last, (12 + 20 * ruler.spacing).round());
  });

  test('equal rulers share a picture', () {
    const Ruler a = Ruler(horizontal: true, extent: 224, margin: 12, min: 0, max: 9, color: ink);
    // ignore: prefer_const_constructors
    expect(a, Ruler(horizontal: true, extent: 224, margin: 12, min: 0, max: 9, color: ink));
    expect(a == const Ruler(horizontal: true, extent: 225, margin: 12, min: 0, max: 9, color: ink), isFalse);
  });
}
