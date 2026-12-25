import 'atlas.dart';
import 'caves.dart';
import 'layout_objects.dart';
import 'materials.dart';
import 'pack.dart';
import 'pixels.dart';
import 'preview.dart';
import 'preview_inputs.dart';
import 'resource_render.dart';
import 'schema.dart';
import 'sketches.dart';

/// The width of a small picture. Rows show it at half of that.
const int smallPicture = 88;

const Set<String> _shapes = <String>{
  'generators', 'expressions', 'snippet/generator', 'snippet/generator-layer', 'snippet/style', 'snippet/terrain-3d', //
};

/// A small picture of [file], or null where an icon says more.
SketchJob<Raster?> drawSmall(Pack source, Atlas atlas, Sketches sketches, int seed, String file) {
  final PackTrace pack = PackTrace(source);
  return SketchSteps.job((SketchSteps steps) async {
    try {
      return await _draw(steps, pack, atlas, sketches, seed, file);
    } on FormatException {
      // An unfinished file has nothing to show yet.
      return null;
    }
  }, reads: pack);
}

Future<Raster?> _draw(SketchSteps steps, PackTrace pack, Atlas atlas, Sketches sketches, int seed, String file) async {
  final String type = Schemas.forPath(file);
  if (type == 'images') return _image(PngImage(pack.files[file]!));
  final bool shape = _shapes.contains(type);
  Future<ResourceImage> rendered() => steps(ResourceRenderer(
    pack.source, atlas, sketches, seed,
    small: true, side: smallPicture ~/ 2, interactiveObjects: true,
    // A relief is as large in a row as on its own page.
    alternate: shape, //
  ).render(file));
  if (shape) return (await rendered()).image;
  switch (type) {
    case 'dimensions' || 'regions' || 'image-maps':
      return (await rendered()).image;
    case 'caves' || 'snippet/cave-profile' || 'snippet/cave-field-module':
      return _cave(pack, seed, file);
    case 'entities' || 'spawners' || 'markers' || 'mods':
      return null;
    case 'loot':
      return _items(atlas, pack.read(file)['loot']);
    case 'structures':
      if (pack.read(file)['layout'] case final Json layout) return _layout(pack, atlas, seed, layout);
  }
  if (!file.endsWith('.iob') && !file.endsWith('.json')) return null;
  return (await rendered()).object?.render(atlas, pixels: smallPicture);
}

/// A browser scales the picture itself. A huge one would take too much memory for a row.
Raster? _image(PngImage image) => image.width * image.height <= 1 << 20 ? image : null;

/// One layer of blocks through the middle of the cave.
Raster? _cave(Pack pack, int seed, String file) {
  final Json doc = pack.read(file);
  final Json? noise = file.startsWith('snippet/cave-profile/') ? doc : resolveMaterial(pack, doc['noise']);
  final Json design = <String, dynamic>{...doc, 'noise': ?noise}, dimension = pack.read(pack.dimension);
  final CavePosition at = CavePosition(file, y: caveMiddle(design, WorldHeight.read(dimension, pack)));
  final CaveVolume cave = caveSketch(design, dimension, at, seed, pack: pack, within: (_, int z) => z == at.z);
  return cave.counts[CaveCell.rock.index] == CaveVolume.total ? null : cave.render(CavePlane.x, CaveVolume.n ~/ 2, cell: 1);
}

/// The largest of the first objects of a layout. All of them together are too small to see.
Raster? _layout(Pack pack, Atlas atlas, int seed, Json layout) {
  final LayoutObjects objects = LayoutObjects(pack);
  Model largest = Model();
  for (final String key in objects.keys(layout).take(4)) {
    try {
      final Model model = objects.model(key, seed);
      if (model.voxels.length > largest.voxels.length) largest = model;
    } on FormatException {
      continue;
    }
  }
  return largest.voxels.isEmpty ? null : largest.render(atlas, pixels: smallPicture);
}

/// The first block among [items].
Raster? _items(Atlas atlas, Object? items) {
  if (items is! List<dynamic>) return null;
  for (final Object? item in items) {
    if (item case {'type': final String id}) {
      final String block = id.toLowerCase().split(':').last;
      if (atlas.blocks.contains(block)) return atlas.icon(block);
    }
  }
  return null;
}
