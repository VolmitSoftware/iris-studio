import 'dart:collection';
import 'dart:typed_data';

import 'atlas.dart' show Atlas;
import 'noise_atlas.dart' show PictureQueue, PictureShelf;
import 'object_wall.dart';
import 'pack.dart';
import 'pixels.dart';
import 'preview_inputs.dart';
import 'sketches.dart';

/// The variants that Studio drew, as object files. One counts as long as nothing that it was
/// drawn from changes. Past [limit] bytes the one used longest ago goes first.
class DrawnVariants {
  final int limit;
  final LinkedHashMap<String, ({Uint8List file, PreviewInputs inputs})> _kept =
      LinkedHashMap<String, ({Uint8List file, PreviewInputs inputs})>();
  int bytes = 0;
  DrawnVariants(this.limit);

  Uint8List? ready(Pack pack, String key) {
    final ({Uint8List file, PreviewInputs inputs})? known = _kept.remove(key);
    if (known == null) return null;
    if (!known.inputs.matches(pack)) {
      bytes -= known.file.length;
      return null;
    }
    _kept[key] = known;
    return known.file;
  }

  void put(String key, Uint8List file, PreviewInputs inputs) {
    bytes += file.length - (_kept.remove(key)?.file.length ?? 0);
    _kept[key] = (file: file, inputs: inputs);
    while (bytes > limit && _kept.length > 1) {
      bytes -= _kept.remove(_kept.keys.first)!.file.length;
    }
  }
}

/// The pictures of the wall. They belong to the bytes of an object, so an edited one never
/// shows how it looked before.
class ObjectPictures {
  final PictureQueue queue;
  final PictureShelf shelf;
  final DrawnVariants variants;
  ObjectPictures({int lanes = 6, int pictureBytes = 96 << 20, int variantBytes = 48 << 20})
    : queue = PictureQueue(lanes: lanes),
      shelf = PictureShelf(pictureBytes),
      variants = DrawnVariants(variantBytes);

  /// [object] as a file. Null for a variant that was not drawn yet.
  Uint8List? fileOf(Pack pack, WallObject object) =>
      object.variant == null ? pack.files[object.path] : variants.ready(pack, object.key);

  Raster? ready(Uint8List? file, Atlas atlas, int pixels) => file == null ? null : shelf.take((file, atlas, pixels));

  /// The same as [fileOf], drawn where it has to be.
  SketchJob<Uint8List> load(Sketches sketches, Pack pack, WallObject object) => SketchSteps.job((SketchSteps steps) async {
    if (fileOf(pack, object) case final Uint8List known?) return known;
    final SketchJob<Uint8List> job = sketches.variant(pack, object.path, object.variant!);
    final Uint8List file = await steps(job);
    if (job.inputs case final PreviewInputs inputs?) variants.put(object.key, file, inputs);
    return file;
  });

  /// Null for an object without blocks.
  SketchJob<Raster?> draw(Sketches sketches, Pack pack, Atlas atlas, WallObject object, int pixels) =>
      SketchSteps.job((SketchSteps steps) async {
        final Uint8List file = fileOf(pack, object) ?? await steps(load(sketches, pack, object));
        final Pixels? image = await steps(sketches.objectPicture(file, atlas, pixels));
        if (image != null) shelf.put((file, atlas, pixels), image);
        return image;
      });
}
