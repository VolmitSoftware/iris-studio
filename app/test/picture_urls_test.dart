import 'package:iris_studio/picture_urls.dart';
import 'package:iris_studio/pixels.dart';
import 'package:test/test.dart';

void main() {
  late Set<String> open;
  late int made;
  PictureUrls urls(int limit) {
    open = <String>{};
    made = 0;
    return PictureUrls(limit: limit, open: (Raster _) {
      final String url = 'blob:${made++}';
      open.add(url);
      return url;
    }, close: (String url) => expect(open.remove(url), isTrue));
  }

  test('one picture shown twice has one address until both are gone', () {
    final PictureUrls store = urls(0);
    final Pixels image = Pixels(4, 4);
    final String first = store.take(image);
    expect(store.take(image), first);
    store.release(image);
    expect(open, <String>{first});
    store.release(image);
    expect(open, isEmpty);
    expect(store.take(image), isNot(first));
  });

  test('equal pictures are told apart by their memory', () {
    final PictureUrls store = urls(0);
    expect(store.take(Pixels(4, 4)), isNot(store.take(Pixels(4, 4))));
    final PngImage png = PngImage(Pixels(2, 2).png());
    expect(store.take(PngImage(png.bytes)), store.take(png));
  });

  test('pictures that left stay ready up to the limit, oldest out first', () {
    final PictureUrls store = urls(200);
    final List<Pixels> images = <Pixels>[for (int i = 0; i < 4; i++) Pixels(4, 4)];
    final List<String> known = <String>[for (final Pixels image in images) store.take(image)];
    images.forEach(store.release);
    expect(open, <String>{known[1], known[2], known[3]});
    expect(store.take(images[1]), known[1]);
    final Pixels large = Pixels(16, 16);
    store.take(large);
    store.release(large);
    expect(open, <String>{known[1]});
  });
}
