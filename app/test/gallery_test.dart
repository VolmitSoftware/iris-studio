import 'dart:io';

import 'package:image/image.dart' as im;
import 'package:iris_studio/atlas.dart';
import 'package:iris_studio/bundle_io.dart';
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/gallery.dart';
import 'package:iris_studio/landscapes.dart';
import 'package:iris_studio/mojang_io.dart';
import 'package:iris_studio/pixels.dart';
import 'package:iris_studio/region.dart';
import 'package:iris_studio/still.dart';
import 'package:test/test.dart';

import '../tool/gallery.dart';

/// Mean difference per channel, weighted by alpha.
double difference(Pixels frame, im.Image picture) {
  if (frame.width != picture.width || frame.height != picture.height) return double.infinity;
  double total = 0;
  for (final im.Pixel pixel in picture) {
    final int value = frame.rgba[pixel.y * frame.width + pixel.x];
    final double alpha = (value >> 24 & 255) / 255, other = pixel.a / 255;
    total += ((value & 255) * alpha - pixel.r * other).abs() +
        ((value >> 8 & 255) * alpha - pixel.g * other).abs() +
        ((value >> 16 & 255) * alpha - pixel.b * other).abs();
  }
  return total / (frame.width * frame.height * 3);
}

void main() {
  late final Atlas atlas;
  final LandscapeCatalog catalog = LandscapeCatalog(repositoryBundle('..', 'landscapes'));
  setUpAll(() async => atlas = await repositoryAtlas('..'));

  im.Image image(String name) =>
      im.decodeWebP(File('lib/assets/stills/$name.webp').readAsBytesSync())!;

  for (final Foundation type in Foundation.values) {
    test('${type.name} matches its template, region and samples', () async {
      final RegionVolume area = bundledRegion(type);
      final GalleryEntry expected = describe(type, catalog, area, bundledSamples(type));
      final GalleryEntry entry = type.entry;
      expect(entry.habitats, expected.habitats);
      expect(
        (entry.edition, entry.counts, entry.places, entry.x, entry.z, entry.floor, entry.height, entry.cut),
        (expected.edition, expected.counts, expected.places, expected.x, expected.z, expected.floor, expected.height, expected.cut),
      );
      final RegionOrbit resting = RegionOrbit(type.blankRegion.renderer(atlas));
      expect(resting.area.limits, area.limits);
      expect((resting.width, resting.height), (stillWidth, stillHeight));
      expect(resting.area.cavities.hasOpenings, isFalse);
      final (Pixels frame, Pixels sharp) = await still(area, atlas, entry.cut);
      expect(difference(frame, image(type.name)), lessThan(4));
      expect(difference(sharp, image('${type.name}-2x')), lessThan(4));
      final im.Image places = image('${type.name}-places');
      expect((places.width, places.height), (entry.places * placeSize, placeSize));
    });
  }

  test('the template list has one picture per template', () {
    final im.Image strip = image('templates');
    expect((strip.width, strip.height), (Foundation.values.length * thumbnailSize, thumbnailSize));
  });
}
