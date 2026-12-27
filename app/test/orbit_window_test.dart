import 'dart:math' as math;

import 'package:iris_studio/atlas.dart';
import 'package:iris_studio/pixels.dart';
import 'package:iris_studio/region.dart';
import 'package:test/test.dart';

import 'render_scene.dart';

typedef _View = ({double w, double h, double zoom, double dx, double dy, double ratio});

RegionCrop? _shown(RegionOrbit scene, _View view, {bool pad = false}) =>
    RegionCrop.visible(scene.lens(), view.w, view.h, view.zoom, view.dx, view.dy, view.ratio, pad: pad);

/// A view of [w] by [h] that is moved by a part of its size.
_View _view(double w, double h, double zoom, double across, double down, {double ratio = 1}) =>
    (w: w, h: h, zoom: zoom, dx: w * (1 - zoom) / 2 + across * w, dy: h * (1 - zoom) / 2 + down * h, ratio: ratio);

/// All of the window, wherever the land is.
RegionCrop _window(RegionOrbit scene, _View view) {
  final double fit = math.min(view.w / scene.width, view.h / scene.height), unit = fit * view.zoom;
  final double x = view.dx + (view.w - fit * scene.width) * view.zoom / 2, y = view.dy + (view.h - fit * scene.height) * view.zoom / 2;
  final int left = (-x / unit).ceil(), top = (-y / unit).ceil();
  return RegionCrop(left, top, ((view.w - x) / unit).floor() - left, ((view.h - y) / unit).floor() - top, unit > 4 ? 4 : 1);
}

/// How much of the land in the window the frame leaves out, and how much the picture does.
({int beyond, int lost}) _count(RegionOrbit scene, _View view) {
  final RegionCrop window = _window(scene, view);
  final RegionCrop? shown = _shown(scene, view);
  final Pixels all = scene.patch(window);
  int beyond = 0, lost = 0;
  for (int i = 0; i < all.rgba.length; i++) {
    if (all.rgba[i] == 0) continue;
    final double u = window.left + (i % all.width + .5) / window.scale, v = window.top + (i ~/ all.width + .5) / window.scale;
    final bool framed = u >= 0 && v >= 0 && u < scene.width && v < scene.height;
    if (!framed) beyond++;
    if (!(shown == null ? framed : u >= shown.left && v >= shown.top && u < shown.right && v < shown.bottom)) lost++;
  }
  return (beyond: beyond, lost: lost);
}

void main() {
  final Atlas atlas = sceneAtlas();
  final RegionVolume terrain = sceneVolume(overhangs: true);

  /// A camera that went around a block near the left or the right end of what it shows.
  RegionOrbit turned(RegionVolume area, bool perspective, bool left, double yaw, double pitch) {
    final RegionOrbit scene = RegionOrbit(area.renderer(atlas))..perspective = perspective;
    for (double u = left ? .02 : .98; scene.anchor == null; u += left ? .02 : -.02) {
      expect(u, inInclusiveRange(0, 1));
      for (double v = .3; v < .7 && scene.anchor == null; v += .02) {
        scene.grab(scene.width * u, scene.height * v, 8);
      }
    }
    return scene
      ..yaw += yaw
      ..pitch = pitch;
  }

  for (final bool perspective in const <bool>[false, true]) {
    for (final (String name, RegionVolume area) in <(String, RegionVolume)>[
      ('land', terrain),
      ('an object', RegionVolume.model(sceneModel())),
    ]) {
      test('$name fills the window at every turn, zoom and drag, ${perspective ? 'with' : 'without'} perspective', () {
        int beyond = 0;
        for (final (double w, double h) in const <(double, double)>[(900, 600), (260, 700), (2400, 300)]) {
          for (final bool left in const <bool>[true, false]) {
            for (final (double yaw, double pitch) in const <(double, double)>[(0, .58), (math.pi, .58), (2.1, 1.3), (-1.2, -.6)]) {
              final RegionOrbit scene = turned(area, perspective, left, yaw, pitch);
              for (final double zoom in const <double>[.5, 1, 2.5, 12]) {
                for (final (double across, double down) in const <(double, double)>[(0, 0), (-.8, 0), (.8, 0), (0, -.7), (0, .7), (1.4, -1.1)]) {
                  final ({int beyond, int lost}) land = _count(scene, _view(w, h, zoom, across, down));
                  beyond += land.beyond;
                  expect(land.lost, 0, reason: '$w x $h, turned by $yaw at $pitch around the ${left ? 'left' : 'right'}, zoom $zoom, moved $across $down');
                }
              }
            }
          }
        }
        expect(beyond, greaterThan(100000));
      });
    }
  }
}
