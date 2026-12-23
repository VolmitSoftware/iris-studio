part of 'region.dart';

/// Threads that paint volumes for the views. Null where a host has none.
abstract interface class PaintHost {
  static PaintHost? current;
  RegionPainter open(RegionRenderer region);
}

/// One volume on those threads, until [close].
abstract interface class RegionPainter {
  /// Null when [active] turned false before the picture was done.
  Future<Pixels?> paint(PaintJob job, bool Function() active);

  /// Has one thread answer. The question may only hold plain data.
  Future<T> ask<T>(T Function(PaintBench bench) question);
  void close();
}

/// Paints lines [from] up to [to]. Painting a line twice changes nothing.
typedef LinePaint = void Function(int from, int to);

/// A picture as plain data that any thread can paint, whole or in part.
sealed class PaintJob {
  final int width, height;
  PaintJob(this.width, this.height);

  /// The lines a picture falls apart into, and how many a thread takes at once.
  int get length;
  int get grain;
  LinePaint _begin(PaintBench bench, Pixels frame);

  Future<Pixels?> _inTurns(LinePaint Function(Pixels frame) begin, bool Function() active) async {
    final Pixels frame = Pixels(width, height);
    final Stopwatch clock = Stopwatch()..start();
    final LinePaint paint = begin(frame);
    for (int line = 0; line < length; line += 4) {
      if (clock.elapsedMilliseconds >= 7) {
        await nextTurn();
        if (!active()) return null;
        clock.reset();
      }
      paint(line, math.min(line + 4, length));
    }
    return frame;
  }
}

class OrbitJob extends PaintJob {
  final double yaw, pitch;
  final String? highlight;
  final String axis;
  final SliceBox? bounds, pivot;
  final OrbitAnchor? anchor;
  final int? cut;
  final RegionCrop? crop;

  OrbitJob(RegionOrbit scene, super.width, super.height, {this.cut, this.crop})
    : yaw = scene.yaw,
      pitch = scene.pitch,
      highlight = scene.highlight,
      axis = scene.axis,
      bounds = scene.bounds,
      pivot = scene.pivot,
      anchor = scene.anchor;

  @override
  int get length => width;
  // 16 pixels fill a cache line, which two threads would fight over.
  @override
  int get grain => 16;

  RegionOrbit _aim(RegionOrbit scene) => scene
    ..yaw = yaw
    ..pitch = pitch
    ..highlight = highlight
    ..axis = axis
    ..bounds = bounds
    ..pivot = pivot
    ..anchor = anchor;

  @override
  LinePaint _begin(PaintBench bench, Pixels frame) {
    bench._walk = null;
    return _OrbitPainter(_aim(bench._orbit), frame, cut, crop).paint;
  }
}

class WalkJob extends PaintJob {
  final SliceBox? bounds;
  final double x, y, z, yaw, pitch, fov;

  WalkJob(RegionWalk walk, super.width, super.height)
    : bounds = walk.scene.bounds,
      x = walk.x,
      y = walk.y,
      z = walk.z,
      yaw = walk.yaw,
      pitch = walk.pitch,
      fov = walk.fov;

  @override
  int get length => height;
  @override
  int get grain => 8;

  @override
  LinePaint _begin(PaintBench bench, Pixels frame) {
    if (bench._walk == null || bench._orbit.bounds != bounds) {
      bench._walk = RegionWalk(bench._orbit..bounds = bounds);
    }
    final RegionWalk walk = bench._walk!
      ..x = x
      ..y = y
      ..z = z
      ..yaw = yaw
      ..pitch = pitch
      ..fov = fov;
    return walk._begin(frame);
  }
}

/// The volume of one [RegionPainter] on one of its threads. What a camera
/// looks up is kept for the next picture.
class PaintBench {
  final RegionOrbit _orbit;
  RegionWalk? _walk;
  PaintBench(RegionVolume area, Atlas atlas) : _orbit = RegionOrbit(area.renderer(atlas));
  LinePaint begin(PaintJob job, Pixels frame) => job._begin(this, frame);

  /// Block, color and coverage of every [step]th block. A picture cannot start
  /// without them, and they take the longest to work out.
  List<int> colors(int first, int step) {
    final RegionRenderer region = _orbit.region;
    return <int>[
      for (int id = first; id < region.area.palette.length; id += step)
        ...<int>[id, region._color(id), region._coverage[id]],
    ];
  }

  void learn(List<int> colors) => _orbit.region.learn(colors);

  static List<VoxelShape?> _shapes(PaintBench bench) => bench._orbit.region._shapes;

  static OrbitAnchor? Function(PaintBench bench) _grab(OrbitJob view, double u, double v, double density) =>
      (PaintBench bench) => (view._aim(bench._orbit)..grab(u, v, density)).anchor;
}

extension SharedVolume on RegionVolume {
  /// Moves the columns into memory that other threads can read too.
  void move(Uint32List Function(Uint32List from) copy) {
    _runs = copy(_runs);
    _offsets = copy(_offsets);
  }

  /// This volume with other columns.
  RegionVolume filled(Uint32List runs, Uint32List offsets) => RegionVolume._(x, z, floor, height, chunks, palette,
      runs, offsets, _modelColumns, modelSpan, _chunkColumns, diagnosticColors, _modelX, _modelZ, _modelLimits);
}
