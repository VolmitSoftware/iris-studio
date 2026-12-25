import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:iris_studio/mesh_server.dart';
import 'package:iris_studio/pixels.dart';
import 'package:iris_studio/region.dart';
import 'package:iris_studio/region_build.dart';
import 'package:iris_studio/region_mesh.dart';
import 'package:iris_studio/region_session.dart';
import 'package:iris_studio/sketch_codec.dart' show Parcel;
import 'package:iris_studio/surface.dart';
import 'package:iris_studio/turn.dart';

import 'mesh_isolate.dart';
import 'region_eye.dart';
import 'region_gpu.dart';
import 'region_scene.dart';

/// What a view shows, in pixels of the display. The middle of the picture
/// moves with [x] and [y], and a unit of the lens takes [scale] pixels.
typedef RegionWindow = ({int width, int height, double scale, double x, double y});

enum Painted {
  done,

  /// The card still draws the pictures before this one. The camera is asked to redraw after that.
  later,

  /// The stage has no such volume.
  missing,
}

/// A stage that paints into images of Flutter.
abstract interface class ImageStage implements RegionStage {
  Painted paint(LiveCamera camera, RegionWindow window);

  /// The last picture and its part of the image.
  ui.Image? get image;
  ui.Rect get source;

  /// The whole picture in the size of the software camera.
  Future<Pixels?> copy(LiveCamera camera, int width, int height);

  /// The view shows software again and needs [image] no longer.
  void hide();
}

/// The volumes of all views on the graphics card.
class RegionCard implements RegionHost {
  final RegionMemory<_CardStage> _memory;
  final RegionSession session = RegionSession();
  final Set<_CardStage> _stages = <_CardStage>{};

  /// Every stage starts with one of its own.
  final RegionPace Function() pace;
  Future<RegionGpu?>? _opening;

  /// The [limit] in bytes has room for two or three of the largest regions.
  RegionCard({int limit = 512 << 20, this.pace = RegionPace.new}) : _memory = RegionMemory<_CardStage>(limit: limit);

  @override
  Future<RegionStage?> open(void Function() changed) async {
    if (session.over) return null;
    final RegionGpu? gpu = await (_opening ??= RegionGpu.open());
    if (gpu == null) {
      session.refuse();
      return null;
    }
    final _CardStage stage = _CardStage(this, gpu, changed);
    _stages.add(stage);
    return stage;
  }

  /// Ends every stage once the session has given up the graphics card.
  void _review() {
    if (!session.over) return;
    for (final _CardStage stage in <_CardStage>[..._stages]) {
      stage.end();
    }
  }

  void _use(_CardStage stage, int bytes) {
    for (final _CardStage old in _memory.use(stage, bytes)) {
      old.evict();
    }
  }
}

class _CardStage implements ImageStage {
  final RegionCard card;
  final RegionGpu gpu;
  final void Function() _changed;
  RegionOrbit? _camera;
  RegionLooks? _looks;
  RegionScene? _scene, _picked;
  String? _pickedName;
  RegionBuild? _whole, _pick;
  final Set<MeshPart> _parts = <MeshPart>{}, _pickedParts = <MeshPart>{};

  /// Flutter may still draw the picture before the shown one, so three take turns. The last is the shown one.
  final List<RegionTarget> _targets = <RegionTarget>[];
  final List<double> _times = <double>[];
  final RegionPace _pace;
  int _flying = 0;
  bool _alive = true, _warming = false;

  /// The last camera that found the card busy.
  LiveCamera? _waiting;
  _CardStage(this.card, this.gpu, this._changed) : _pace = card.pace();

  @override
  bool get alive => _alive;

  // Half of the pixels are always enough, because the processors of the same Mac are slower still.
  @override
  bool get slow => false;

  @override
  bool get busy => _alive && _camera != null &&
      (!_parts.contains(MeshPart.dark) || _warming || _pick != null && !_pickedParts.contains(MeshPart.dark));

  @override
  ui.Image? get image => _targets.lastOrNull?.image;
  @override
  ui.Rect source = ui.Rect.zero;

  // The view may ask for the stage again, so it hears of this in a turn of its own.
  void _tell() => scheduleMicrotask(_changed);

  /// Whether a camera can see more than the faces an uncut volume shows from above.
  static bool _needsDark(RegionOrbit scene) {
    final OrbitLens lens = scene.lens();
    return lens.rising || lens.box != scene.area.local(scene.area.limits);
  }

  @override
  bool covers(RegionOrbit scene, {bool walk = false}) {
    if (!_alive || _scene == null || !identical(scene, _camera)) return false;
    if (!_parts.contains(MeshPart.dark) && (!_parts.contains(MeshPart.lit) || walk || _needsDark(scene))) return false;
    try {
      return _ready(walk: walk) && _highlighted(scene);
    } on Exception {
      _broken();
      return false;
    }
  }

  bool _warm({bool walk = false}) =>
      gpu.warm(RegionPass.values.where((RegionPass p) => walk ? p != RegionPass.cut : p != RegionPass.sky));

  bool _ready({bool walk = false}) {
    if (_warm(walk: walk)) return true;
    if (!_warming) {
      _warming = true;
      Timer.run(() {
        _warming = false;
        if (_alive) _changed();
      });
    }
    return false;
  }

  /// The highlighted material is a second volume over the first.
  bool _highlighted(RegionOrbit scene) {
    final String? name = scene.highlight;
    if (name != _pickedName) {
      _dropPicked();
      _pickedName = name;
      if (scene.area.palette.contains(name)) {
        final RegionLooks looks = RegionLooks(scene, only: name)..read();
        _picked = RegionScene(gpu, looks);
        _pick = _build(_request(looks), _pickedParts, picked: true);
      }
    }
    return name == null || _pickedParts.contains(MeshPart.dark);
  }

  void _dropPicked() {
    _pick?.stop();
    _picked?.dispose();
    _pick = null;
    _picked = null;
    _pickedName = null;
    _pickedParts.clear();
  }

  @override
  void follow(RegionOrbit scene) {
    if (!_alive || identical(scene, _camera)) return;
    final bool same = identical(scene.region, _camera?.region);
    _camera = scene;
    if (same) return;
    _free();
    unawaited(_read(scene));
  }

  // Each palette entry decodes models and textures, so leave room for input.
  Future<void> _read(RegionOrbit scene) async {
    final RegionLooks looks = _looks = RegionLooks(scene);
    bool current() => identical(looks, _looks);
    try {
      final Completer<Parcel> request = Completer<Parcel>();
      _whole = _build(request.future, _parts);
      do {
        await nextTurn();
        if (!current()) return;
      } while (!looks.read(budget: 6));
      _scene = RegionScene(gpu, looks);
      request.complete(meshRequest(looks.columns, looks.mesh, half: false));
      while (current() && !_warm()) {
        await nextTurn();
      }
    } on Exception {
      if (current()) _broken();
    }
  }

  static Future<Parcel> _request(RegionLooks looks) => Future<Parcel>.value(meshRequest(looks.columns, looks.mesh, half: false));

  RegionBuild _build(Future<Parcel> request, Set<MeshPart> parts, {bool picked = false}) => RegionBuild(
    meshIsolate, request,
    section: (MeshSection section) {
      try {
        (picked ? _picked : _scene)!.put(section);
      } on Exception {
        return _broken();
      }
      _use();
    },
    finished: (MeshPart part) {
      parts.add(part);
      _tell();
    },
    failed: _broken,
  );

  void _use() => card._use(this, _scene!.bytes + (_picked?.bytes ?? 0) + 3 * (_targets.lastOrNull?.bytes ?? 0));

  /// This view stays on software frames. Twice, and all of them do.
  void _broken() {
    card.session.broken();
    end();
    card._review();
  }

  void _free() {
    _whole?.stop();
    _dropPicked();
    _scene?.dispose();
    _whole = null;
    _scene = null;
    _looks = null;
    _parts.clear();
    card._memory.release(this);
  }

  /// Another view needs the memory. The next [follow] starts over.
  void evict() {
    _free();
    _clear(keep: 1);
    _camera = null;
    _tell();
  }

  void end() {
    if (!_alive) return;
    _end(keep: 1);
    _tell();
  }

  @override
  void dispose() => _end();

  void _end({int keep = 0}) {
    _free();
    _clear(keep: keep);
    _alive = false;
    card._stages.remove(this);
  }

  @override
  void hide() => _clear();

  /// Lets other views use the pictures again, except the last one while a view still shows it.
  void _clear({int keep = 0}) {
    while (_targets.length > keep) {
      gpu.freeTarget(_targets.removeAt(0));
    }
  }

  @override
  Painted paint(LiveCamera camera, RegionWindow window) {
    if (!covers(camera.orbit, walk: camera.walk != null)) return Painted.missing;
    if (_flying > 1) {
      _waiting = camera;
      return Painted.later;
    }
    _use();
    final bool half = camera.moving && _pace.detail == RegionDetail.half;
    final int part = half ? 2 : 1;
    final int width = math.max(1, window.width ~/ part), height = math.max(1, window.height ~/ part);
    try {
      final RegionTarget target = _next(width, height);
      final Stopwatch? time = camera.moving && _flying == 0 ? (Stopwatch()..start()) : null;
      _flying++;
      _draw(target, camera, width, height, window.scale / part, window.x / part, window.y / part, smooth: !half, (bool drawn) {
        _flying--;
        if (!_alive) return;
        if (!drawn) return _broken();
        if (time != null) _timed(time.elapsedMicroseconds / 1000);
        final LiveCamera? next = _waiting;
        _waiting = null;
        next?.redraw?.call();
      });
      _targets.add(target);
      source = ui.Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble());
    } on Exception {
      _broken();
      return Painted.missing;
    }
    return Painted.done;
  }

  RegionTarget _next(int width, int height) {
    if (_targets.isNotEmpty && !_targets.last.fits(width, height)) _clear();
    return _targets.length < 3 ? gpu.target(width, height) : _targets.removeAt(0);
  }

  /// Other work of the computer delays some pictures, so the fastest of four in a row counts.
  void _timed(double milliseconds) {
    _times.add(milliseconds);
    if (_times.length < 4) return;
    final double least = _times.reduce(math.min);
    _times.clear();
    if (_pace.detail == RegionDetail.full) return _pace.frame(least);
    for (int i = 0; i < 4; i++) {
      _pace.frame(math.min(least, RegionPace.slow));
    }
  }

  void _draw(RegionTarget target, LiveCamera camera, int width, int height, double scale, double x, double y,
      void Function(bool drawn) finished, {bool smooth = true}) {
    final RegionScene scene = _scene!;
    final RegionFrame frame = gpu.begin(target, width, height, smooth: smooth);
    if (camera.walk case final RegionWalk player?) {
      scene.walk(frame, player, RegionEye.walk(player, width, height));
    } else {
      final RegionOrbit orbit = camera.orbit;
      final OrbitLens lens = orbit.lens();
      final RegionEye eye = RegionEye.orbit(lens, width, height, scale, x, y);
      final bool dark = _needsDark(orbit), marked = orbit.highlight != null;
      if (marked) _picked?.orbit(frame, lens, eye, dark: dark, layer: 0);
      scene.orbit(frame, lens, eye, dark: dark, opacity: marked ? 40 / 255 : 1, layer: marked ? 1 : null);
    }
    frame.submit(finished);
  }

  @override
  Future<Pixels?> copy(LiveCamera camera, int width, int height) async {
    if (camera.walk != null || !covers(camera.orbit)) return null;
    final RegionTarget target = gpu.target(width, height);
    _draw(target, camera, width, height, 1, 0, 0, (bool _) {});
    try {
      final ByteData? data = await target.image.toByteData(format: ui.ImageByteFormat.rawStraightRgba);
      if (data == null) return null;
      final Uint32List all = Uint32List.sublistView(data);
      final Pixels out = Pixels(width, height);
      for (int row = 0; row < height; row++) {
        out.rgba.setRange(row * width, (row + 1) * width, all, row * target.image.width);
      }
      return out;
    } finally {
      gpu.freeTarget(target);
    }
  }
}
