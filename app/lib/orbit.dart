part of 'region.dart';

/// The part in [bounds] of the picture around a frame with [width] by [height] units.
typedef TerrainDetail = ({int width, int height, RegionCrop bounds, Pixels pixels});
typedef OrbitAnchor = ({double x, double y, double z, double u, double v});

/// Voxel camera around one volume. Without [perspective] each vertical strip
/// shares one traversal of the X/Z grid. Project whole material intervals onto
/// that strip, including their bottom faces, instead of marching one ray per
/// screen pixel.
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

  /// Where a camera starts.
  static const ({double yaw, double pitch}) rest = (yaw: math.pi * .25, pitch: .58);
  double yaw = rest.yaw, pitch = rest.pitch;

  /// Whether the rays start at an eye instead of running side by side.
  bool perspective = false;
  String? highlight;
  String axis = 'Y';
  SliceBox? bounds;
  // Fit uses a fixed pivot until requested again, so dragging either face cannot
  // make it move under the pointer. An eye steps back from a face that comes near.
  SliceBox? pivot;

  /// What the camera is fitted to. As the [pivot] of other land it shows that
  /// land from the same place.
  SliceBox get framed => pivot ?? area.limits.withRange('Y', (area.floor, region.surfaceY + 1));
  OrbitAnchor? anchor;

  /// Whether land reaches over the top edge of the picture.
  bool get cropped {
    final OrbitLens view = lens();
    final SliceBox box = view.box;
    for (int x = box.x.$1; x <= box.x.$2; x += 4) {
      for (int z = box.z.$1; z <= box.z.$2; z += 4) {
        final int top = area._runs[area._offsets[area._column(x, z) + 1] - 1] & 65535;
        if (view.project(x + .5, math.min(top, box.y.$2 + 1).toDouble(), z + .5).$2 < 0) return true;
      }
    }
    return false;
  }

  /// Sample one ray at the exact cursor location, through the same cut
  /// faces and transparent texels as the display. Empty space keeps the
  /// previous center of rotation.
  void grab(double u, double v, double density) =>
      _OrbitPainter(this, Pixels(1, 1), null, null, (u, v, density)).paint(0, 1);

  /// As [grab], on a thread that knows the region. A camera that moved on
  /// meanwhile keeps its center.
  Future<void> grabShared(double u, double v, double density) async {
    final Object view = _view(null, 1);
    final OrbitAnchor? hit = await region._painter!.ask(PaintBench._grab(OrbitJob(this, 1, 1), u, v, density));
    if (_view(null, 1) == view) anchor = hit;
  }

  /// The picture of a moving camera, whole or in [crop], from this thread.
  Pixels move(RegionCrop? crop, PaintPace pace) {
    final Pixels? last = _latest?.frame;
    final Stopwatch clock = Stopwatch()..start();
    final Pixels frame = crop == null ? render(shrink: _shrink(pace.budget)) : patch(crop);
    if (!identical(frame, last)) pace.took(clock.elapsedMicroseconds / 1000, frame.rgba.length);
    return frame;
  }

  Pixels patch(RegionCrop crop) {
    final Pixels frame = Pixels(crop.pixelWidth, crop.pixelHeight);
    _OrbitPainter(this, frame, null, crop).paint(0, frame.width);
    return frame;
  }

  /// How many times smaller the sides of the whole frame get for [budget] pixels.
  int _shrink(int budget) {
    int times = 1;
    while ((width ~/ times) * (height ~/ times) > budget) {
      times++;
    }
    return times;
  }

  int get width => area.modelSpan == null ? area.width * 2 : _reach.frame.$1;
  int get height => area.modelSpan == null
      ? math.max((width * .68).round(), (region._origin * 1.5).ceil())
      : _reach.frame.$2;

  _Reach? _measured;
  _Reach get _reach {
    final _Reach? known = _measured;
    return known != null && known.pivot == pivot
        ? known
        : _measured = _Reach(area, pivot, area.diagnosticColors == null ? _overhangs : null);
  }

  /// Shows only [box]. An eye can move with it, which must not swing the picture
  /// around a block that may be gone.
  void cut(SliceBox box) {
    if (perspective && box != bounds) hold();
    bounds = box;
  }

  /// Keeps the pivot where it shows now. The next turn goes around it.
  void hold() {
    if (anchor != null) anchor = lens().middle;
  }

  void reset() {
    anchor = null;
    yaw = rest.yaw;
    pitch = rest.pitch;
  }

  void turn(double dx, double dy, {double zoom = 1}) {
    final double sensitivity = math.max(1.0, zoom);
    // The camera orbits opposite the drag so the near face follows the mouse.
    yaw = (yaw - dx * .008 / sensitivity) % (math.pi * 2);
    pitch = (pitch + dy * .007 / sensitivity).clamp(-1.565, 1.565);
  }

  Uint32List _tile(int id, int side) => _faces[id * 6 + side] ??= region._face(id, side);

  OrbitLens lens([int? cut]) => OrbitLens._of(this, cut);

  /// What lies under U and V, in the coordinates that the blocks have in the world or in
  /// their object.
  Sight sight(double u, double v) {
    final Sight local = lens().sight(u, v);
    return (
      through: (x: local.through.x + area.startX, y: local.through.y + area.floor, z: local.through.z + area.startZ),
      along: local.along,
    );
  }

  (String?, Uint8List?) _chosen = (null, null);
  Uint8List? get _marks {
    if (_chosen.$1 != highlight) _chosen = (highlight, area._marks(highlight));
    return _chosen.$2;
  }

  /// Only the highlighted material that was drawn last keeps a table.
  _Peaks _peaks(bool models, [Uint8List? marks]) {
    final _Overhangs? overhangs = models ? _overhangs : null;
    if (marks == null) return overhangs?._peaks ?? area._peaks;
    final _Peaks? marked = _marked;
    return marked != null && identical(marked.marks, marks) && marked.overhangs == overhangs
        ? marked
        : _marked = _Peaks(area, overhangs: overhangs, marks: marks);
  }

  ({Object view, Pixels frame})? _latest;

  /// Everything a frame depends on. A cut above the volume changes nothing.
  Object _view(int? cut, int shrink) {
    final SliceBox box = area.local((bounds ?? area.limits).withCut(axis, cut));
    // The overhangs of a shared region are only known to the threads that paint it.
    final int peak = area.modelSpan == null && pivot == null
        ? region._summit
        : region.shared
        ? box.y.$2
        : math.max(region._summit, _overhangs.highest);
    return (
      (yaw, pitch, perspective, highlight, anchor, pivot),
      box.withRange('Y', (box.y.$1, math.min(box.y.$2, peak))),
      shrink,
    );
  }

  /// Returns the previous frame when nothing visible changed, such as a cut
  /// moving through the sky. Callers must not draw on it.
  Pixels render({int? cut, int shrink = 1}) {
    final Object view = _view(cut, shrink);
    if (_latest case (view: final Object last, frame: final Pixels frame) when last == view) {
      return frame;
    }
    final Pixels frame = Pixels(width ~/ shrink, height ~/ shrink);
    _OrbitPainter(this, frame, cut, null).paint(0, frame.width);
    _latest = (view: view, frame: frame);
    return frame;
  }

  /// As [move], on other threads. A whole frame at full size is the settled one.
  Future<Pixels?> glance(RegionCrop? crop, bool Function() active, [PaintPace? pace]) async {
    if (crop != null) return _part(null, crop, active, pace);
    final int shrink = pace == null ? 1 : _shrink(pace.budget);
    final Object view = _view(null, shrink);
    final Pixels? frame = await _paint(width ~/ shrink, height ~/ shrink, active, pace: pace);
    if (frame != null) _latest = (view: view, frame: frame);
    return frame;
  }

  Future<Pixels?> refine(
    int? cut,
    RegionCrop crop,
    bool Function() active,
  ) async {
    if (!active() ||
        crop.pixels > 9000000) {
      return null;
    }
    return _part(cut, crop, active);
  }

  Future<Pixels?> _part(int? cut, RegionCrop crop, bool Function() active, [PaintPace? pace]) =>
      _paint(crop.pixelWidth, crop.pixelHeight, active, cut: cut, crop: crop, pace: pace);

  Future<Pixels?> _paint(int w, int h, bool Function() active, {int? cut, RegionCrop? crop, PaintPace? pace}) => region._paint(
      OrbitJob(this, w, h, cut: cut, crop: crop),
      (Pixels frame) => _OrbitPainter(this, frame, cut, crop).paint,
      active, pace);

  /// The frame [render] draws, without holding up input.
  Future<Pixels?> finish(bool Function() active) async {
    await nextTurn();
    if (!active()) return null;
    final Object view = _view(null, 1);
    if (_latest case (view: final Object last, frame: final Pixels frame) when last == view) {
      return frame;
    }
    final Pixels? frame = await _paint(width, height, active);
    if (frame != null) _latest = (view: view, frame: frame);
    return frame;
  }
}
