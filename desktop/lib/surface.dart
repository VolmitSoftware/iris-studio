import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart' show SynchronousFuture;
import 'package:flutter/rendering.dart' show PipelineOwner, RenderRepaintBoundary;
import 'mcp_workspace.dart' show ViewCapture;
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:iris_studio/pixels.dart';
import 'package:iris_studio/region.dart' show RegionCrop;
import 'package:iris_studio/surface.dart';

import 'live_picture.dart';

Widget nativeMouseNavigation(void Function(String) navigate, Widget child) =>
    Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (event) {
        KeyArea.press(event.pointer);
        if (event.kind != PointerDeviceKind.mouse) return;
        if (event.buttons == kBackMouseButton) navigate('MOUSEBACK');
        if (event.buttons == kForwardMouseButton) navigate('MOUSEFORWARD');
      },
      child: child,
    );

Widget nativeEditorTab(EditorTabSurface tab, Widget child) => MouseRegion(
  onEnter: (_) => tab.hover(true),
  onExit: (_) => tab.hover(false),
  child: GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTertiaryTapUp: (_) => tab.close(),
    child: child,
  ),
);

/// Keeps keys away from the shortcuts while the focus is in here, or after a
/// press in here until the next one somewhere else.
class KeyArea extends StatefulWidget {
  final bool Function(String key, bool command) keeps;
  final Widget child;
  const KeyArea(this.keeps, this.child, {super.key});

  static bool all(String key, bool command) => true;
  static bool arrows(String key, bool command) => key.startsWith('ARROW');
  static bool plain(String key, bool command) =>
      !command && key != 'ESCAPE' && !key.startsWith('ARROW');

  static (int, _KeyAreaState)? _pressed;
  static void press(int pointer) {
    if (_pressed?.$1 != pointer) _pressed = null;
  }

  static bool kept(BuildContext? focus, String key, bool command) {
    final _KeyAreaState? pressed = _pressed?.$2;
    if (pressed != null && pressed.mounted && pressed.widget.keeps(key, command)) {
      return true;
    }
    bool kept = false;
    focus?.visitAncestorElements((Element element) {
      final Widget area = element.widget;
      kept = area is KeyArea && area.keeps(key, command);
      return !kept;
    });
    return kept;
  }

  @override
  State<KeyArea> createState() => _KeyAreaState();
}

class _KeyAreaState extends State<KeyArea> {
  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: (PointerDownEvent event) =>
        KeyArea._pressed = (event.pointer, this),
    child: widget.child,
  );
}

/// Gives the keyboard to the control in it as soon as that is there. A field selects its text on its own then.
class StartFocus extends StatefulWidget {
  final Widget child;
  final bool takes;
  const StartFocus(this.child, {required this.takes, super.key});
  @override
  State<StartFocus> createState() => _StartFocusState();
}

class _StartFocusState extends State<StartFocus> {
  final FocusNode _around = FocusNode(canRequestFocus: false, skipTraversal: true);

  @override
  void initState() {
    super.initState();
    if (widget.takes) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _around.traversalDescendants.firstOrNull?.requestFocus());
    }
  }

  @override
  void dispose() {
    _around.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Focus(focusNode: _around, child: widget.child);
}

class NativeShade extends StatelessWidget {
  final void Function() onTap;
  const NativeShade(this.onTap, {super.key});
  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    excludeFromSemantics: true,
    onTap: onTap,
    child: const ColoredBox(color: Color(shadeColor)),
  );
}

Widget _panKeys(void Function(double,double)? pan, Widget child, [FocusNode? node]) {
  if (pan == null) return child;
  return KeyArea(KeyArea.arrows, Focus(
    focusNode: node,
    onKeyEvent: (node,event) {
      final keys = HardwareKeyboard.instance;
      if (event is KeyUpEvent || keys.isAltPressed || keys.isMetaPressed ||
          keys.isControlPressed) {
        return KeyEventResult.ignored;
      }
      final step = keys.isShiftPressed ? 128.0 : 32.0;
      switch (event.logicalKey) {
        case LogicalKeyboardKey.arrowLeft: pan(step,0);
        case LogicalKeyboardKey.arrowRight: pan(-step,0);
        case LogicalKeyboardKey.arrowUp: pan(0,step);
        case LogicalKeyboardKey.arrowDown: pan(0,-step);
        default: return KeyEventResult.ignored;
      }
      return KeyEventResult.handled;
    },
    child: Builder(builder:(context) => Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: (_) => Focus.of(context).requestFocus(),
      child: child,
    )),
  ));
}

Widget desktopSurface(Surface surface) {
  if (surface.layers case final layers?) {
    void select(int y) => layers.set(y.clamp(layers.min, layers.max));
    void scrub(Offset p) => surface.pick!(p.dx, p.dy);
    return Semantics(
      label: surface.label,
      slider: true,
      value: layers.description,
      increasedValue: layers.value < layers.max ? '${layers.value + 1}' : null,
      decreasedValue: layers.value > layers.min ? '${layers.value - 1}' : null,
      onIncrease: layers.value < layers.max ? () => select(layers.value + 1) : null,
      onDecrease: layers.value > layers.min ? () => select(layers.value - 1) : null,
      child: KeyArea(KeyArea.arrows, Focus(
        onKeyEvent: (_, event) {
          if (event is KeyUpEvent) return KeyEventResult.ignored;
          final step = HardwareKeyboard.instance.isShiftPressed ? 8 : 1;
          switch (event.logicalKey) {
            case LogicalKeyboardKey.arrowUp || LogicalKeyboardKey.arrowRight:
              select(layers.value + step);
            case LogicalKeyboardKey.arrowDown || LogicalKeyboardKey.arrowLeft:
              select(layers.value - step);
            case LogicalKeyboardKey.space when layers.swap != null:
              if (event is KeyDownEvent) layers.swap!();
            case LogicalKeyboardKey.home: select(layers.min);
            case LogicalKeyboardKey.end: select(layers.max);
            default: return KeyEventResult.ignored;
          }
          return KeyEventResult.handled;
        },
        child: Builder(builder: (context) {
          final node = Focus.of(context);
          return MouseRegion(
            cursor: surface.horizontalLayers ? SystemMouseCursors.resizeLeftRight : SystemMouseCursors.resizeUpDown,
            child: Listener(
              onPointerDown:(event){
                if(event.buttons==kMiddleMouseButton) {
                  node.requestFocus();
                  surface.shiftRange?.call(event.localPosition.dx,event.localPosition.dy,true);
                }
              },
              onPointerMove:(event){
                if(event.buttons==kMiddleMouseButton) surface.shiftRange?.call(event.localPosition.dx,event.localPosition.dy,false);
              },
              child:GestureDetector(
              behavior: HitTestBehavior.opaque,
              dragStartBehavior: DragStartBehavior.down,
              onTapUp: (e) {
                node.requestFocus();
                scrub(e.localPosition);
              },
              onPanStart: (e) {
                node.requestFocus();
                scrub(e.localPosition);
              },
              onPanUpdate: (e) => surface.dragUpdate!(e.localPosition.dx,e.localPosition.dy),
              child: Container(
                width: surface.width, height: surface.height,
                decoration: node.hasFocus ? BoxDecoration(
                  border: Border.all(color: const Color(0x80548af7)),
                  borderRadius: BorderRadius.circular(studioRadius),
                ) : null,
              ),
            )),
          );
        }),
      )),
    );
  }
  if (surface.resize case final resize?) {
    return MouseRegion(
      cursor: surface.vertical ? SystemMouseCursors.resizeUpDown : SystemMouseCursors.resizeLeftRight,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onHorizontalDragUpdate: surface.vertical ? null : (d) => resize(d.delta.dx),
        onVerticalDragUpdate: surface.vertical ? (d)=>resize(d.delta.dy) : null,
      ),
    );
  }
  Offset start = Offset.zero;
  bool cancelled = false;
  final view = _panKeys(surface.arrows ? surface.pan ?? surface.drag : null, MouseRegion(
    cursor: switch (surface.cursor) {
      SurfaceCursor.crosshair => SystemMouseCursors.precise,
      SurfaceCursor.grab => SystemMouseCursors.grab,
      SurfaceCursor.grabbing => SystemMouseCursors.grabbing,
      SurfaceCursor.pointer => SystemMouseCursors.click,
    },
    onHover: (event) =>
        surface.hover?.call(event.localPosition.dx, event.localPosition.dy),
    child: Listener(
      // Flutter also ends an accepted pan after a pointer cancellation.
      onPointerCancel: (_) => cancelled = true,
      onPointerDown: (e) {
        cancelled=false;
        if(e.buttons==kSecondaryMouseButton) surface.clearSelection?.call();
      },
      onPointerMove:(e) {
        if(e.buttons==kMiddleMouseButton) surface.pan?.call(e.delta.dx,e.delta.dy);
      },
      onPointerSignal: (event) {
        if (event is PointerScrollEvent) {
          surface.wheel?.call(event.scrollDelta.dy);
          surface.wheelAt?.call(event.localPosition.dx,event.localPosition.dy,event.scrollDelta.dy);
        }
      },
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapUp: (d) =>
            surface.pick?.call(d.localPosition.dx, d.localPosition.dy),
        dragStartBehavior: surface.dragStart == null
            ? DragStartBehavior.start
            : DragStartBehavior.down,
        onPanStart: (details) {
          start = details.localPosition;
          surface.dragStart?.call(start.dx, start.dy);
        },
        onPanUpdate: (d) =>
            surface.dragUpdate?.call(d.localPosition.dx, d.localPosition.dy),
        onPanCancel: () => surface.dragEnd?.call(true),
        onPanEnd: (details) {
          final end = details.localPosition - start;
          surface.drag?.call(end.dx, end.dy);
          surface.dragEnd?.call(cancelled);
        },
        child: ClipRRect(
          borderRadius: BorderRadius.circular(studioRadius),
          child: switch (surface.image) {
            null => SizedBox(width: surface.width, height: surface.height),
            final Raster image => Image(
                image: _provider(image),
                semanticLabel: surface.label,
                width: surface.width,
                height: surface.height,
                fit: BoxFit.cover,
                filterQuality: FilterQuality.none,
                gaplessPlayback: true,
              ),
          },
        ),
      ),
    ),
  ));
  return surface.image == null ? view : NativePreviewCanvas(surface.label, child: view);
}

void _decode(Raster image, ui.ImageDecoderCallback accept) => switch (image) {
  PngImage() => ui.decodeImageFromList(image.bytes, accept),
  Pixels() => ui.decodeImageFromPixels(
      _premultiplied(image), image.width, image.height, ui.PixelFormat.rgba8888, accept),
};

Future<ui.Image> _image(Raster image) {
  final Completer<ui.Image> ready = Completer<ui.Image>();
  _decode(image, ready.complete);
  return ready.future;
}

/// The engine takes colours that are already multiplied with their alpha.
Uint8List _premultiplied(Pixels image) {
  if (image.multiplied case final Uint32List ready?) return Uint8List.sublistView(ready);
  final Uint32List rgba = image.rgba;
  Uint32List? out;
  for (int i = 0; i < rgba.length; i++) {
    final int px = rgba[i];
    if (px >>> 24 == 255 || px == 0) continue;
    (out ??= Uint32List.fromList(rgba))[i] = Pixels.multiply(px);
  }
  return out == null ? image.bytes : Uint8List.sublistView(out);
}

/// Raw pixels in Flutter's image cache, keyed by the frame itself.
class PixelImage extends ImageProvider<PixelImage> {
  final Pixels pixels;
  const PixelImage(this.pixels);

  @override
  Future<PixelImage> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture<PixelImage>(this);

  @override
  ImageStreamCompleter loadImage(PixelImage key, ImageDecoderCallback decode) {
    final Completer<ImageInfo> ready = Completer<ImageInfo>();
    _decode(pixels, (ui.Image image) => ready.complete(ImageInfo(image: image)));
    return OneFrameImageStreamCompleter(ready.future);
  }

  @override
  bool operator ==(Object other) => other is PixelImage && identical(other.pixels, pixels);
  @override
  int get hashCode => identityHashCode(pixels);
}

ImageProvider _provider(Raster image) => switch (image) {
  PngImage() => MemoryImage(image.bytes),
  Pixels() => PixelImage(image),
};

Widget nativePicture(Picture data) => Image(
  image: _provider(data.image),
  semanticLabel: data.label,
  width: data.fillWidth ? double.infinity : data.width,
  height: data.height,
  fit: BoxFit.contain,
  gaplessPlayback: true,
);

// Capture just the canvas, never the containing window or a pairing dialog.
final _canvases = <_PreviewBoundary>{};
List<ViewCapture> terrainCaptures() => [
  for (final view in _canvases)
    if (view.available) (name: view.label, png: view.capture),
];

class NativePreviewCanvas extends SingleChildRenderObjectWidget {
  final String label;
  final bool ready;
  const NativePreviewCanvas(this.label, {required super.child, this.ready = true, super.key});

  @override
  RenderRepaintBoundary createRenderObject(BuildContext context) =>
      _PreviewBoundary(label, ready, View.of(context).devicePixelRatio);

  @override
  void updateRenderObject(BuildContext context, covariant RenderRepaintBoundary renderObject) {
    (renderObject as _PreviewBoundary)
      ..label = label
      ..ready = ready
      ..ratio = View.of(context).devicePixelRatio;
  }
}

class _PreviewBoundary extends RenderRepaintBoundary {
  String label;
  bool ready;
  double ratio;
  _PreviewBoundary(this.label, this.ready, this.ratio);

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _canvases.add(this);
  }

  @override
  void detach() {
    _canvases.remove(this);
    super.detach();
  }

  bool get available => ready && attached && hasSize && !size.isEmpty && layer?.attached == true;

  Future<Uint8List> capture() async {
    await WidgetsBinding.instance.endOfFrame;
    if (!available) throw const FormatException('Viewport closed.');
    final frame = await toImage(pixelRatio: math.min(ratio, 2048 / size.longestSide));
    try {
      final data = await frame.toByteData(format: ui.ImageByteFormat.png);
      return Uint8List.sublistView(data!);
    } finally {
      frame.dispose();
    }
  }
}

class NativeTerrain extends StatefulWidget {
  final TerrainFrame data;
  const NativeTerrain(this.data, {super.key});

  @override
  State<NativeTerrain> createState() => _NativeTerrainState();
}

class _NativeTerrainState extends State<NativeTerrain> {
  late final turn=TurnGesture();
  // Claim secondary drags before InteractiveViewer starts a simultaneous pan.
  final secondary = EagerGestureRecognizer(
    allowedButtonsFilter: (buttons) => buttons == kSecondaryMouseButton,
  );
  final camera = TransformationController();
  final FocusNode _keys = FocusNode();
  final LivePicture _live = LivePicture();
  ui.Image? image, detail;
  Raster? decodedSource;
  TerrainPatch? decodedPatch;

  /// How often software took over from the graphics card.
  int _returns = 0;
  Size viewport = Size.zero;
  double ratio = 1;
  void track() {
    if (!mounted || viewport.isEmpty) return;
    final value = camera.value, scale = value.getMaxScaleOnAxis();
    final offset = value.getTranslation();
    widget.data.zoom(scale);
    widget.data.viewport?.call(
      viewport.width,
      viewport.height,
      scale,
      offset.x,
      offset.y,
      ratio,
    );
    widget.data.lens?.keep(viewport.width, viewport.height, scale, offset.x, offset.y);
  }

  /// Returns to the place from before the view was closed or changed its size.
  void reopen() {
    final TerrainLens? lens = widget.data.lens;
    if (lens == null) return;
    final double zoom = lens.zoom;
    final (double x, double y) = lens.shift(viewport.width, viewport.height);
    camera.value = Matrix4.diagonal3Values(zoom, zoom, zoom)
      ..setTranslationRaw(x, y, 0);
  }

  @override
  void reassemble() {
    super.reassemble();
    camera.removeListener(track);
    camera.addListener(track);
  }

  bool pending = false;

  @override
  void initState() {
    super.initState();
    camera.addListener(track);
    if (widget.data.focus) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _keys.requestFocus());
    }
    _live.take(widget.data.live);
    unawaited(decode());
  }

  @override
  void didUpdateWidget(NativeTerrain oldWidget) {
    super.didUpdateWidget(oldWidget);
    _live.take(widget.data.live);
    if (widget.data.live == null && oldWidget.data.live != null) _returns++;
    if (oldWidget.data.camera != widget.data.camera) {
      turn.end();
      camera.value = Matrix4.identity();
    }
    if(widget.data.model && oldWidget.data.source!=widget.data.source) {
      WidgetsBinding.instance.addPostFrameCallback((_)=>track());
    }
    unawaited(decode());
    if (decodedSource == widget.data.source) _show();
  }

  /// The last picture of the graphics card stays until software has a newer one.
  void _show() {
    if (decodedPatch == widget.data.patch) _live.leave();
  }

  /// Shows a picture and its patch together. Newer ones that arrive while the
  /// engine reads these come next, so a fast camera still shows every turn.
  Future<void> decode() async {
    if (pending) return;
    pending = true;
    while (mounted) {
      final Raster source = widget.data.source;
      final TerrainPatch? patch = widget.data.patch;
      final int returns = _returns;
      // Other threads still paint the first picture.
      final bool fresh = source != decodedSource && source.width > 0;
      if (!fresh && patch == decodedPatch) break;
      final List<ui.Image> next = await Future.wait(<Future<ui.Image>>[
        if (fresh) _image(source),
        if (patch != null && patch != decodedPatch) _image(patch.pixels),
      ]);
      if (!mounted) {
        for (final ui.Image picture in next) {
          picture.dispose();
        }
        return;
      }
      final ui.Image? whole = image, part = detail;
      setState(() {
        if (fresh) {
          image = next.first;
          decodedSource = source;
        }
        if (patch != decodedPatch) detail = patch == null ? null : next.last;
        decodedPatch = patch;
        // Software may have painted this one before the graphics card took over.
        if (returns == _returns || source == widget.data.source) _show();
      });
      if (whole != image) whole?.dispose();
      if (part != detail) part?.dispose();
    }
    pending = false;
  }

  void point(bool click, Offset offset) {
    final local = camera.toScene(offset);
    widget.data.point(click,local.dx,local.dy,viewport.width,viewport.height);
  }

  @override
  void dispose() {
    turn.end();
    secondary.dispose();
    camera.removeListener(track);
    camera.dispose();
    _keys.dispose();
    _live.close(widget.data);
    detail?.dispose();
    image?.dispose();
    super.dispose();
  }

  CustomPainter _painter(double ratio) {
    final CustomPainter software = _TerrainPainter(image, detail, decodedPatch, widget.data, camera, ratio);
    return _live.shows
        ? LivePainter(_live, widget.data, camera, MediaQuery.devicePixelRatioOf(context), software)
        : software;
  }

  @override
  Widget build(BuildContext context) {
    final bool ready = image != null || _live.shows;
    if(widget.data.walkKey case final key?){
      return NativePreviewCanvas(widget.data.label, ready: ready, child:KeyArea(KeyArea.all, Focus(
        autofocus:true,
        onFocusChange:(active){if(!active) key('BLUR',false);},
        onKeyEvent:(_,event){
          final logical=event.logicalKey;
          final name=logical==LogicalKeyboardKey.space ? 'SPACE'
            : logical==LogicalKeyboardKey.shiftLeft || logical==LogicalKeyboardKey.shiftRight ? 'SHIFT'
            : logical.keyLabel.toUpperCase().replaceAll(' ','');
          return key(name,event is! KeyUpEvent) ? KeyEventResult.handled : KeyEventResult.ignored;
        },
        child:Builder(builder:(context)=>Listener(
          behavior:HitTestBehavior.opaque,
          onPointerDown:(_)=>Focus.of(context).requestFocus(),
          onPointerMove:(e){
            if(e.buttons!=0) widget.data.orbit?.call(e.delta.dx,e.delta.dy);
          },
          child:LayoutBuilder(builder:(context,size){
            viewport=Size(size.maxWidth,widget.data.height);
            return Semantics(label:widget.data.label,image:true,
              child:CustomPaint(size:viewport,painter:_painter(1)));
          }),
        )),
      )));
    }
    return NativePreviewCanvas(widget.data.label, ready: ready, child:Semantics(
    label: widget.data.label,
    image: true,
    child: _panKeys((x,y) {
      final matrix = camera.value.clone();
      matrix.setTranslationRaw(matrix.entry(0,3)+x,matrix.entry(1,3)+y,0);
      camera.value = matrix;
    }, GestureDetector(
      onDoubleTap: widget.data.model || widget.data.still ?
          () {
            camera.value = Matrix4.identity();
            widget.data.center?.call();
          } : null,
      onTapUp: widget.data.pick == null ? null : (event) => point(true,event.localPosition),
      child: Listener(
      onPointerDown:(event){
        final rotate=widget.data.rotate;
        if((rotate!=null || widget.data.orbit!=null) && event.buttons==kSecondaryMouseButton) {
          final local = camera.toScene(event.localPosition);
          widget.data.grabAt(local.dx,local.dy,viewport.width,viewport.height,camera.value.getMaxScaleOnAxis()*ratio);
          turn.begin(event.pointer,event.position.dx,(d)=>widget.data.rotate?.call(d),
              y:event.position.dy,orbit:widget.data.orbit);
        }
      },
      onPointerMove:(event)=>turn.move(event.pointer,event.position.dx,widget.data.rotate,y:event.position.dy),
      onPointerUp:(event)=>turn.release(event.pointer,widget.data.rotate),
      onPointerCancel:(event)=>turn.end(event.pointer),
      onPointerHover: widget.data.hover == null ? null : (event) => point(false,event.localPosition),
      // Keep a parent ScrollView from moving the page under the cursor.
      onPointerSignal: (event) {
        if (event is PointerScrollEvent) {
          GestureBinding.instance.pointerSignalResolver.register(event, (_) {});
        }
      },
      child: LayoutBuilder(
        builder: (context, constraints) {
          final size = Size(constraints.maxWidth, widget.data.height);
          final pixelRatio = MediaQuery.devicePixelRatioOf(context);
          if (size != viewport || pixelRatio != ratio) {
            viewport = size;
            ratio = pixelRatio;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) reopen();
              track();
            });
          }
          return ClipRRect(
            borderRadius: BorderRadius.circular(studioRadius),
            child: InteractiveViewer(
            transformationController: camera,
            trackpadScrollCausesScale: true,
            scaleFactor: 350,
            minScale: .5,
            maxScale: widget.data.orbit!=null ? 64 : widget.data.model || widget.data.viewport == null ? 12 : 64,
            boundaryMargin: const EdgeInsets.all(double.infinity),
            child: Listener(
              behavior: HitTestBehavior.opaque,
              onPointerDown: secondary.addPointer,
              child: CustomPaint(
              size: size,
              painter: _painter(ratio),
              ),
            ),
            ),
          );
        },
      ),
    )), _keys),
  ));
  }
}

class _TerrainPainter extends CustomPainter {
  final ui.Image? image, detail;
  final TerrainPatch? patch;
  final TerrainFrame frame;
  final TransformationController camera;
  final double ratio;
  _TerrainPainter(
    this.image,
    this.detail,
    this.patch,
    this.frame,
    this.camera,
    this.ratio,
  ) : super(repaint: camera);

  @override
  void paint(Canvas canvas, Size size) {
    final source = image;
    if (source == null) return;
    Rect pixels(ui.Image img) =>
        Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble());
    final fit = math.min(
      size.width / source.width,
      size.height / source.height,
    );
    final base = Rect.fromCenter(
      center: size.center(Offset.zero),
      width: source.width * fit,
      height: source.height * fit,
    );
    final part = patch;
    final overlay = detail;
    final zoom = camera.value.getMaxScaleOnAxis();
    final physicalScale = zoom * ratio;
    final paint = Paint()
      ..filterQuality = physicalScale * fit >= 1
          ? FilterQuality.none
          : FilterQuality.low;
    if (part == null || overlay == null) {
      canvas.drawImageRect(source, pixels(source), base, paint);
      return;
    }
    // The camera can wait for a frame of another size already.
    final double unit = math.min(size.width / part.width, size.height / part.height);
    final RegionCrop bounds = part.bounds;
    final rect = Rect.fromLTWH(
      (size.width - part.width * unit) / 2 + bounds.left * unit,
      (size.height - part.height * unit) / 2 + bounds.top * unit,
      bounds.width * unit,
      bounds.height * unit,
    );
    canvas.save();
    canvas.clipRect(rect, clipOp: ui.ClipOp.difference, doAntiAlias: false);
    canvas.drawImageRect(source, pixels(source), base, paint);
    canvas.restore();
    paint.filterQuality = physicalScale * unit >= bounds.scale
        ? FilterQuality.none
        : FilterQuality.low;
    canvas.drawImageRect(overlay, pixels(overlay), rect, paint);
  }

  @override
  bool shouldRepaint(_TerrainPainter old) =>
      ratio != old.ratio ||
      image != old.image ||
      detail != old.detail ||
      patch != old.patch;
}
