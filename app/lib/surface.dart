import 'dart:async';
import 'dart:math' as math;

import 'package:arcane_ui/arcane_ui.dart';

import 'pixels.dart';
import 'region.dart';

export 'studio_theme.dart' show studioRadius;

enum SurfaceCursor { crosshair, grab, grabbing, pointer }

/// Pointer coordinates are in view pixels. Both hosts use the same centered
/// cover transform for map picking, panning, zooming and resize handles.
class Surface {
  final Raster? image;
  final String label;
  final double width, height;
  final void Function(double x, double y)? pick, hover, drag;
  final void Function(double delta)? wheel, resize;
  final bool vertical, horizontalLayers;
  final SurfaceCursor cursor;

  /// False where the arrow keys do something else than [pan].
  final bool arrows;
  final void Function(double x,double y,bool start)? shiftRange;
  final ({int min, int max, int value, String description, void Function()? swap, void Function(int) set})? layers;

  /// Continuous drags use local coordinates, unlike the final map pan delta.
  final void Function(double x, double y)? dragStart, dragUpdate;
  final void Function(bool cancelled)? dragEnd;
  final void Function()? clearSelection;
  final void Function(double dx,double dy)? pan;
  final void Function(double x,double y,double delta)? wheelAt;
  const Surface(
    this.image,
    this.width,
    this.height,
    this.label, {
    this.pick,
    this.hover,
    this.drag,
    this.dragStart,
    this.dragUpdate,
    this.dragEnd,
    this.clearSelection,
    this.pan,
    this.wheelAt,
    this.wheel,
    this.resize,
    this.layers,
    this.shiftRange,
    this.horizontalLayers=false,
    this.vertical=false,
    this.cursor = SurfaceCursor.crosshair,
    this.arrows = true,
  });
  // A fallback is built even when the host has a slot, so it must stay free.
  Widget widget() =>
      PlatformSlot(surfaceSlot, this, fallback: const SizedBox.shrink());
}

/// An inert picture. A [live] one has a fixed size and keeps receiving frames.
class Picture {
  final Raster image;
  final String label;
  final double? width, height;
  final bool fillWidth, live;
  const Picture(this.image, this.label,
      {this.width, this.height, this.fillWidth = false, this.live = false});
}

const pictureSlot = Slot<Picture>('iris.studio.picture');

Widget picture(Raster image, {required String alt, double? width, double? height = 160, bool fillWidth = false, bool live = false}) =>
    PlatformSlot(
      pictureSlot,
      Picture(image, alt, width: width, height: height, fillWidth: fillWidth, live: live),
      fallback: const SizedBox.shrink(),
    );

/// Only mark the rendered preview itself. The host may expose its pixels to
/// a local agent, so controls and editor panels stay outside this boundary.
typedef PreviewCanvas = ({String label, Widget child});
const previewCanvasSlot = Slot<PreviewCanvas>('iris.studio.previewCanvas');
Widget previewCanvas(String label, Widget child) => PlatformSlot(
  previewCanvasSlot,
  (label: label, child: child),
  fallback: child,
);

class EditorTabSurface {
  final Widget child;
  final void Function() close;
  final void Function(bool) hover;
  const EditorTabSurface(this.child, this.close, this.hover);
}

const editorTabSlot = Slot<EditorTabSurface>('iris.studio.editorTab');

/// Holds the plain keys back that would open another view.
const Slot<Widget> settingsSlot = Slot<Widget>('iris.studio.settings');
Widget settingsArea(Widget child) =>
    PlatformSlot(settingsSlot, child, fallback: child);

const surfaceSlot = Slot<Surface>('iris.studio.surface');
Widget resizeEdge(void Function(double) resize,{String label='Resize sidebar'}) =>
    Surface(null, 6, 0, label, resize: resize).widget();

abstract class PaneWindow {
  void Function()? onClose;
  Future<bool> open(String title,double width,double height);
  void close();
}

class PaneContent {
  final PaneWindow window;
  final Widget child;
  const PaneContent(this.window,this.child);
}
const paneSlot = Slot<PaneContent>('iris.studio.pane');

typedef TerrainPatch = TerrainDetail;

/// A host that draws block volumes on a GPU. Null on the desktop.
abstract interface class RegionHost {
  static RegionHost? current;

  /// Null in browsers without a usable GPU. [changed] tells that a stage got
  /// ready, lost its volume, or ended.
  Future<RegionStage?> open(void Function() changed);
}

/// The GPU copy of the volume one view shows.
abstract interface class RegionStage {
  /// False once this stage will never draw again.
  bool get alive;

  /// Whether [covers] may still turn true without another [follow].
  bool get busy;

  /// Takes over the volume of [scene]. Costs nothing while it stays the same.
  void follow(RegionOrbit scene);

  /// Whether every block this camera can see is there.
  bool covers(RegionOrbit scene, {bool walk = false});
  void dispose();
}

/// A camera the host paints. The view changes [orbit] or [walk] in place and
/// calls [redraw], so moving the camera rebuilds no widget.
class LiveCamera {
  final RegionStage stage;
  final RegionOrbit orbit;
  final RegionWalk? walk;
  bool moving = false;
  void Function()? redraw;

  /// The whole picture, also after the host let go of it. Null while it moves.
  Pixels? Function()? picture;
  LiveCamera(this.stage, this.orbit, {this.walk});
}

/// The orbit camera follows the pointer. Fixed projections repeat a
/// quarter-turn on hold until a manual turn starts.
class TurnGesture {
  int? pointer;
  Timer? _hold;
  double _origin=0;
  double _y=0;
  bool _tap=false;
  void Function(double,double)? _orbit;
  void begin(int id,double x,void Function(int) turn,{double y=0,void Function(double,double)? orbit}) {
    end();
    pointer=id;
    _origin=x;
    _y=y;
    _tap=true;
    _orbit=orbit;
    if(orbit!=null) return;
    _hold=Timer.periodic(const Duration(milliseconds:520),(t){
      _tap=false;
      turn(1);
    });
  }
  void move(int id,double x,void Function(int)? turn,{double y=0}) {
    if(pointer!=id) return;
    final dx=x-_origin;
    if(_orbit!=null || dx.abs()+(y-_y).abs()>4 || !_tap) {
      _hold?.cancel();
      _tap=false;
      if(_orbit!=null) {
        _orbit!(dx,y-_y);
        _origin=x;
        _y=y;
        return;
      }
    }
    if(dx.abs()<46) return;
    _origin=x;
    turn?.call(dx.sign.toInt());
  }
  void release(int id,void Function(int)? turn) {
    if(pointer!=id) return;
    final tap=_tap;
    end(id);
    if(tap) turn?.call(1);
  }
  void end([int? id]) {
    if(id!=null && pointer!=id) return;
    pointer=null;
    _hold?.cancel();
  }
}

/// The zoom and the middle of a terrain view, for when it opens again.
class TerrainLens {
  double zoom = 1, _x = .5, _y = .5;

  void fit() {
    zoom = 1;
    _x = _y = .5;
  }

  void keep(double w, double h, double scale, double dx, double dy) {
    if (w <= 0 || h <= 0) return;
    zoom = scale;
    _x = (w / 2 - dx) / (w * scale);
    _y = (h / 2 - dy) / (h * scale);
  }

  (double, double) shift(double w, double h) =>
      (w / 2 - _x * w * zoom, h / 2 - _y * h * zoom);
}

class TerrainFrame {
  final Raster source;
  final TerrainLens? lens;

  /// Set while the host paints. [source] is an older frame then.
  final LiveCamera? live;
  /// Still pictures reset on a double click and never report a viewport.
  final bool still;
  final void Function(double,double)? pick, hover;
  final double height;
  final String label;
  final Object camera;
  final void Function(double) zoom;
  final TerrainPatch? patch;
  /// Takes the keyboard when it is first shown.
  final bool focus;
  final int widthUnits, heightUnits;
  final bool model;
  final void Function(int)? rotate;
  final void Function(double,double)? orbit;
  final bool Function(String,bool)? walkKey;
  final void Function(double,double,double)? grab;
  void grabAt(double x,double y,double w,double h,double scale) {
    if (grab==null || w<=0 || h<=0) return;
    final fit=math.min(w/widthUnits,h/heightUnits);
    grab!(widthUnits*.5+(x-w*.5)/fit,heightUnits*.5+(y-h*.5)/fit,scale*fit);
  }
  final void Function(
    double w,
    double h,
    double zoom,
    double dx,
    double dy,
    double ratio,
  )?
  viewport;
  const TerrainFrame(
    Pixels this.source,
    this.height,
    this.label,
    this.camera,
    this.zoom, {
    this.live,
    this.patch,
    this.viewport,
    this.widthUnits = 0,
    this.heightUnits = 0,
    this.model = false,
    this.focus = false,
    this.rotate,
    this.orbit,
    this.grab,
    this.walkKey,
    this.pick,
    this.lens,
  }) : still = false, hover = null;

  // The camera belongs to the resource, independently of the image revision.
  TerrainFrame.still(this.source, this.height, this.label, this.camera,
      {this.pick, this.hover,this.rotate}) :
      still=true, live=null, lens=null, focus=false, zoom=_ignore, patch=null, viewport=null, model=false, orbit=null, grab=null, walkKey=null,
      widthUnits=source.width,
      heightUnits=source.height;
  static void _ignore(double scale) {}

  void point(bool click,double x,double y,double width,double height) {
    final callback = click ? pick : hover;
    if (callback == null) return;
    final fit = math.min(width/widthUnits,height/heightUnits);
    final u = .5+(x-width/2)/(fit*widthUnits);
    final v = .5+(y-height/2)/(fit*heightUnits);
    if (u >= 0 && u < 1 && v >= 0 && v < 1) callback(u,v);
  }
  Widget widget() => SizedBox(
    height: height,
    child: PlatformSlot(terrainSlot, this, fallback: const SizedBox.shrink()),
  );
}

const terrainSlot = Slot<TerrainFrame>('iris.studio.terrain');

/// Only display pixels and camera controls cross the window boundary.
abstract class RegionWindow {
  void Function()? onClose, surface;
  void Function(int)? rotate;
  void Function(double)? slice;
  void Function(double, double, double, double, double, double)? viewport;
  Future<bool> open();
  void close();
  void send(String command, Map<String, Object> data);

  Raster? _base;
  Pixels? _patch;
  String? _caption;
  void caption(String text, bool dark) {
    if (_caption == '$dark/$text') return;
    _caption = '$dark/$text';
    send('caption', {'text': text, 'dark': dark});
  }

  void display(TerrainFrame view, int floor, int top, int y) {
    final patch = view.patch;
    if (_base == view.source && _patch == patch?.pixels) return;
    final change = _base != view.source;
    _base = view.source;
    _patch = patch?.pixels;
    send('draw', {
      'floor': floor, 'top': top, 'y': y,
      'w': view.widthUnits, 'h': view.heightUnits,
      if (change) ...{
        'width': view.source.width, 'height': view.source.height,
        'bytes': view.source.pixels().bytes,
      },
      if (patch != null) ...{
        'detail': patch.pixels.bytes,
        'pw': patch.pixels.width, 'ph': patch.pixels.height,
        'left': patch.bounds.left, 'edge': patch.bounds.top,
        'scale': patch.bounds.scale,
      },
    });
  }
}
