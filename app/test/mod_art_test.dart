import 'dart:convert';
import 'dart:typed_data';

import 'package:iris_studio/atlas.dart';
import 'package:iris_studio/bundle.dart';
import 'package:iris_studio/mojang_assets.dart';
import 'package:iris_studio/mojang_io.dart';
import 'package:iris_studio/bundle_io.dart';
import 'package:iris_studio/object_jobs.dart';
import 'package:iris_studio/pixels.dart';
import 'package:iris_studio/preview.dart';
import 'package:iris_studio/region.dart' show blockColor;
import 'package:test/test.dart';

import 'mod_sample.dart';

void main() {
  late final Atlas plain, atlas, offline;
  late final Map<String, String> game;
  setUpAll(() async {
    final MojangMedia media = await repositoryMedia('..');
    final Atlas shapes = Atlas(repositoryBundle('..', 'iris/shapes'), const <String, Uint8List>{}, sourceLabel: '');
    plain = shapes.withImages(media.textures, sourceLabel: '', modelFiles: media.models);
    atlas = shapes.withImages(media.textures, sourceLabel: '', modelFiles: media.models, mods: bundled(sampleMedia()));
    offline = shapes.withImages(const <String, Uint8List>{}, sourceLabel: '', mods: bundled(sampleMedia()));
    game = media.models;
  });
  const List<String> drawn = <String>['tinker:tin_ore', 'tinker:tin_lamp', 'tinker:tin_leaves', 'tinker:tin_flower'];
  Set<int> top(String block, [Map<String, String> state = const <String, String>{}]) =>
      atlas.face(block, state, 'up').toSet();

  test('an atlas calls blocks by their id, without the namespace of the game', () {
    expect(atlasName('minecraft:oak_log[axis=x]'), 'oak_log');
    expect(atlasName('stone'), 'stone');
    expect(atlasName('tinker:tin_lamp[lit=true]'), 'tinker:tin_lamp');
  });

  test('blocks of a mod have the models and textures of its jar', () {
    for (final String block in drawn) {
      expect(plain.knows(block), isFalse, reason: block);
      expect(atlas.knows(block), isTrue, reason: block);
      expect(atlas.render(block).blank, isFalse, reason: block);
    }
    expect(top('tinker:tin_ore'), <int>{copperRed});
    expect(atlas.shape('tinker:tin_ore', const <String, String>{}), isNull);
    expect(atlas.shape('tinker:tin_flower', const <String, String>{})!.hasPlanes, isTrue);
  });

  test('a model that is not in the jar leaves the block plain', () {
    for (final String block in <String>['tinker:tin_engine', 'tinker:broken', 'tinker:nothing', 'other:tin_ore']) {
      expect(atlas.knows(block), isFalse, reason: block);
      expect(atlas.shape(block, const <String, String>{}), isNull, reason: block);
    }
    expect(Model.blockSprite(atlas, 'tinker:tin_engine', 0).rgba, Model.blockSprite(atlas, 'minecraft:stone', 0).rgba);
  });

  test('a state that is left out has its usual value', () {
    expect(top('tinker:tin_lamp'), <int>{0xff00ff00});
    expect(top('tinker:tin_lamp', const <String, String>{'lit': 'true'}), <int>{copperRed});
  });

  test('an animated texture shows its first frame', () {
    final Pixels texture = atlas.texture('tinker:block/tin_lamp');
    expect((texture.width, texture.height), (16, 16));
    expect(texture.rgba.toSet(), <int>{0xff00ff00});
  });

  test('grey leaves get the colour of leaves', () {
    final int leaf = top('tinker:tin_leaves').single;
    expect(leaf >> 8 & 255, greaterThan(leaf & 255));
    expect(leaf >> 8 & 255, greaterThan(leaf >> 16 & 255));
  });

  test('sprites and colours of a volume name the block with its mod', () {
    expect(Model.blockSprite(atlas, 'tinker:tin_ore', 0).rgba, atlas.render('tinker:tin_ore').rgba);
    expect(blockColor(atlas, 'tinker:tin_ore') & 255, greaterThan(blockColor(atlas, 'tinker:tin_ore') >> 16 & 255));
  });

  test('the namespace has no part in the colour of a block without a picture', () {
    expect(Model.materialColor('spice:marble'), Model.materialColor('marble'));
  });

  test('items show their layers or their block', () {
    expect(atlas.item('tinker:tin_ingot')!.rgba.toSet(), <int>{0xffff8000});
    expect(atlas.item('tinker:tin_ingot')!.width, 64, reason: 'rows draw it larger than its texture');
    expect(atlas.item('tinker:tin_ore')!.rgba, atlas.icon('tinker:tin_ore').rgba);
    expect(atlas.item('tinker:nothing'), isNull);
    expect(atlas.item('minecraft:stone')!.rgba, atlas.icon('stone').rgba);
    expect(atlas.item('minecraft:diamond'), isNull);
  });

  test('blocks of a mod look the same without the files of the game', () {
    for (final String block in drawn) {
      expect(offline.knows(block), isTrue, reason: block);
      expect(offline.render(block).rgba, atlas.render(block).rgba, reason: block);
      expect(offline.icon(block).rgba, atlas.icon(block).rgba, reason: block);
      expect(offline.drawnIcon(block)!.rgba, atlas.icon(block).rgba, reason: block);
      expect(offline.face(block, const <String, String>{}, 'south'), atlas.face(block, const <String, String>{}, 'south'), reason: block);
    }
    expect(offline.item('tinker:tin_ingot')!.rgba, atlas.item('tinker:tin_ingot')!.rgba);
    expect(offline.showsItem('tinker:tin_ingot'), isTrue);
    expect(offline.item('tinker:tin_ore')!.rgba, atlas.item('tinker:tin_ore')!.rgba);
    expect(offline.icon('tinker:tin_engine').rgba, Model.diagramBlock('tinker:tin_engine').rgba);
    expect(offline.icon('stone').rgba, Model.diagramBlock('stone').rgba);
  });

  test('blocks of the game stay in a picture next to those of a mod when their images are missing', () {
    Set<int> seen(List<String> row) {
      final Model model = Model()
        ..voxels.addAll(<Voxel>[for (final (int x, String block) in row.indexed) (x: x * 2, y: 0, z: 0, block: block)]);
      return model.render(offline).rgba.toSet();
    }

    expect(seen(<String>['minecraft:stone', 'tinker:tin_ore']), <int>{...seen(<String>['minecraft:stone']), ...seen(<String>['tinker:tin_ore'])});
  });

  test('the shapes that mods build on are those of the game', () {
    const List<String> sides = <String>['up', 'down', 'east', 'west', 'south', 'north'];
    const Map<String, String> parents = <String, String>{
      'cube': 'down up north east south west',
      'cube_all': 'all',
      'cube_mirrored_all': 'all',
      'cube_column': 'end side',
      'cube_column_horizontal': 'end side',
      'cube_column_mirrored': 'end side',
      'cube_bottom_top': 'bottom top side',
      'orientable': 'front side top',
      'orientable_with_bottom': 'bottom front side top',
      'leaves': 'all',
      'cross': 'cross',
      'tinted_cross': 'cross',
      'crop': 'crop',
      'slab': 'bottom side top',
      'slab_top': 'bottom side top',
    };
    final Set<String> names = <String>{for (final String open in parents.values) ...open.split(' ')};
    Uint8List file(Object json) => utf8.encode(jsonEncode(json));
    final Map<String, Uint8List> mod = bundled(<String, Uint8List>{
      for (final (int i, String name) in names.indexed)
        'assets/tinker/textures/block/$name.png': plainPng(i.isEven ? 0xff0000ff + i * 0x080400 : 0xffff0000 + i * 0x0408),
      for (final MapEntry<String, String>(key: String parent, value: String open) in parents.entries) ...<String, Uint8List>{
        'assets/tinker/blockstates/$parent.json': file(<String, dynamic>{
          'variants': <String, dynamic>{'': <String, dynamic>{'model': 'tinker:block/$parent'}},
        }),
        'assets/tinker/models/block/$parent.json': file(<String, dynamic>{
          'parent': 'minecraft:block/$parent',
          'textures': <String, dynamic>{for (final String name in open.split(' ')) name: 'tinker:block/$name'},
        }),
      },
    });
    final Atlas own = offline.withImages(const <String, Uint8List>{}, sourceLabel: '', mods: mod);
    final Atlas real = offline.withImages(const <String, Uint8List>{}, sourceLabel: '', modelFiles: game, mods: mod);
    for (final String parent in parents.keys) {
      expect(game.containsKey('assets/minecraft/models/block/$parent.json'), isTrue, reason: parent);
      for (final String side in sides) {
        expect(
          own.face('tinker:$parent', const <String, String>{}, side),
          real.face('tinker:$parent', const <String, String>{}, side),
          reason: '$parent $side',
        );
      }
      expect(real.render('tinker:$parent').blank, isFalse, reason: parent);
      expect(own.shape('tinker:$parent', const <String, String>{})?.boxes.length,
          real.shape('tinker:$parent', const <String, String>{})?.boxes.length, reason: parent);
    }
  });

  test('another thread draws the same', () {
    final Atlas sent = parcelAtlas(atlasParcel(atlas));
    final Atlas sealed = atlas.sealed((Uint8List block) => block);
    for (final String block in drawn) {
      expect(sent.render(block).rgba, atlas.render(block).rgba, reason: block);
      expect(sealed.render(block).rgba, atlas.render(block).rgba, reason: block);
    }
  });
}
