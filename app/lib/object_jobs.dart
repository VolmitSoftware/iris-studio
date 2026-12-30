import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:archive/archive.dart' show GZipEncoder;

import 'atlas.dart';
import 'block_file.dart';
import 'bundle.dart';
import 'iob.dart';
import 'leaf_fix.dart' show LeafFix;
import 'mojang_assets.dart' show mojangFiles;
import 'object_build.dart';
import 'iris_noise.dart';
import 'pack_noise.dart';
import 'object_file.dart';
import 'pack.dart';
import 'pixels.dart';
import 'preview.dart';
import 'preview_inputs.dart';
import 'recipes.dart';
import 'sketch_codec.dart';
import 'sketches.dart' show ModelSource;

/// The variant [number] of the recipe [file] as an object file, drawn by Studio. Object files
/// that the recipe builds in come from [models] where the pack is without them.
Future<Uint8List> growVariant(PackTrace pack, String file, int number, ModelSource models, {Future<PackNoise> Function()? fields}) async {
  Pack source = pack.source;
  final Set<String> asked = <String>{};
  while (true) {
    final PackTrace reads = PackTrace(source);
    final Recipe recipe = Recipe(reads.read(file));
    Model? model;
    if (recipe.issues.isEmpty) {
      final bool embedded = recipe.nodes.any((part) => part.kind == 'object' || part.file != null);
      final PackNoise? noise = recipe.warps.isNotEmpty || embedded ? await fields?.call() : null;
      WarpSample? sample(Json style, int seed) =>
          noise == null ? null : FieldReader(noise.field(reads, NoiseKind.style, style, seed)).at;
      model = Growth(reads, recipe, recipe.seed, number, warpField: sample).model();
    }
    final PreviewInputs inputs = reads.inputs;
    pack.absorb(inputs);
    if (model == null) throw FormatException(recipe.issues.first);
    final Set<String> missing = <String>{
      for (final String path in inputs.paths)
        if (path.startsWith('objects/') && !source.files.containsKey(path) && asked.add(path)) path,
    };
    if (missing.isEmpty) return modelObject(model);
    final Map<String, Uint8List> found = await models(missing);
    source = source.edit(<String, Uint8List?>{for (final String path in missing) path: ?found[path]});
  }
}

/// [model] as an object file with its lowest block on the ground row and the origin in the middle.
Uint8List modelObject(Model model) {
  if (model.voxels.isEmpty) throw const FormatException('This variant has no blocks.');
  final ({int width, int height, int depth}) size = model.size;
  int left = 1 << 30, bottom = 1 << 30, front = 1 << 30;
  for (final Voxel voxel in model.voxels) {
    left = math.min(left, voxel.x);
    bottom = math.min(bottom, voxel.y);
    front = math.min(front, voxel.z);
  }
  return encodeFixedObject(size.width, size.height, size.depth, <Voxel>[
    for (final Voxel voxel in model.voxels)
      (
        x: voxel.x - left - size.width ~/ 2,
        y: voxel.y - bottom - size.height ~/ 2,
        z: voxel.z - front - size.depth ~/ 2,
        block: voxel.block,
      ),
  ]);
}

/// How many times the width of a block fits into the picture of a small object.
const double _smallest = 10;

/// The picture of an object file, [pixels] wide or high. Null for one without blocks. A small
/// object has room around it instead of large blocks.
Pixels? objectImage(Uint8List object, Atlas atlas, int pixels) {
  final Model model = FixedObject.read(object).model;
  if (model.voxels.isEmpty) return null;
  final Pixels image = model.render(atlas, pixels: pixels, maxScale: pixels / _smallest);
  if (image.width >= pixels || image.height >= pixels) return image;
  return Pixels(pixels, pixels)..draw(image, (pixels - image.width) ~/ 2, (pixels - image.height) ~/ 2);
}

/// An object file as a schematic that WorldEdit loads.
Uint8List objectSchematic(Uint8List object) {
  final BytesBuilder file = BytesBuilder(copy: false);
  blockFile(objectCut(ObjectFile.read(object)), BlockFormat.schematic).forEach(file.add);
  return GZipEncoder().encodeBytes(file.takeBytes());
}

/// Bytes for another thread. The sender keeps its own.
Parcel bytesParcel(Uint8List bytes, [Json meta = const <String, dynamic>{}]) =>
    Parcel(<String, dynamic>{...meta}, <TypedData>[Uint8List.fromList(bytes)]);

Parcel imageParcel(Pixels? image) =>
    image == null ? Parcel(<String, dynamic>{}) : Parcel(<String, dynamic>{'width': image.width, 'height': image.height}, <TypedData>[image.rgba]);

Pixels? parcelImage(Parcel parcel) =>
    parcel.arrays.isEmpty ? null : Pixels.view(parcel.meta['width'], parcel.meta['height'], parcel.arrays.single as Uint32List);

Parcel buildParcel(ObjectBuild build) => bytesParcel(build.object, <String, dynamic>{'states': build.states, 'left': build.left});

ObjectBuild parcelBuild(Parcel parcel) => ObjectBuild(
  parcel.arrays.single as Uint8List,
  Map<String, int>.from(parcel.meta['states']),
  Map<String, int>.from(parcel.meta['left']),
);

/// The object goes along only when it is another one.
Parcel leavesParcel(LeafFix fix) => Parcel(<String, dynamic>{'counts': fix.counts}, <TypedData>[if (fix.needed) fix.object]);

LeafFix parcelLeaves(Parcel parcel, Uint8List before) =>
    LeafFix.of(parcel.arrays.isEmpty ? before : parcel.arrays.single as Uint8List, List<int>.from(parcel.meta['counts']));

BlockTable _table<V>(Map<String, V> files, Uint8List Function(V file) bytes) => switch (files) {
  final Blocks<V> blocks => blocks.table,
  _ => (bundled(<String, Uint8List>{
      for (final MapEntry<String, V> file in files.entries) file.key: bytes(file.value),
    }) as Blocks<Uint8List>).table,
};

/// An atlas for a thread that draws blocks. Files that share their bytes send them once.
Parcel atlasParcel(Atlas atlas) {
  final List<TypedData> arrays = <TypedData>[];
  final Map<Uint8List, int> sent = Map<Uint8List, int>.identity();
  int add(TypedData array) {
    arrays.add(array);
    return arrays.length - 1;
  }

  Json files(BlockTable table) => <String, dynamic>{
    'names': table.names,
    'places': add(switch (table.places) {
      final Int32List places => Int32List.fromList(places),
      final TypedData places => Uint32List.fromList(places as Uint32List),
    }),
    'blocks': <int>[for (final Uint8List block in table.blocks) sent[block] ??= add(Uint8List.fromList(block))],
  };
  final (
    shapes: Map<String, Uint8List> shapes,
    images: Map<String, Uint8List> images,
    models: Map<String, String> models,
    mods: Map<String, Uint8List> mods,
  ) = atlas.sources;
  return Parcel(<String, dynamic>{
    'shapes': files(_table(shapes, (Uint8List file) => file)),
    'images': files(_table(images, (Uint8List file) => file)),
    'models': files(_table(models, utf8.encode)),
    'mods': files(_table(mods, (Uint8List file) => file)),
  }, arrays);
}

Atlas parcelAtlas(Parcel parcel) {
  Map<String, V> files<V>(String name, V Function(Uint8List bytes) read) {
    final Json sent = parcel.meta[name];
    final BlockTable table = (
      names: Map<String, int>.from(sent['names']),
      places: parcel.arrays[sent['places'] as int],
      blocks: <Uint8List>[for (final int block in List<int>.from(sent['blocks'])) parcel.arrays[block] as Uint8List],
    );
    if (table.places is Int32List) return mojangFiles<V>(table, read);
    return switch (bundleOf(table)) {
      final Map<String, V> files => files,
      final Map<String, Uint8List> files => files.map((String name, Uint8List file) => MapEntry<String, V>(name, read(file))),
    };
  }

  return Atlas(
    files<Uint8List>('shapes', (Uint8List bytes) => bytes),
    files<Uint8List>('images', (Uint8List bytes) => bytes),
    modelFiles: files<String>('models', utf8.decode),
    mods: files<Uint8List>('mods', (Uint8List bytes) => bytes),
    sourceLabel: '',
  );
}
