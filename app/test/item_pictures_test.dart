import 'dart:convert';
import 'dart:typed_data';

import 'package:iris_studio/atlas.dart';
import 'package:iris_studio/bundle.dart';
import 'package:iris_studio/bundle_io.dart';
import 'package:iris_studio/loot_chests.dart';
import 'package:iris_studio/mojang_io.dart';
import 'package:iris_studio/object_jobs.dart';
import 'package:iris_studio/pixels.dart';
import 'package:iris_studio/schema.dart';
import 'package:test/test.dart';

import 'mod_sample.dart';

Future<void> main() async {
  final Atlas atlas = await repositoryAtlas('..');
  final List<String> items = <String>[
    for (final dynamic choice in Schemas(repositoryBundle('..', 'iris/editor')).values.registry('item').items) choice.key as String,
  ];
  Pixels? drawn(String id) => atlas.item(itemFace(id));
  Pixels? loot(Json entry) => atlas.item(lootFace(entry));
  Pixels sprite(String name) => atlas.texture('item/$name').scaled(64, 64);

  /// The share of red, green and blue over everything that is drawn.
  List<double> colour(Pixels picture) {
    final List<double> sum = <double>[0, 0, 0];
    for (final int p in picture.rgba) {
      if (p >>> 24 == 0) continue;
      for (int i = 0; i < 3; i++) {
        sum[i] += p >> i * 8 & 255;
      }
    }
    final double all = sum.reduce((double a, double b) => a + b);
    return <double>[for (final double one in sum) one / all];
  }

  test('every item of the game has a picture', () {
    expect(items.length, greaterThan(1600));
    expect(<String>[for (final String item in items) if (drawn(item)?.blank ?? true) item], <String>['air']);
  });

  test('no picture touches the edge of its slot', () {
    final Set<String> cut = <String>{};
    for (final String item in items) {
      final Pixels? picture = drawn(item);
      if (picture == null || picture.width != 68) continue;
      for (int i = 0; i < 68; i++) {
        if (<int>[i, 67 * 68 + i, i * 68, i * 68 + 67].any((int at) => picture.rgba[at] != 0)) cut.add(item);
      }
    }
    expect(cut, isEmpty);
  });

  test('an item has its own picture where a block has its name', () {
    for (final String name in <String>['wheat', 'cake', 'bell', 'lantern', 'campfire', 'brewing_stand', 'sugar_cane', 'nether_wart', 'oak_door']) {
      expect(drawn(name)!.rgba, sprite(name).rgba, reason: name);
    }
  });

  test('the names that loot takes are the same item', () {
    for (final String id in <String>['diamond_sword', 'DIAMOND_SWORD', ' minecraft:diamond_sword ', 'Diamond Sword']) {
      expect(drawn(id)!.rgba, sprite('diamond_sword').rgba, reason: id);
    }
    expect(drawn(''), isNull);
    expect(drawn('#minecraft:planks'), isNull);
    expect(drawn('oraxen:ruby'), isNull);
  });

  test('a definition shows what lies in a slot, not what a hand holds', () {
    expect(drawn('trident')!.rgba, sprite('trident').rgba);
    expect(drawn('bow')!.rgba, sprite('bow').rgba);
    expect(drawn('crossbow')!.rgba, sprite('crossbow_standby').rgba);
    expect(drawn('clock')!.rgba, sprite('clock_00').rgba);
    expect(drawn('compass')!.rgba, sprite('compass_16').rgba);
    expect(drawn('bundle')!.rgba, sprite('bundle').rgba);
  });

  test('layers have the colours of the definition', () {
    final List<double> water = colour(drawn('potion')!);
    expect(water[2], greaterThan(water[0]));
    expect(drawn('tipped_arrow')!.rgba, isNot(sprite('tipped_arrow_base').rgba));
    expect(colour(drawn('oak_leaves')!)[1], greaterThan(.4));
    expect(colour(drawn('short_grass')!)[1], greaterThan(.4));
  });

  test('a loot entry colours leather and shields', () {
    final List<double> plain = colour(loot(<String, dynamic>{'type': 'leather_boots'})!);
    final List<double> blue = colour(loot(<String, dynamic>{'type': 'leather_boots', 'leatherColor': '#1020ff'})!);
    expect(plain[0], greaterThan(plain[2]));
    expect(blue[2], greaterThan(blue[0] + .2));
    final List<double> lime = colour(loot(<String, dynamic>{'type': 'minecraft:shield', 'dyeColor': 'LIME'})!);
    expect(lime[1], greaterThan(colour(drawn('shield')!)[1] + .05));
    expect(lootFace(<String, dynamic>{'type': 'shield', 'dyeColor': 'NONE', 'leatherColor': 'x'}), itemFace('shield'));
  });

  test('a picture that is known is not drawn again', () {
    final ItemFace face = itemFace('emerald');
    final Pixels first = atlas.item(face)!;
    expect(atlas.drawnItem(face), same(first));
    expect(atlas.item(face), same(first));
  });

  test('another thread draws the same items', () {
    final Atlas sent = parcelAtlas(atlasParcel(atlas));
    for (final String item in <String>['diamond', 'shield', 'chest', 'potion', 'red_bed']) {
      expect(sent.item(itemFace(item))!.rgba, drawn(item)!.rgba, reason: item);
    }
  });

  group('without the item files of the game', () {
    final ({Map<String, Uint8List> images, Map<String, Uint8List> mods, Map<String, String> models, Map<String, Uint8List> shapes}) all =
        atlas.sources;

    test('a resource pack still shows its sprites', () {
      final Atlas pack = atlas.withImages(all.images, sourceLabel: 'pack');
      expect(pack.item(itemFace('diamond'))!.rgba, sprite('diamond').rgba);
      expect(pack.item(itemFace('stone'))!.blank, isFalse);
    });

    test('blocks are plain and the others have no picture', () {
      final Atlas bare = atlas.withImages(const <String, Uint8List>{}, sourceLabel: '');
      expect(bare.item(itemFace('stone'))!.rgba, bare.icon('stone').rgba);
      expect(bare.item(itemFace('diamond')), isNull);
    });
  });

  group('items of a mod', () {
    Uint8List file(Object json) => utf8.encode(jsonEncode(json));
    Atlas with_(Map<String, Object> files) => atlas.withImages(
      atlas.sources.images,
      sourceLabel: '',
      modelFiles: atlas.sources.models,
      mods: bundled(<String, Uint8List>{
        'assets/tinker/textures/item/red.png': plainPng(0xff0000ff),
        'assets/tinker/textures/item/blue.png': plainPng(0xffff0000),
        for (final String name in <String>['red', 'blue'])
          'assets/tinker/models/item/$name.json': file(<String, dynamic>{
            'parent': 'minecraft:item/generated',
            'textures': <String, dynamic>{'layer0': 'tinker:item/$name'},
          }),
        for (final MapEntry<String, Object>(:String key, :Object value) in files.entries)
          'assets/tinker/$key.json': file(value),
      }),
    );
    Json model(String name) => <String, dynamic>{'type': 'minecraft:model', 'model': 'tinker:item/$name'};
    const int red = 0xff0000ff, blue = 0xffff0000;

    test('a definition of any kind has a picture', () {
      final Map<String, Json> kinds = <String, Json>{
        'condition': <String, dynamic>{'type': 'minecraft:condition', 'property': 'minecraft:using_item', 'on_true': model('blue'), 'on_false': model('red')},
        'select': <String, dynamic>{
          'type': 'select', 'property': 'display_context',
          'cases': <Json>[<String, dynamic>{'when': <String>['gui', 'fixed'], 'model': model('red')}], 'fallback': model('blue'),
        },
        'range': <String, dynamic>{
          'type': 'minecraft:range_dispatch', 'property': 'minecraft:custom_model_data', 'fallback': model('red'),
          'entries': <Json>[<String, dynamic>{'threshold': 7, 'model': model('blue')}],
        },
        'composite': <String, dynamic>{'type': 'minecraft:composite', 'models': <Json>[model('blue'), model('red')]},
        'own': <String, dynamic>{'type': 'tinker:fluid', 'base': <String, dynamic>{'inside': model('red')}},
      };
      final Atlas mod = with_(<String, Object>{
        for (final MapEntry<String, Json>(:String key, :Json value) in kinds.entries) 'items/$key': <String, dynamic>{'model': value},
      });
      for (final String kind in kinds.keys) {
        expect(mod.item(itemFace('tinker:$kind'))!.rgba.toSet(), <int>{red}, reason: kind);
      }
      expect(mod.item(lootFace(<String, dynamic>{'type': 'tinker:range', 'customModel': 7}))!.rgba.toSet(), <int>{blue});
    });

    test('a definition that cannot be read leaves the item without a picture', () {
      final Atlas mod = with_(<String, Object>{
        'items/list': <int>[1],
        'items/odd': <String, dynamic>{'model': <String, dynamic>{'type': 'minecraft:select', 'cases': 4}},
        'items/loop': <String, dynamic>{'model': model('loop')},
        'items/short': <String, dynamic>{'model': <String, dynamic>{...model('red'), 'transformation': <String, dynamic>{'left_rotation': <int>[0]}}},
        'models/item/loop': <String, dynamic>{'parent': 'tinker:item/loop'},
      });
      for (final String item in <String>['list', 'odd', 'loop', 'short', 'nothing']) {
        expect(mod.item(itemFace('tinker:$item')), isNull, reason: item);
      }
    });
  });
}
