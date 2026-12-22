part of 'region.dart';

typedef TerrainDetail = ({RegionCrop bounds, Pixels pixels});
typedef OrbitAnchor = ({double x, double y, double z, double u, double v});

/// Orthographic voxel camera. Each vertical strip shares one traversal of
/// the X/Z grid. Project whole material intervals onto that strip, including
/// their bottom faces, instead of marching one ray per screen pixel.
class RegionOrbit {
  final RegionRenderer region;
  RegionVolume get area => region.area;
  final VoxelHit _hit = VoxelHit(), _neighbor = VoxelHit();
  // Origin, direction, near and far distance of the ray being tested.
  final Float64List _ray = Float64List(8);
  late final List<Uint32List?> _faces = region._faces;
  late final List<VoxelShape?> _shapes = region._shapes;
  late final _Overhangs _overhangs = region._overhangs;
  late final Uint32List _fluid = region._fluid;
  _Peaks? _marked;
  RegionOrbit(this.region);
  double yaw = math.pi * .25, pitch = .58;
  String? highlight;
  String axis = 'Y';
  SliceBox? bounds;
  // Fit uses a fixed pivot until requested again, so dragging either face
  // cannot make the volume move under the pointer.
  SliceBox? pivot;
  OrbitAnchor? anchor;

  /// Sample one ray at the exact cursor location, through the same cut
  /// faces and transparent texels as the display. Empty space keeps the
  /// previous center of rotation.
  void grab(double u, double v, double density) =>
      _OrbitPainter(this, Pixels(1, 1), null, null, (u, v, density)).paint(0, 1);

  TerrainDetail? movingDetail(
    double w,
    double h,
    double zoom,
    double dx,
    double dy,
  ) {
    final RegionCrop? rect = RegionCrop.visible(
      width,
      height,
      w,
      h,
      zoom,
      dx,
      dy,
      1,
      modelScale: 1,
      pad: false,
    );
    if (rect == null) return null;
    int scale = rect.scale;
    while (scale > 1 && rect.width * rect.height * scale * scale > 220000) {
      scale ~/= 2;
    }
    if (rect.width * rect.height * scale * scale > 390000) return null;
    final RegionCrop crop = RegionCrop(
      rect.left,
      rect.top,
      rect.width,
      rect.height,
      scale,
    );
    final Pixels frame = Pixels(crop.width * scale, crop.height * scale);
    _OrbitPainter(this, frame, null, crop).paint(0, frame.width);
    return (bounds: crop, pixels: frame);
  }

  int get width => area.modelSpan == null ? area.width * 2 : 640;
  int get height => area.modelSpan == null
      ? math.max((width * .68).round(), (region._origin * 1.5).ceil())
      : 640;
  void reset() {
    anchor = null;
    yaw = math.pi * .25;
    pitch = .58;
  }

  void turn(double dx, double dy, {double zoom = 1}) {
    final double sensitivity = math.max(1.0, zoom);
    // The camera orbits opposite the drag so the near face follows the mouse.
    yaw = (yaw - dx * .008 / sensitivity) % (math.pi * 2);
    pitch = (pitch + dy * .007 / sensitivity).clamp(-1.565, 1.565);
  }

  Uint32List _tile(int id, int side) => _faces[id * 6 + side] ??= region._face(id, side);

  OrbitLens lens([int? cut]) => OrbitLens._of(this, cut);

  /// Only the highlighted material that was drawn last keeps a table.
  _Peaks _peaks(bool models, int material) {
    final _Overhangs? overhangs = models ? _overhangs : null;
    if (material < 0) return overhangs?._peaks ?? area._peaks;
    final _Peaks? marked = _marked;
    return marked != null && marked.material == material && marked.overhangs == overhangs
        ? marked
        : _marked = _Peaks(area, overhangs: overhangs, material: material);
  }

  ({Object view, Pixels frame})? _latest;

  /// Everything a frame depends on. A cut above the volume changes nothing.
  Object _view(int? cut, bool moving) {
    final SliceBox box = area.local((bounds ?? area.limits).withCut(axis, cut));
    final int peak = area.modelSpan == null && pivot == null
        ? region._summit
        : math.max(region._summit, _overhangs.highest);
    return (
      (yaw, pitch, highlight, anchor, pivot),
      box.withRange('Y', (box.y.$1, math.min(box.y.$2, peak))),
      moving,
    );
  }

  /// Returns the previous frame when nothing visible changed, such as a cut
  /// moving through the sky. Callers must not draw on it.
  Pixels render({int? cut, bool moving = false}) {
    final Object view = _view(cut, moving);
    if (_latest case (view: final Object last, frame: final Pixels frame) when last == view) {
      return frame;
    }
    final Pixels frame = Pixels(
      moving ? width ~/ 3 : width,
      moving ? height ~/ 3 : height,
    );
    _OrbitPainter(this, frame, cut, null).paint(0, frame.width);
    _latest = (view: view, frame: frame);
    return frame;
  }

  Future<Pixels?> refine(
    int? cut,
    RegionCrop crop,
    bool Function() active,
  ) async {
    if (!active() ||
        crop.width * crop.height * crop.scale * crop.scale > 9000000) {
      return null;
    }
    return _strips(Pixels(crop.width * crop.scale, crop.height * crop.scale), cut, crop, active);
  }

  /// The frame [render] draws, in turns that leave room for input.
  Future<Pixels?> finish(bool Function() active) async {
    await nextTurn();
    if (!active()) return null;
    final Object view = _view(null, false);
    if (_latest case (view: final Object last, frame: final Pixels frame) when last == view) {
      return frame;
    }
    final Pixels? frame = await _strips(Pixels(width, height), null, null, active);
    if (frame != null) _latest = (view: view, frame: frame);
    return frame;
  }

  Future<Pixels?> _strips(Pixels frame, int? cut, RegionCrop? crop, bool Function() active) async {
    final Stopwatch clock = Stopwatch()..start();
    final _OrbitPainter painter = _OrbitPainter(this, frame, cut, crop);
    for (int x = 0; x < frame.width; x += 4) {
      if (clock.elapsedMilliseconds >= 7) {
        await nextTurn();
        if (!active()) return null;
        clock.reset();
      }
      painter.paint(x, math.min(x + 4, frame.width));
    }
    return frame;
  }
}
