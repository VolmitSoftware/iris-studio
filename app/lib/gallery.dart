import 'dart:typed_data';

import 'creation.dart' show Foundation;
import 'region.dart';

part 'gallery_data.dart';

/// What the welcome screen says about a template without loading its files.
/// Written by app/tool/gallery.dart together with the pictures in assets/stills.
typedef GalleryEntry = ({
  String edition,
  String counts,
  List<(String name, int color)> habitats,
  int places,
  int x,
  int z,
  int floor,
  int height,
  int? cut,
});

extension GalleryStill on Foundation {
  GalleryEntry get entry => galleryEntries[this]!;

  /// The lowest blocks with the limits of the template's region, for the
  /// sliders beside its still picture. Air above them keeps the frame of a
  /// tall world as low as the picture.
  RegionVolume get blankRegion => RegionVolume.arrays(
    entry.x, entry.z, entry.floor, entry.height, const <String>['stone', 'air'],
    Uint32List.fromList(<int>[0, 1 << 16 | 1]), Uint32List(512 * 512 + 1)..fillRange(1, 512 * 512 + 1, 2),
    cavityRuns: Uint32List(0), cavityOffsets: Uint32List(512 * 512 + 1), openings: false);
}
