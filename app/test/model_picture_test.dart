import 'dart:math' as math;

import 'package:image/image.dart' as im;
import 'package:iris_studio/atlas.dart';
import 'package:iris_studio/block_joins.dart';
import 'package:iris_studio/bundle_io.dart';
import 'package:iris_studio/mojang_assets.dart';
import 'package:iris_studio/mojang_io.dart';
import 'package:iris_studio/pixels.dart';
import 'package:iris_studio/preview.dart';
import 'package:test/test.dart';

import 'drawn.dart';

/// The same picture from the operations of the image package.
Pixels _composed(Atlas atlas, Model model,
    {int angle = 0, double fraction = 1, int pixels = 720, double maxScale = 7, String? highlight}) {
  final List<({int u, int v, int depth, String block})> all = <({int u, int v, int depth, String block})>[
    for (final Voxel p in model.voxels)
      if (<(int, int)>[(p.x, p.z), (-p.z, p.x), (-p.x, -p.z), (p.z, -p.x)][angle % 4] case (final int x, final int z))
        (u: 2 * (x - z), v: x + z - 2 * p.y, depth: x + z + p.y, block: p.block),
  ];
  int edgeOf(Iterable<int> values, int Function(int, int) pick) => values.reduce(pick);
  final int left = edgeOf(all.map((p) => p.u), math.min) - 3, top = edgeOf(all.map((p) => p.v), math.min) - 3;
  final int width = edgeOf(all.map((p) => p.u), math.max) - left + 3;
  final int height = edgeOf(all.map((p) => p.v), math.max) - top + 3;
  final List<({int u, int v, int depth, String block})> drawn = all.sublist(0, (all.length * fraction).ceil());
  final List<int> depths = drawn.map((p) => p.depth).toSet().toList()..sort();
  final List<({int u, int v, int depth, String block})> shown = <({int u, int v, int depth, String block})>[
    for (final int depth in depths) ...drawn.where((p) => p.depth == depth),
  ];
  final double scale = math.min(maxScale, pixels / math.max(width, height));
  final int edge = math.max(2, (scale * 4.25).round());
  final im.Image canvas =
      im.Image(width: (width * scale).ceil(), height: (height * scale).ceil(), numChannels: 4);
  final Map<String, im.Image> tiles = <String, im.Image>{};
  im.Image fit(im.Image sprite) => im.copyResize(sprite, width: edge, height: edge);
  for (final p in shown) {
    tiles[p.block] ??= fit(Model.blockSprite(atlas, p.block, angle).image);
  }
  if (!tiles.values.any((im.Image tile) => tile.any((im.Pixel p) => p.a != 0))) {
    tiles.updateAll((String block, _) => fit(Model.diagramBlock(block.split(':').last.split('[').first).image));
  }
  for (final MapEntry<String, im.Image>(:String key, :im.Image value) in tiles.entries) {
    if (highlight == null || key == highlight) continue;
    for (final im.Pixel pixel in value) {
      pixel.a = pixel.a * .12;
    }
  }
  for (final p in shown) {
    im.compositeImage(canvas, tiles[p.block]!,
        dstX: ((p.u - left) * scale).round() - edge ~/ 2, dstY: ((p.v - top) * scale).round() - edge ~/ 2);
  }
  return Pixels.of(canvas);
}

void main() {
  late final Atlas textured, plain;
  setUpAll(() async {
    final MojangMedia media = await repositoryMedia('..');
    plain = Atlas(repositoryBundle('..', 'iris/shapes'), const {}, sourceLabel: 'none');
    textured = plain.withImages(media.textures, sourceLabel: 'client', modelFiles: media.models);
  });

  Model cloud(int seed, int count, int span) {
    const List<String> blocks = <String>[
      'minecraft:stone', 'minecraft:oak_log[axis=x]', 'minecraft:oak_leaves', 'minecraft:light_blue_stained_glass',
      'minecraft:ice', 'minecraft:water', 'minecraft:oak_stairs[facing=east,half=top]', 'minecraft:poppy', 'minecraft:air',
    ];
    final math.Random random = math.Random(seed);
    final Model model = Model();
    for (int i = 0; i < count; i++) {
      model.voxels.add((
        x: random.nextInt(span) - span ~/ 2, y: random.nextInt(span) - 3, z: random.nextInt(span),
        block: blocks[random.nextInt(blocks.length)],
      ));
    }
    return model;
  }

  void same(Atlas atlas, Model model, {int angle = 0, double fraction = 1, int pixels = 720, String? highlight}) {
    final Pixels drawn = model.render(atlas, angle: angle, fraction: fraction, pixels: pixels, highlight: highlight);
    final Pixels expected =
        _composed(atlas, model.joined, angle: angle, fraction: fraction, pixels: pixels, highlight: highlight);
    expect((drawn.width, drawn.height), (expected.width, expected.height));
    expect(drawn.rgba, expected.rgba);
  }

  test('a model looks as the image package composes it', () {
    for (int angle = 0; angle < 4; angle++) {
      same(textured, cloud(angle, 60, 5), angle: angle);
      same(textured, cloud(angle + 4, 900, 14), angle: angle, pixels: 140);
    }
    same(textured, cloud(8, 3000, 60), pixels: 140);
    same(textured, cloud(9, 3000, 300), pixels: 90);
    same(textured, cloud(10, 400, 9), fraction: .4);
    same(textured, cloud(11, 400, 9), highlight: 'minecraft:ice');
  });

  test('a model without block images shows material diagrams', () {
    same(plain, cloud(12, 300, 9), pixels: 200);
    same(plain, cloud(13, 300, 9), highlight: 'minecraft:stone');
  });

  test('a single block and an empty model', () {
    same(textured, Model()..voxels.add((x: 4, y: -9, z: 2, block: 'minecraft:glass')));
    final Pixels empty = Model().render(textured);
    expect((empty.width, empty.height), (42, 42));
    expect(empty.rgba.every((int pixel) => pixel == 0), isTrue);
  });
}
