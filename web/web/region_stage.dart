import 'dart:async';
import 'dart:js_interop';
import 'dart:math' as math;

import 'package:iris_studio/mesh_server.dart';
import 'package:iris_studio/region.dart';
import 'package:iris_studio/region_build.dart';
import 'package:iris_studio/region_mesh.dart';
import 'package:iris_studio/region_session.dart';
import 'package:iris_studio/sketch_codec.dart' show Parcel;
import 'package:iris_studio/surface.dart';
import 'package:iris_studio/turn.dart';
import 'package:web/web.dart' as web;

import 'app_data.dart' show WorkerScript;
import 'gpu_host.dart';
import 'region_gl.dart';
import 'region_scene.dart';
import 'worker_sketches.dart' show workerPort;

final _GpuPage _page = _GpuPage();

RegionStage? openStage(void Function() changed) => _page.open(changed);

/// The context and the budget all stages of a page share.
class _GpuPage {
  /// Two or three of the largest regions.
  final RegionMemory<_GlStage> memory = RegionMemory<_GlStage>(limit: 160 << 20);
  final RegionSession session = RegionSession();
  final Set<_GlStage> stages = <_GlStage>{};
  RegionGl? gl;
  Timer? reopening;

  _GlStage? open(void Function() changed) {
    if (session.over || gl == null && reopening == null && !_connect()) return null;
    final _GlStage stage = _GlStage(this, changed);
    stages.add(stage);
    return stage;
  }

  bool _connect() {
    gl = RegionGl.open(_lost);
    if (gl == null) session.refuse();
    return gl != null;
  }

  void _lost() {
    gl = null;
    session.lost();
    if (!session.over) {
      // Browsers refuse a new context while they still clean up the old one.
      reopening = Timer(const Duration(seconds: 1), () {
        reopening = null;
        if (_connect()) {
          for (final _GlStage stage in stages) {
            stage.start();
          }
        }
        review('No second GPU context');
      });
    }
    for (final _GlStage stage in stages) {
      stage.pause();
    }
    review('The browser took the GPU away');
  }

  /// Ends every stage once the session has given up the GPU.
  void review(String reason) {
    if (!session.over) return;
    if (stages.isNotEmpty) web.console.warn('Volumes are drawn without the GPU: $reason'.toJS);
    for (final _GlStage stage in <_GlStage>[...stages]) {
      stage.end();
    }
    gl?.dispose();
    gl = null;
  }

  void leave(_GlStage stage) {
    stages.remove(stage);
    memory.release(stage);
    // Resizing holds up the page, and often another view opens right away.
    Timer(const Duration(seconds: 1), () {
      if (stages.isEmpty) gl?.rest();
    });
  }

  void use(_GlStage stage, int bytes) {
    for (final _GlStage old in memory.use(stage, bytes)) {
      old.evict();
    }
  }
}

class _GlStage implements CanvasStage {
  final _GpuPage page;
  final void Function() _changed;
  RegionOrbit? _camera;
  RegionLooks? _looks;
  RegionScene? _scene, _picked;
  String? _pickedName;
  RegionBuild? _whole, _halved, _pick;
  final Set<MeshPart> _parts = <MeshPart>{}, _halfParts = <MeshPart>{}, _pickedParts = <MeshPart>{};
  Timer? _compiling;
  final RegionPace _pace = RegionPace();
  bool _alive = true;
  _GlStage(this.page, this._changed);

  @override
  bool get alive => _alive;
  @override
  bool get slow => _pace.detail == RegionDetail.software;

  @override
  bool get busy => _alive && _camera != null &&
      (page.gl == null || !_parts.contains(MeshPart.dark) || _compiling != null ||
          _pick != null && !_pickedParts.contains(MeshPart.dark));

  // The view may ask for the stage again, so it hears of this in a turn of its own.
  void _tell() => scheduleMicrotask(_changed);

  @override
  bool covers(RegionOrbit scene, {bool walk = false}) {
    if (!_alive || page.gl == null || _scene == null || !identical(scene, _camera)) return false;
    // Seen from above and uncut, a volume needs its lit faces only.
    if (!_parts.contains(MeshPart.dark)) {
      if (!_parts.contains(MeshPart.lit) || walk) return false;
      final OrbitLens lens = scene.lens();
      if (lens.rising || lens.box != scene.area.local(scene.area.limits)) return false;
    }
    try {
      return (walk ? _ready(ShaderSet.walk) : _ready(_overview) && (!_near || _ready(ShaderSet.close))) &&
          _highlighted(scene);
    } catch (error) {
      _broken('$error');
      return false;
    }
  }

  ShaderSet get _overview => _looks!.flat ? ShaderSet.caves : ShaderSet.overview;

  /// Whether the whole volume already shows its textures.
  bool get _near => !_looks!.flat && _camera!.area.width <= 128;

  bool _ready(ShaderSet set) {
    if (page.gl!.ready(set)) return true;
    _compiling ??= Timer(const Duration(milliseconds: 16), () {
      _compiling = null;
      if (_alive) _changed();
    });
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
        _picked = RegionScene(page.gl!, looks);
        _pick = _build(_request(looks, half: false), _pickedParts, picked: true);
      }
    }
    return name == null || _pickedParts.contains(MeshPart.dark);
  }

  void _dropPicked() {
    _pick?.stop();
    if (page.gl != null) _picked?.dispose();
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
    if (!same) start();
  }

  /// Builds the volume of the camera from nothing.
  void start() {
    _free();
    final RegionOrbit? scene = _camera;
    if (scene != null && page.gl != null) unawaited(_read(scene));
  }

  // Each palette entry decodes models and textures, so leave room for input.
  Future<void> _read(RegionOrbit scene) async {
    final RegionLooks looks = _looks = RegionLooks(scene);
    bool current() => identical(looks, _looks) && page.gl != null;
    try {
      final RegionGl gl = page.gl!;
      gl.ready(_overview);
      if (_near) gl.ready(ShaderSet.close);
      final Completer<Parcel> request = Completer<Parcel>();
      _whole = _build(request.future, _parts);
      do {
        await nextTurn();
        if (!current()) return;
      } while (!looks.read(budget: 6));
      if (looks.tiles.length > gl.layers) throw StateError('Too many textures');
      _scene = RegionScene(gl, looks);
      request.complete(meshRequest(looks.columns, looks.mesh, half: false));
      if (_pace.detail == RegionDetail.half) _halve();
    } catch (error) {
      if (current()) _broken('$error');
    }
  }

  void _halve() => _halved ??= _build(_request(_looks!, half: true), _halfParts, half: true);

  static Future<Parcel> _request(RegionLooks looks, {required bool half}) =>
      Future<Parcel>.value(meshRequest(looks.columns, looks.mesh, half: half));

  RegionBuild _build(Future<Parcel> request, Set<MeshPart> parts, {bool half = false, bool picked = false}) => RegionBuild(
    workerPort(WorkerScript.mesh), request,
    section: (MeshSection section) {
      if (page.gl == null) return;
      try {
        (picked ? _picked : _scene)!.put(section, half: half);
      } catch (error) {
        return _broken('$error');
      }
      _use();
    },
    finished: (MeshPart part) {
      parts.add(part);
      if (!half) _tell();
    },
    failed: () => _broken('The mesh worker stopped'),
  );

  void _use() => page.use(this, _scene!.bytes + (_picked?.bytes ?? 0));

  /// This view stays on software frames. A page that sees it twice stops
  /// trying.
  void _broken(String reason) {
    // Its event ends or repeats all of this.
    if (page.gl?.gl.isContextLost() == true) return;
    web.console.warn('A volume is drawn without the GPU: $reason'.toJS);
    page.session.broken();
    end();
    page.review(reason);
  }

  void _free() {
    _whole?.stop();
    _halved?.stop();
    _dropPicked();
    if (page.gl != null) _scene?.dispose();
    _whole = _halved = null;
    _scene = null;
    _looks = null;
    _parts.clear();
    _halfParts.clear();
    page.memory.release(this);
  }

  /// The context is gone. The volume comes back with the next one.
  void pause() {
    _free();
    _tell();
  }

  /// Another view needs the memory. The next [follow] starts over.
  void evict() {
    _free();
    _camera = null;
    _tell();
  }

  void end() {
    if (!_alive) return;
    dispose();
    _tell();
  }

  @override
  void dispose() {
    if (!_alive) return;
    _free();
    _compiling?.cancel();
    _alive = false;
    page.leave(this);
  }

  @override
  Painted paint(web.HTMLCanvasElement target, LiveCamera camera, RegionCrop? crop, int width, int height) {
    final RegionGl? gl = page.gl;
    if (gl == null || !covers(camera.orbit, walk: camera.walk != null)) return Painted.missing;
    if (gl.busy) return Painted.later;
    if (gl.takeTime(_pace) case final double time?) {
      final RegionDetail before = _pace.detail;
      _pace.frame(time);
      if (slow) {
        web.console.warn('A volume is drawn without the GPU: It took ${time.round()} ms for a frame'.toJS);
        end();
        return Painted.missing;
      }
      if (before != _pace.detail) {
        web.console.info('The GPU draws a moving volume with ${before == RegionDetail.full ? 'half' : 'all of'} the detail'.toJS);
      }
    }
    try {
      _draw(gl, target, camera, crop, width, height);
    } catch (error) {
      _broken('$error');
      return Painted.missing;
    }
    return Painted.done;
  }

  void _draw(RegionGl gl, web.HTMLCanvasElement target, LiveCamera camera, RegionCrop? crop, int width, int height) {
    final RegionScene scene = _scene!;
    final bool half = camera.moving && _pace.detail == RegionDetail.half;
    if (_pace.detail == RegionDetail.half) _halve();
    _use();
    final RegionPace? measured = camera.moving && !scene.fresh ? _pace : null;
    int w = width, h = height;
    if (camera.walk case final RegionWalk player?) {
      if (half) (w, h) = (math.max(1, w >> 1), math.max(1, h >> 1));
      gl.begin(measured);
      scene.walk(player, w, h);
    } else {
      final RegionOrbit orbit = camera.orbit;
      final OrbitLens lens = orbit.lens();
      int scale = crop?.scale ?? 1;
      bool textured = lens.unit * scale >= 3 && !scene.info.flat;
      if (half && textured && scale > 1) scale >>= 1;
      if (textured) textured = _ready(ShaderSet.close);
      w = (crop?.width ?? width) * scale;
      h = (crop?.height ?? height) * scale;
      final double x = -(crop?.left ?? 0) * scale.toDouble(), y = -(crop?.top ?? 0) * scale.toDouble();
      gl.begin(measured);
      scene.orbit(lens, w, h, scale.toDouble(), x, y, dim: orbit.highlight == null ? 1 : 40 / 255,
          half: half && !textured && _halfParts.contains(MeshPart.dark), textured: textured);
      if (orbit.highlight != null) {
        _picked!.orbit(lens, w, h, scale.toDouble(), x, y, over: true, textured: textured);
      }
    }
    if (target.width != w) target.width = w;
    if (target.height != h) target.height = h;
    gl.end(target.getContext('2d')! as web.CanvasRenderingContext2D, w, h);
  }
}
