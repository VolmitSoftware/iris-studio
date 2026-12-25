import 'package:iris_studio/pixels.dart';
import 'package:iris_studio/region.dart';
import 'package:test/test.dart';

import 'render_scene.dart';

void main() {
  final RegionVolume area = sceneVolume();
  final RegionRenderer region = area.renderer(sceneAtlas());
  final SliceBox limits = area.limits;

  test('a cut through the sky keeps the frame, a cut through the ground does not', () async {
    final RegionOrbit view = RegionOrbit(region);
    final Pixels full = view.render();
    view.bounds = limits.withCut('Y', limits.y.$2 - 8);
    expect(view.render(), same(full));
    expect(await view.finish(() => true), same(full));
    view.bounds = limits.withCut('Y', 6);
    final Pixels low = view.render();
    expect(low, isNot(same(full)));
    expect(low.rgba, (RegionOrbit(region)..bounds = view.bounds).render().rgba);
    expect(view.render(cut: 2), isNot(same(low)));
  });

  test('a finished frame is not drawn again at once', () async {
    final RegionOrbit view = RegionOrbit(region);
    final Pixels full = (await view.finish(() => true))!;
    expect(view.render(), same(full));
    expect(view.render(shrink: 3).width, view.width ~/ 3);
  });

  test('anything the camera or the highlight changes draws a new frame', () {
    final RegionOrbit view = RegionOrbit(region);
    Pixels last = view.render();
    for (final void Function() change in <void Function()>[
      () => view.turn(4, 0),
      () => view.turn(0, 4),
      () => view.perspective = true,
      () => view.highlight = 'minecraft:dirt',
      () => view.highlight = 'minecraft:stone',
      () => view.pivot = limits.withCut('X', -60),
      () => view.grab(130, 90, 2),
      () => view.bounds = limits.withCut('Z', 280),
    ]) {
      change();
      final Pixels next = view.render();
      expect(next, isNot(same(last)));
      final RegionOrbit fresh = RegionOrbit(region)
        ..yaw = view.yaw
        ..pitch = view.pitch
        ..perspective = view.perspective
        ..highlight = view.highlight
        ..pivot = view.pivot
        ..anchor = view.anchor
        ..bounds = view.bounds;
      expect(next.rgba, fresh.render().rgba);
      last = next;
    }
  });
}
