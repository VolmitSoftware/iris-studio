import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as im;
import 'package:iris_studio/atlas.dart';
import 'package:iris_studio/bundle_io.dart';
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/gallery.dart';
import 'package:iris_studio/landscapes.dart';
import 'package:iris_studio/mojang_io.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/pixels.dart';
import 'package:iris_studio/preview.dart';
import 'package:iris_studio/region.dart';
import 'package:iris_studio/samples.dart';
import 'package:iris_studio/still.dart';

/// Twice the size the welcome screen shows them at.
const int thumbnailSize = 92, placeSize = 84;

RegionVolume bundledRegion(Foundation type) => RegionVolume.read(
  Uint8List.fromList(gzip.decode(File('lib/assets/regions/${type.name}.gz').readAsBytesSync())),
);

TerrainSamples bundledSamples(Foundation type) =>
    TerrainSamples(repositoryBundle('..', 'samples/${type.name}'));

GalleryEntry describe(Foundation type, LandscapeCatalog catalog, RegionVolume area, TerrainSamples samples) {
  final Creation draft = Creation(type, catalog: catalog)
    ..key = 'preview'
    ..name = type.title;
  final Pack pack = draft.build();
  String count(String noun, List<String> folders) {
    final int n = pack.files.keys.where((String path) => folders.contains(path.split('/').first)).length;
    return '$n $noun${n == 1 ? '' : 's'}';
  }
  if (area.chunks != 32) throw StateError('Expected an MCA region for ${type.name}');
  return (
    edition: draft.edition,
    counts: <String>[
      count('region', const <String>['regions']),
      count('biome', const <String>['biomes']),
      count('terrain shape', const <String>['generators']),
      count('object', const <String>['objects', 'procedural']),
    ].join('   ·   '),
    habitats: <(String, int)>[for (final Habitat habitat in draft.selectedHabitats) (habitat.name, habitat.color)],
    places: samples.count,
    x: area.x,
    z: area.z,
    floor: area.floor,
    height: area.height,
    cut: type.roof ? draft.sea + 49 : null,
  );
}

/// What a region shows before anyone touches it, in the size of the window
/// and with the detail that follows on a screen with more pixels.
Future<(Pixels, Pixels)> still(RegionVolume area, Atlas atlas, int? cut) async {
  final RegionOrbit view = RegionOrbit(area.renderer(atlas))..bounds = area.limits.withCut('Y', cut);
  final Pixels frame = view.render();
  if ((frame.width, frame.height) != (stillWidth, stillHeight)) throw StateError('Unexpected region frame');
  final Pixels? sharp = await view.refine(null, const RegionCrop(0, 0, stillWidth, stillHeight, 2), () => true);
  return (frame, sharp!);
}

im.Image _image(Raster source) => im.decodePng(source.png())!;

im.Image _square(im.Image source, int size) => im.copyResize(
  source,
  width: size,
  height: size,
  maintainAspect: true,
  interpolation: im.Interpolation.average,
);

im.Image strip(List<im.Image> pictures, int size) {
  final im.Image out = im.Image(width: size * pictures.length, height: size, numChannels: 4);
  for (final (int i, im.Image picture) in pictures.indexed) {
    im.compositeImage(out, _square(picture, size), dstX: i * size, blend: im.BlendMode.direct);
  }
  return out;
}

String source(Map<Foundation, GalleryEntry> rows) {
  final StringBuffer out = StringBuffer("part of 'gallery.dart';\n\nconst Map<Foundation, GalleryEntry> galleryEntries = <Foundation, GalleryEntry>{\n");
  String quoted(String text) => "'${text.replaceAll(r'\', r'\\').replaceAll("'", r"\'").replaceAll(r'$', r'\$')}'";
  rows.forEach((Foundation type, GalleryEntry row) {
    out.writeln('  Foundation.${type.name}: (');
    out.writeln('    edition: ${quoted(row.edition)},');
    out.writeln('    counts: ${quoted(row.counts)},');
    out.writeln('    habitats: <(String, int)>[');
    for (final (String name, int color) in row.habitats) {
      out.writeln('      (${quoted(name)}, 0x${color.toRadixString(16)}),');
    }
    out.writeln('    ],');
    out.writeln('    places: ${row.places}, x: ${row.x}, z: ${row.z}, floor: ${row.floor}, height: ${row.height}, cut: ${row.cut},');
    out.writeln('  ),');
  });
  out.writeln('};');
  return '$out';
}

void _webp(im.Image image, String name, Directory work, {int quality = 82}) {
  final File png = File('${work.path}/$name.png')..writeAsBytesSync(im.encodePng(image));
  final ProcessResult result = Process.runSync('cwebp', <String>[
    '-quiet', '-q', '$quality', '-alpha_q', '90', '-m', '6', '-sharp_yuv',
    png.path, '-o', 'lib/assets/stills/$name.webp',
  ]);
  if (result.exitCode != 0) throw StateError('cwebp: ${result.stderr}');
}

/// Needs cwebp from the libwebp tools.
Future<void> main() async {
  final Atlas atlas = await repositoryAtlas('..');
  final LandscapeCatalog catalog = LandscapeCatalog(repositoryBundle('..', 'landscapes'));
  final Landscape landscape = Landscape(atlas);
  final Directory work = Directory.systemTemp.createTempSync('gallery-');
  Directory('lib/assets/stills').createSync();
  try {
    final Map<Foundation, GalleryEntry> rows = <Foundation, GalleryEntry>{};
    final List<im.Image> thumbnails = <im.Image>[];
    for (final Foundation type in Foundation.values) {
      final RegionVolume area = bundledRegion(type);
      final TerrainSamples samples = bundledSamples(type);
      final GalleryEntry row = rows[type] = describe(type, catalog, area, samples);
      thumbnails.add(_image(area.renderer(atlas).render(cut: row.cut)));
      final (Pixels frame, Pixels sharp) = await still(area, atlas, row.cut);
      // The start page waits for this one.
      _webp(_image(frame), type.name, work, quality: 68);
      _webp(_image(sharp), '${type.name}-2x', work);
      _webp(strip(<im.Image>[
        for (int i = 0; i < math.max(1, row.places); i++) _image(landscape.surface(samples.chunk(i), cut: row.cut)),
      ], placeSize), '${type.name}-places', work);
      stdout.writeln('${type.name}   ${row.counts}');
    }
    _webp(strip(thumbnails, thumbnailSize), 'templates', work);
    File('lib/gallery_data.dart').writeAsStringSync(source(rows));
  } finally {
    work.deleteSync(recursive: true);
  }
}
