import 'dart:collection';
import 'dart:convert';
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

/// Recorded from the renderer before it was optimised.
const Map<String, String> recorded = <String, String>{
  'standard': '9afa1f7b4f624cc9e3d5',
  'skylands': '3038d0cf3b171467ba5e',
  'cavernous': 'd1f50c0052275ef92af7',
  'cavities': 'd4ea82a96106b219b0e0',
  'object': '81a0428e5565fd05288a',
  'wide': '187ab1cc1aca7450e18b',
  'tall': '6810c2e5a1cb78ba99a7',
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

typedef _Box = ({List<int> from, List<int> to, int turn});

/// Plants are two crossed sheets. Dripstone and vines reach into other cells.
Atlas _atlas() {
  const _Box sheet = (from: <int>[1, 0, 8], to: <int>[15, 16, 8], turn: 45);
  const _Box across = (from: <int>[8, 0, 1], to: <int>[8, 16, 15], turn: 45);
  final Map<String, List<_Box>> models = <String, List<_Box>>{
    for (final String name in <String>[
      'short_grass', 'fern', 'poppy', 'cornflower', 'allium', 'dandelion', 'oxeye_daisy', 'azure_bluet',
      'pink_tulip', 'white_tulip', 'lily_of_the_valley', 'red_mushroom', 'brown_mushroom', 'hanging_roots',
    ])
      name: <_Box>[sheet, across],
    'pointed_dripstone': <_Box>[(from: <int>[-5, 2, 4], to: <int>[20, 23, 12], turn: 0)],
    'cave_vines_plant': <_Box>[(from: <int>[3, -6, -4], to: <int>[13, 16, 9], turn: 0), sheet],
    'leaf_litter': <_Box>[(from: <int>[0, 1, 0], to: <int>[16, 1, 16], turn: 0)],
    'snow': <_Box>[(from: <int>[0, 0, 0], to: <int>[16, 3, 16], turn: 0)],
  };
  return Atlas(
    repositoryBundle('..', 'shapes'),
    _Textures(),
    sourceLabel: 'fixture',
    modelFiles: <String, String>{
      for (final MapEntry<String, List<_Box>> model in models.entries) ...<String, String>{
        'assets/minecraft/blockstates/${model.key}.json':
            '{"variants":{"":{"model":"block/${model.key}"}}}',
        'assets/minecraft/models/block/${model.key}.json': jsonEncode(<String, Object>{
          'elements': <Object>[
            for (final _Box box in model.value)
              <String, Object>{
                'from': box.from,
                'to': box.to,
                if (box.turn != 0)
                  'rotation': <String, Object>{
                    'origin': <int>[8, 8, 8], 'axis': 'y', 'angle': box.turn, 'rescale': true,
                  },
                'faces': <String, Object>{
                  for (final String side in <String>['north', 'east', 'south', 'west', 'up', 'down'])
                    side: <String, Object>{
                      'texture': 'block/${model.key}',
                      'uv': <int>[0, 0, 16, 16],
                    },
                },
              },
          ],
        }),
      },
    },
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
        ..add(view.render(moving: true));
      expect((await view.finish(() => true))!.rgba, full.rgba);
      for (final (int wide, int scale) in <(int, int)>[(150, 4), (36, 16), (9, 40)]) {
        final RegionCrop crop = RegionCrop(
          (view.width - wide) ~/ 2, (view.height - wide) ~/ 2, wide, wide * 3 ~/ 4, scale,
        );
        digest.add((await view.refine(null, crop, () => true))!);
      }
      view.bounds = limits.withCut('Y', cut);
      digest.add(view.render(moving: true));
      view
        ..bounds = (
          x: (limits.x.$1 + inset, limits.x.$2 - 2 * inset),
          y: (limits.y.$1 + limits.y.length ~/ 12, cut),
          z: (limits.z.$1 + inset, limits.z.$2 - inset),
        )
        ..highlight = highlight;
      digest
        ..add(view.render(moving: true))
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
