import 'dart:collection';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as im;
import 'package:iris_studio/atlas.dart';
import 'package:iris_studio/bundle_io.dart';
import 'package:iris_studio/iob.dart';
import 'package:iris_studio/pixels.dart';
import 'package:iris_studio/preview.dart';
import 'package:iris_studio/region.dart';
import 'package:test/test.dart';

import 'render_scene.dart';

/// Recorded frames. A change that only makes the renderer faster keeps them.
const Map<String, String> recorded = <String, String>{
  'standard': 'cf61621237f93eec3c5d',
  'skylands': 'e0404170c50eaa1a5f22',
  'cavernous': '27dc53ac3cfe0af960d3',
  'cavities': '728313f1ef811165a820',
  'object': 'b5114b86e5761105ff76',
  'wide': 'f3ab5c9162b6568f1822',
  'tall': 'fd5f7b64271725cef633',
};

/// A made-up image for every block, so a new client changes no pixel.
class _Textures extends MapBase<String, Uint8List> {
  final Map<String, Uint8List> _made = <String, Uint8List>{};
  @override
  Iterable<String> get keys => _made.keys;
  @override
  bool get isEmpty => false;
  @override
  bool containsKey(Object? key) => key.toString().contains('/block/');
  @override
  Uint8List? operator [](Object? key) =>
      containsKey(key) ? _made[key as String] ??= _draw(key.split('/').last.split('.').first) : null;
  @override
  void operator []=(String key, Uint8List value) => throw UnsupportedError('fixed');
  @override
  void clear() => throw UnsupportedError('fixed');
  @override
  Uint8List? remove(Object? key) => throw UnsupportedError('fixed');

  static final RegExp _open = RegExp(
    'leaves|grass|fern|vine|roots|poppy|tulip|daisy|mushroom|litter|petals|bud|cluster|glass|dripstone',
  );

  static Uint8List _draw(String name) {
    int seed = 7;
    for (final int unit in name.codeUnits) {
      seed = (seed * 31 + unit) & 0xffffff;
    }
    final bool holes = _open.hasMatch(name);
    final im.Image tile = im.Image(width: 16, height: 16, numChannels: 4);
    for (int y = 0; y < 16; y++) {
      for (int x = 0; x < 16; x++) {
        final int shade = (x * 7 + y * 3 + seed) % 32;
        tile.setPixelRgba(x, y, 60 + (seed & 127) + shade, 60 + ((seed >> 7) & 127) + shade, 60 + ((seed >> 14) & 127),
            holes && (x * 5 + y * 3 + seed) % 7 < 3 ? 0 : 255);
      }
    }
    return im.encodePng(tile);
  }
}

/// Plants are two crossed sheets. Dripstone and vines reach into other cells.
Atlas _atlas() {
  List<Map<String, Object>> sheets(String name) => <Map<String, Object>>[
    sceneBox(<int>[1, 0, 8, 15, 16, 8], name, turn: 45),
    sceneBox(<int>[8, 0, 1, 8, 16, 15], name, turn: 45),
  ];
  return Atlas(
    SceneShapes(<String, List<Map<String, Object>>>{
      for (final String name in <String>[
        'short_grass', 'fern', 'poppy', 'cornflower', 'allium', 'dandelion', 'oxeye_daisy', 'azure_bluet',
        'pink_tulip', 'white_tulip', 'lily_of_the_valley', 'red_mushroom', 'brown_mushroom', 'hanging_roots',
      ])
        name: sheets(name),
      'pointed_dripstone': <Map<String, Object>>[sceneBox(<int>[-5, 2, 4, 20, 23, 12], 'pointed_dripstone')],
      'cave_vines_plant': <Map<String, Object>>[
        sceneBox(<int>[3, -6, -4, 13, 16, 9], 'cave_vines_plant'),
        sheets('cave_vines_plant').first,
      ],
      'leaf_litter': <Map<String, Object>>[sceneBox(<int>[0, 1, 0, 16, 1, 16], 'leaf_litter')],
      'snow': <Map<String, Object>>[sceneBox(<int>[0, 0, 0, 16, 3, 16], 'snow')],
      'water': <Map<String, Object>>[sceneBox(sceneCube, 'water', tint: 0)],
    }, tints: const <String, int>{'water': 0x3f76e4}),
    _Textures(),
    sourceLabel: 'fixture',
  );
}

RegionVolume _region(String name) => RegionVolume.read(
  Uint8List.fromList(gzip.decode(File('lib/assets/regions/$name.gz').readAsBytesSync())),
);

/// Seen from above, steeply, near the horizon and from below.
const List<(double, double)> _cameras = <(double, double)>[(.785398, .58), (2.1, .95), (3.9, .28), (5.4, -.35)];

Future<void> main() async {
  final Atlas atlas = _atlas();

  Future<void> check(String name, RegionVolume area, String highlight, int cut) async {
    final FrameDigest digest = FrameDigest();
    final RegionOrbit view = RegionOrbit(area.renderer(atlas));
    final SliceBox limits = area.limits;
    final int inset = math.max(1, limits.x.length ~/ 9);
    for (final (double yaw, double pitch) in _cameras) {
      view
        ..yaw = yaw
        ..pitch = pitch;
      final Pixels full = view.render();
      digest
        ..add(full)
        ..add(view.render(shrink: 3));
      expect((await view.finish(() => true))!.rgba, full.rgba);
      for (final (int wide, double scale) in const <(int, double)>[(150, 4), (36, 16), (9, 40)]) {
        final RegionCrop crop = RegionCrop(
          (view.width - wide) ~/ 2, (view.height - wide) ~/ 2, wide, wide * 3 ~/ 4, scale,
        );
        digest.add((await view.refine(null, crop, () => true))!);
      }
      view.bounds = limits.withCut('Y', cut);
      digest.add(view.render(shrink: 3));
      view
        ..bounds = (
          x: (limits.x.$1 + inset, limits.x.$2 - 2 * inset),
          y: (limits.y.$1 + limits.y.length ~/ 12, cut),
          z: (limits.z.$1 + inset, limits.z.$2 - inset),
        )
        ..highlight = highlight;
      digest
        ..add(view.render(shrink: 3))
        ..add((await view.refine(
          null, RegionCrop(view.width ~/ 2 - 40, view.height ~/ 2 - 40, 80, 70, 6), () => true,
        ))!);
      view
        ..bounds = null
        ..highlight = null;
    }
    final RegionWalk walk = RegionWalk(view);
    if (walk.spawn()) {
      for (final (double yaw, double pitch) in _cameras) {
        walk
          ..yaw = yaw
          ..pitch = -pitch;
        digest.add(walk.render(200, 150));
      }
    }
    expect(digest.colors.length, greaterThan(1000));
    expect('$digest', recorded[name], reason: name);
  }

  test('standard terrain', () => check('standard', _region('standard'), 'minecraft:stone', 84));
  test('floating islands', () => check('skylands', _region('skylands'), 'minecraft:stone', 180));
  test('terrain with deep caves', () => check('cavernous', _region('cavernous'), 'minecraft:deepslate', 40));
  test('cave volumes', () {
    final RegionVolume caves = _region('cavernous').cavities;
    return check('cavities', caves, caves.palette[2], 40);
  });

  test('a large object', () async {
    final Uint8List hand = repositoryBundle('..', 'landscapes')['overworld/objects/wild/buried-hands/bonehand3.iob']!;
    final Model model = FixedObject.read(hand).model;
    final RegionVolume area = RegionVolume.model(model);
    await check('object', area, area.palette[1], area.limits.y.$2 - 3);
  });

  // Too large for a table of columns or of heights.
  for (final (String name, int wide, int tall) in const <(String, int, int)>[('wide', 2500, 40), ('tall', 20, 17000)]) {
    test('two groups of blocks far apart, $name', () async {
      final Model model = Model();
      for (int i = 0; i < 400; i++) {
        final int x = i * 7919 % 19, y = i * 104729 % 37;
        model.voxels.add((
          x: i.isEven ? x : wide - 1 - x,
          y: i.isEven ? y : tall - 1 - y,
          z: i * 31 % 23,
          block: 'minecraft:${const <String>['stone', 'dirt', 'poppy', 'pointed_dripstone'][i % 3 + i % 2]}',
        ));
      }
      final RegionOrbit view = RegionOrbit(RegionVolume.model(model).renderer(atlas));
      final SliceBox limits = view.area.limits;
      final FrameDigest digest = FrameDigest();
      for (final (double yaw, double pitch) in _cameras) {
        view
          ..yaw = yaw
          ..pitch = pitch
          ..highlight = pitch < 0 ? 'minecraft:dirt' : null
          ..pivot = null;
        digest.add(view.render());
        view.pivot = limits
            .withRange('X', (math.max(limits.x.$1, limits.x.$2 - 20), limits.x.$2))
            .withRange('Y', (math.max(limits.y.$1, limits.y.$2 - 40), limits.y.$2));
        digest
          ..add(view.render())
          ..add((await view.refine(null, const RegionCrop(240, 240, 160, 160, 6), () => true))!);
      }
      expect(digest.filled, greaterThan(500000));
      expect('$digest', recorded[name], reason: name);
    });
  }
}
