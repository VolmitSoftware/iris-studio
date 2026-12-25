import 'dart:typed_data';

import 'package:archive/archive.dart' show GZipDecoder;
import 'package:iris_studio/atlas.dart';
import 'package:iris_studio/bundle_io.dart';
import 'package:iris_studio/iob.dart';
import 'package:iris_studio/mojang_assets.dart';
import 'package:iris_studio/mojang_io.dart';
import 'package:iris_studio/object_build.dart';
import 'package:iris_studio/object_jobs.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/pixels.dart';
import 'package:iris_studio/preview.dart';
import 'package:iris_studio/preview_inputs.dart';
import 'package:iris_studio/recipes.dart';
import 'package:iris_studio/sketch_codec.dart' show Parcel;
import 'package:test/test.dart';

Uint8List _object(String block, {int height = 1}) =>
    encodeFixedObject(1, height, 1, <Voxel>[for (int y = 0; y < height; y++) (x: 0, y: y - height ~/ 2, z: 0, block: block)]);

/// A recipe that is only the objects it builds in.
Pack _built(List<String> keys) => Pack('trial', <String, Uint8List>{}).write('procedural/hut.json', <String, dynamic>{
  'variants': 3,
  'materials': <dynamic>[<String, dynamic>{'role': 'wall', 'palette': <String, dynamic>{'palette': <dynamic>[<String, dynamic>{'block': 'minecraft:stone'}]}}],
  'parts': <dynamic>[
    for (final String key in keys)
      <String, dynamic>{'object': <String, dynamic>{'place': <dynamic>[key]}},
  ],
});

void main() {
  group('an atlas in a parcel', () {
    late final Atlas plain, textured;
    setUpAll(() async {
      final MojangMedia media = await repositoryMedia('..');
      plain = Atlas(repositoryBundle('..', 'iris/shapes'), const <String, Uint8List>{}, sourceLabel: '');
      textured = plain.withImages(media.textures, sourceLabel: '', modelFiles: media.models);
    });
    const List<String> blocks = <String>['stone', 'oak_log', 'oak_stairs', 'poppy', 'chest', 'water', 'oak_leaves'];

    test('draws the same blocks', () {
      final Parcel sent = atlasParcel(textured);
      final Atlas arrived = parcelAtlas(sent);
      expect(arrived.blocks, textured.blocks);
      for (final String block in blocks) {
        expect(arrived.render(block).rgba, textured.render(block).rgba, reason: block);
      }
    });

    test('sends no byte twice and keeps those of the sender', () {
      final Parcel sent = atlasParcel(textured);
      final int bytes = sent.arrays.fold(0, (int sum, TypedData array) => sum + array.lengthInBytes);
      expect(bytes, lessThan(6 << 20));
      for (final TypedData array in sent.arrays) {
        array.buffer.asUint8List().fillRange(0, array.lengthInBytes, 0xa5);
      }
      expect(textured.render('chest').blank, isFalse);
    });

    test('works without images and with those of a resource pack', () {
      expect(parcelAtlas(atlasParcel(plain)).icon('stone').rgba, plain.icon('stone').rgba);
      final Uint8List red = (Pixels(16, 16)..rgba.fillRange(0, 256, 0xff0000ff)).png();
      final Atlas own = plain.withImages(<String, Uint8List>{'assets/minecraft/textures/block/stone.png': red},
          sourceLabel: '', modelFiles: const <String, String>{'assets/minecraft/models/block/none.json': '{}'});
      expect(parcelAtlas(atlasParcel(own)).render('stone').rgba, own.render('stone').rgba);
      expect(own.render('stone').blank, isFalse);
    });
  });

  test('a variant is the drawing of its recipe, standing on the ground row', () async {
    final Pack pack = Pack('trial', <String, Uint8List>{}).write('procedural/tree.json', recipeTemplate(recipeTemplates.first));
    final Uint8List object = await growVariant(PackTrace(pack), 'procedural/tree.json', 1, (_) async => pack.files);
    final Recipe recipe = Recipe(pack.read('procedural/tree.json'));
    final Model grown = Growth(pack, recipe, recipe.seed, 1).model(), read = FixedObject.read(object).model;
    expect(objectSize(object), (grown.size.width, grown.size.height, grown.size.depth));
    expect(read.materials, grown.materials);
    expect(read.voxels.map((Voxel voxel) => voxel.y).reduce((int a, int b) => a < b ? a : b), -(grown.size.height ~/ 2));
  });

  test('a variant gets the objects it builds in from elsewhere', () async {
    final Pack bare = _built(<String>['a', 'b']);
    final List<Set<String>> asked = <Set<String>>[];
    final PackTrace trace = PackTrace(bare);
    final Uint8List object = await growVariant(trace, 'procedural/hut.json', 0, (Set<String> paths) async {
      asked.add(paths);
      return <String, Uint8List>{for (final String path in paths) path: _object('minecraft:gold_block', height: 3)};
    });
    expect(asked.expand((Set<String> paths) => paths), unorderedEquals(<String>['objects/a.iob', 'objects/b.iob']));
    expect(objectBlocks(object), contains('minecraft:gold_block'));
    final Pack whole = bare.edit(<String, Uint8List?>{'objects/a.iob': _object('minecraft:gold_block', height: 3)});
    expect(trace.inputs.paths, containsAll(<String>['procedural/hut.json', 'objects/a.iob']));
    expect(PreviewInputs.read(trace.inputs.toJson(), whole).matches(whole.write('biomes/x.json', <String, dynamic>{})), isTrue);
    expect(PreviewInputs.read(trace.inputs.toJson(), whole).matches(whole.edit(<String, Uint8List?>{'objects/a.iob': _object('minecraft:stone')})), isFalse);
  });

  test('a variant that has nothing to draw says so', () async {
    final Pack bare = _built(<String>['a']);
    await expectLater(growVariant(PackTrace(bare), 'procedural/hut.json', 0, (_) async => const <String, Uint8List>{}), throwsFormatException);
  });

  test('a schematic reads back as the same object', () {
    final Uint8List object = _object('minecraft:oak_log[axis=y]', height: 4), file = objectSchematic(object);
    expect(GZipDecoder().decodeBytes(file).sublist(0, 3), <int>[10, 0, 9]);
    final ObjectBuild back = readBuild('tower.schem', file, air: false);
    expect(objectSize(back.object), objectSize(object));
    expect(back.states, <String, int>{'minecraft:oak_log[axis=y]': 4});
  });

  test('an object without blocks has no picture', () {
    final Atlas atlas = Atlas(const <String, Uint8List>{}, const <String, Uint8List>{}, sourceLabel: '');
    expect(objectImage(encodeFixedObject(2, 2, 2, const <Voxel>[]), atlas, 64), isNull);
    final Pixels small = objectImage(_object('minecraft:stone'), atlas, 64)!;
    expect((small.width, small.height, small.blank), (64, 64, false));
    final Pixels row = objectImage(
      encodeFixedObject(1, 40, 1, <Voxel>[for (int y = 0; y < 40; y++) (x: 0, y: y - 20, z: 0, block: 'minecraft:stone')]),
      atlas,
      64,
    )!;
    expect((row.width < 32, row.height), (true, 64));
  });
}
