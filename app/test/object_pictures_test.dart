import 'dart:typed_data';

import 'package:iris_studio/atlas.dart';
import 'package:iris_studio/iob.dart';
import 'package:iris_studio/iris_noise.dart';
import 'package:iris_studio/object_pictures.dart';
import 'package:iris_studio/object_wall.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/pack_kinds.dart';
import 'package:iris_studio/pixels.dart';
import 'package:iris_studio/preview.dart' show Voxel;
import 'package:iris_studio/recipes.dart';
import 'package:iris_studio/sketches.dart';
import 'package:test/test.dart';

import 'smooth_iris.dart';

Uint8List _object(String block, [int height = 1]) => encodeFixedObject(1, height, 1, <Voxel>[
  for (int y = 0; y < height; y++) (x: 0, y: y - height ~/ 2, z: 0, block: block),
]);

/// Counts what is drawn.
class _Counted extends LocalSketches {
  int grown = 0, drawn = 0;
  _Counted() : super(() async => SmoothIris() as IrisNoise);
  @override
  SketchJob<Uint8List> variant(Pack pack, String file, int number) {
    grown++;
    return super.variant(pack, file, number);
  }

  @override
  SketchJob<Pixels?> objectPicture(Uint8List object, Atlas atlas, int pixels) {
    drawn++;
    return super.objectPicture(object, atlas, pixels);
  }
}

void main() {
  final Atlas atlas = Atlas(const <String, Uint8List>{}, const <String, Uint8List>{}, sourceLabel: '');
  final WallObject file = WallObject(PackKind.objects, 'objects/a.iob', null, 'A');
  final WallObject variant = WallObject(PackKind.objects, 'procedural/t.json', 1, 'T');
  final Pack pack = Pack('trial', <String, Uint8List>{'objects/a.iob': _object('minecraft:stone')})
      .write('procedural/t.json', recipeTemplate(recipeTemplates.first));

  test('an object is drawn once for as long as it stays the same', () async {
    final _Counted sketches = _Counted();
    final ObjectPictures pictures = ObjectPictures();
    final Raster? image = await pictures.draw(sketches, pack, atlas, file, 64).result;
    final Pack other = pack.write('biomes/b.json', <String, dynamic>{});
    expect(pictures.ready(pictures.fileOf(other, file), atlas, 64), same(image));
    expect(pictures.ready(pictures.fileOf(other, file), atlas, 96), isNull);
    final Pack edited = pack.write('objects/a.iob', _object('minecraft:stone', 3));
    expect(pictures.ready(pictures.fileOf(edited, file), atlas, 64), isNull);
    expect(pictures.ready(pictures.fileOf(pack.remove('objects/a.iob'), file), atlas, 64), isNull);
    expect(sketches.drawn, 1);
  });

  test('a variant is grown again only after an edit of its recipe', () async {
    final _Counted sketches = _Counted();
    final ObjectPictures pictures = ObjectPictures();
    expect(pictures.fileOf(pack, variant), isNull);
    final Raster? image = await pictures.draw(sketches, pack, atlas, variant, 64).result;
    final Uint8List grown = pictures.fileOf(pack, variant)!;
    expect(pictures.ready(grown, atlas, 64), same(image));
    await pictures.draw(sketches, pack.write('biomes/b.json', <String, dynamic>{}), atlas, variant, 96).result;
    expect((sketches.grown, sketches.drawn), (1, 2));
    final Pack edited = pack.write('procedural/t.json', <String, dynamic>{...recipeTemplate(recipeTemplates.first), 'seed': 99});
    expect(pictures.fileOf(edited, variant), isNull);
    expect(await pictures.load(sketches, edited, variant).result, isNot(grown));
    expect(sketches.grown, 2);
  });

  test('variants stay below their limit, the last used one longest', () async {
    final _Counted sketches = _Counted();
    final Uint8List one = await sketches.variant(pack, 'procedural/t.json', 0).result;
    final ObjectPictures pictures = ObjectPictures(variantBytes: one.length * 5 ~/ 2);
    WallObject at(int i) => WallObject(PackKind.objects, 'procedural/t.json', i, 'T');
    for (final int i in <int>[0, 1, 0, 2, 3]) {
      await pictures.load(sketches, pack, at(i)).result;
    }
    expect(pictures.variants.bytes, lessThanOrEqualTo(one.length * 5 ~/ 2));
    expect(pictures.fileOf(pack, at(1)), isNull);
    expect(pictures.fileOf(pack, at(3)), isNotNull);
  });

  test('an object without blocks has no picture', () async {
    final Pack empty = pack.write('objects/a.iob', encodeFixedObject(1, 1, 1, const <Voxel>[]));
    expect(await ObjectPictures().draw(_Counted(), empty, atlas, file, 64).result, isNull);
  });
}
