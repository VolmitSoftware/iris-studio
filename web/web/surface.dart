import 'dart:async';
import 'dart:typed_data';
import 'dart:math' as math;
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:iris_studio/picture_urls.dart';
import 'package:iris_studio/pixels.dart';
import 'package:iris_studio/region.dart' show RegionCrop;
import 'package:iris_studio/surface.dart';
import 'package:jaspr/client.dart';
import 'package:jaspr/dom.dart' as dom;
import 'package:web/web.dart' as web;

import 'gpu_host.dart';

@JS('irisOpenPane')
external JSFunction? _openPane(String title,double width,double height,JSFunction closed);

class BrowserPaneWindow extends PaneWindow {
  JSFunction? move;
  @override
  Future<bool> open(String title,double width,double height) async {
    move=_openPane(title,width,height,(() {
      move=null;
      onClose?.call();
    }).toJS);
    return move!=null;
  }
  @override
  void close() {
    move?.callAsFunction(null,null);
    move=null;
  }
}

class BrowserPane extends StatefulComponent {
  final BrowserPaneWindow window;
  final Component child;
  const BrowserPane(this.window,this.child);
  @override
  State<BrowserPane> createState()=>_BrowserPaneState();
}

class _BrowserPaneState extends State<BrowserPane> {
  final node=GlobalNodeKey<web.HTMLDivElement>();
  @override
  Component build(BuildContext context) {
    context.binding.addPostFrameCallback((){
      if(mounted && node.currentNode!=null) component.window.move?.callAsFunction(null,node.currentNode);
    });
    return Component.element(tag:'div',key:node,children:[
      Component.element(tag:'div',children:[component.child]),
    ]);
  }
}

Component browserShade(void Function() onTap) => Component.element(
  tag: 'div',
  attributes: const <String, String>{'data-shade': ''},
  styles: dom.Styles(raw: <String, String>{
    'width': '100%',
    'height': '100%',
    'background': '#${shadeColor.toRadixString(16).substring(2)}${shadeColor.toRadixString(16).substring(0, 2)}',
  }),
  events: <String, EventCallback>{'click': (_) => onTap()},
);

Component browserEditorTab(EditorTabSurface tab, Component child) =>
    Component.element(
      tag: 'div',
      events: {
        'mouseenter': (_) => tab.hover(true),
        'mouseleave': (_) => tab.hover(false),
        'mousedown': (event) {
          if ((event as web.MouseEvent).button == 1) event.preventDefault();
        },
        'auxclick': (event) {
          if ((event as web.MouseEvent).button != 1) return;
          event.preventDefault();
          tab.close();
        },
      },
      children: [child],
    );

// Pointer events may carry fractional CSS pixels (for example on a scaled
// canvas). Reading those coordinates through integer getters fails in JS.
extension type Coordinates(JSObject _) implements JSObject {
  external double get clientX;
  external double get clientY;
  external double get offsetX;
  external double get offsetY;
}

final PictureUrls _urls = PictureUrls(limit: 8 << 20, open: _open, close: (String url) => web.URL.revokeObjectURL(url));

/// Pixels go out as an uncompressed bitmap, which keeps the browser's scaling.
String _open(Raster image) => web.URL.createObjectURL(switch (image) {
  PngImage() => _png(image),
  Pixels() => web.Blob(<web.BlobPart>[_bitmapHeader(image).toJS, image.bytes.toJS].toJS,
      web.BlobPropertyBag(type: 'image/bmp')),
});

web.Blob _png(PngImage image) => web.Blob(<web.BlobPart>[image.bytes.toJS].toJS, web.BlobPropertyBag(type: 'image/png'));

/// BITMAPV4HEADER with channel masks in the order [Pixels] stores them. The
/// negative height means the first row is the top one.
Uint8List _bitmapHeader(Pixels image) {
  const int size = 122;
  final ByteData out = ByteData(size);
  out.setUint16(0, 0x4d42, Endian.little);
  void word(int at, int value) => out.setInt32(at, value, Endian.little);
  word(2, size + image.rgba.lengthInBytes);
  word(10, size);
  word(14, 108);
  word(18, image.width);
  word(22, -image.height);
  out.setUint16(26, 1, Endian.little);
  out.setUint16(28, 32, Endian.little);
  word(30, 3);
  word(34, image.rgba.lengthInBytes);
  out.setUint32(54, 0x000000ff, Endian.little);
  out.setUint32(58, 0x0000ff00, Endian.little);
  out.setUint32(62, 0x00ff0000, Endian.little);
  out.setUint32(66, 0xff000000, Endian.little);
  word(70, 0x73524742);
  return Uint8List.sublistView(out);
}

/// ImageData views the frame, so the only copy is the canvas backing store.
void _put(web.CanvasRenderingContext2D context, Pixels image) {
  final Uint8ClampedList view = Uint8ClampedList.sublistView(image.rgba);
  context.putImageData(web.ImageData(view.toJS, image.width, image.height.toJS), 0, 0);
}

/// The layer is resized and painted in one step. [scale] is device pixels per
/// image pixel: browsers shrink a canvas without filtering, so that is done here.
void _paint(web.HTMLCanvasElement layer, Pixels image, [double scale = 1]) {
  if (scale >= 1) {
    if (layer.width != image.width) layer.width = image.width;
    if (layer.height != image.height) layer.height = image.height;
    _put(layer.getContext('2d') as web.CanvasRenderingContext2D, image);
    return;
  }
  final web.HTMLCanvasElement full = web.HTMLCanvasElement()
    ..width = image.width
    ..height = image.height;
  _put(full.getContext('2d') as web.CanvasRenderingContext2D, image);
  _shrink(layer, full, image.width, image.height, scale);
  full.width = full.height = 0;
}

void _shrink(web.HTMLCanvasElement layer, web.CanvasImageSource image, int width, int height, double scale) {
  layer
    ..width = math.max(1, (width * scale).round())
    ..height = math.max(1, (height * scale).round());
  (layer.getContext('2d') as web.CanvasRenderingContext2D)
    ..imageSmoothingQuality = 'medium'
    ..drawImage(image, 0, 0, layer.width, layer.height);
}

/// Null for a file the browser cannot read.
Future<web.ImageBitmap?> _decode(PngImage image) async {
  try {
    return await web.window.createImageBitmap(_png(image)).toDart;
  } catch (error) {
    web.console.warn('Unreadable picture: $error'.toJS);
    return null;
  }
}

/// One canvas for a picture whose frames keep changing. The browser keeps the
/// decoded copy of every image element it has shown; a canvas holds one frame.
class _FrameCanvas extends StatefulComponent {
  final Raster image;
  final String label;
  final double width, height;
  const _FrameCanvas(this.image, this.label, this.width, this.height);
  @override
  State<_FrameCanvas> createState() => _FrameCanvasState();
}

class _FrameCanvasState extends State<_FrameCanvas> {
  final GlobalNodeKey<web.HTMLDivElement> _box = GlobalNodeKey<web.HTMLDivElement>();
  // Jaspr removes attributes it did not set, and a canvas keeps its size there.
  final web.HTMLCanvasElement _layer = web.HTMLCanvasElement()
    ..style.cssText = 'display:block;width:100%;height:100%;object-fit:cover;border-radius:inherit;';
  Object? _shown;
  String? _named;

  void _name() {
    final String label = component.label;
    if (label == _named) return;
    _named = label;
    if (label.isEmpty) {
      _layer
        ..setAttribute('aria-hidden', 'true')
        ..removeAttribute('aria-label')
        ..removeAttribute('role');
    } else {
      _layer
        ..removeAttribute('aria-hidden')
        ..setAttribute('role', 'img')
        ..setAttribute('aria-label', label);
    }
  }

  void _draw() {
    final web.HTMLDivElement? box = _box.currentNode;
    if (!mounted || box == null) return;
    _name();
    final Raster image = component.image;
    final double fit = web.window.devicePixelRatio *
        math.max(component.width / image.width, component.height / image.height);
    final double scale = math.min(1, fit);
    final Object frame = (image, scale);
    if (frame == _shown) return;
    _shown = frame;
    switch (image) {
      case Pixels():
        _paint(_layer, image, scale);
        if (_layer.parentNode != box) box.appendChild(_layer);
      case PngImage():
        unawaited(_decode(image).then((web.ImageBitmap? bitmap) {
          if (mounted && _shown == frame) {
            if (bitmap == null) {
              _layer.remove();
            } else {
              _shrink(_layer, bitmap, bitmap.width, bitmap.height, scale);
              if (_layer.parentNode != box) box.appendChild(_layer);
            }
          }
          bitmap?.close();
        }));
    }
  }

  @override
  void dispose() {
    _layer.width = _layer.height = 0;
    super.dispose();
  }

  @override
  Component build(BuildContext context) {
    context.binding.addPostFrameCallback(_draw);
    return Component.element(
      tag: 'div',
      key: _box,
      styles: dom.Styles(raw: <String, String>{
        'width': '${component.width}px',
        'height': '${component.height}px',
        'max-width': '100%',
        'pointer-events': 'none',
        'border-radius': 'inherit',
      }),
    );
  }
}

class BrowserPicture extends StatelessComponent {
  final Picture data;
  const BrowserPicture(this.data);

  @override
  Component build(BuildContext context) => data.live
      ? _FrameCanvas(data.image, data.label, data.width!, data.height!)
      : _StillPicture(data);
}

class _StillPicture extends StatefulComponent {
  final Picture data;
  const _StillPicture(this.data);
  @override
  State<_StillPicture> createState() => _StillPictureState();
}

class _StillPictureState extends State<_StillPicture> {
  late Raster _image;
  late String _url;

  @override
  void initState() {
    super.initState();
    _url = _urls.take(_image = component.data.image);
  }

  @override
  void didUpdateComponent(_StillPicture old) {
    super.didUpdateComponent(old);
    final Raster before = _image, next = component.data.image;
    if (before == next) return;
    _url = _urls.take(_image = next);
    _urls.release(before);
  }

  @override
  void dispose() {
    _urls.release(_image);
    super.dispose();
  }

  @override
  Component build(BuildContext context) {
    final Picture data = component.data;
    return Component.element(
      tag: 'img',
      styles: dom.Styles(raw: <String, String>{
        'display': 'block',
        if (data.fillWidth) 'width': '100%' else if (data.width != null) 'width': '${data.width}px',
        if (data.height != null) 'height': '${data.height}px',
        'max-width': '100%',
        'object-fit': 'contain',
      }),
      attributes: <String, String>{'alt': data.label, 'src': _url},
    );
  }
}

void _panKey(web.Event event,void Function(double,double) pan) {
  final key = event as web.KeyboardEvent;
  if (key.altKey || key.metaKey || key.ctrlKey) return;
  final step = key.shiftKey ? 128.0 : 32.0;
  switch(key.key) {
    case 'ArrowLeft': pan(step,0);
    case 'ArrowRight': pan(-step,0);
    case 'ArrowUp': pan(0,step);
    case 'ArrowDown': pan(0,-step);
    default: return;
  }
  key.preventDefault();
  key.stopPropagation();
}

class BrowserSurface extends StatefulComponent {
  final Surface surface;
  const BrowserSurface(this.surface);
  @override
  State<BrowserSurface> createState() => _SurfaceState();
}

class _SurfaceState extends State<BrowserSurface> {
  int? pointer;
  double startX = 0, startY = 0, localX = 0, localY = 0;
  bool dragging = false;
  bool panning = false;

  void cancel(web.Event e) {
    if ((e as web.PointerEvent).pointerId != pointer) return;
    pointer = null;
    if (dragging) component.surface.dragEnd?.call(true);
    dragging = false;
  }

  void move(web.PointerEvent event) {
    final s = component.surface;
    final point = Coordinates(event);
    if (!dragging &&
        (point.clientX - startX).abs() + (point.clientY - startY).abs() >= 4) {
      dragging = true;
      s.dragStart?.call(localX, localY);
    }
    if (dragging) s.dragUpdate?.call(point.offsetX, point.offsetY);
  }

  @override
  Component build(BuildContext context) {
    final s = component.surface;
    final image = s.image;
    return Component.element(
      tag: 'div',
      attributes: {
        'aria-label': s.label,
        if (s.arrows && (s.drag != null || s.pan!=null)) 'tabindex':'0',
        'role': s.layers != null ? 'slider' : s.resize != null ? 'separator' : 'img',
        if (s.layers case final levels?) ...{
          'tabindex': '0',
          'aria-orientation': s.horizontalLayers ? 'horizontal' : 'vertical',
          'aria-valuemin': '${levels.min}',
          'aria-valuemax': '${levels.max}',
          'aria-valuenow': '${levels.value}',
          'aria-valuetext': levels.description,
        },
        if(s.resize!=null) 'aria-orientation':s.vertical ? 'horizontal' : 'vertical',
      },
      styles: dom.Styles(
        raw: {
          'width': s.vertical ? '100%' : '${s.width}px',
          'height': s.resize!=null && !s.vertical ? '100%' : '${s.height}px',
          'touch-action': 'none',
          'cursor': s.layers != null ? (s.horizontalLayers ? 'ew-resize' : 'ns-resize') : s.resize==null ? s.cursor.name : s.vertical ? 'row-resize' : 'col-resize',
          if (image != null) 'border-radius': '${studioRadius}px',
        },
      ),
      children: [
        if (image != null)
          _FrameCanvas(image, '', s.width, s.height),
      ],
      events: {
        if (s.pan??s.drag case final pan? when s.arrows) 'keydown': (e) => _panKey(e,pan),
        if (s.layers case final levels?) 'keydown': (e) {
          final key = e as web.KeyboardEvent;
          if (key.key == ' ' && levels.swap != null) {
            e.preventDefault();
            e.stopPropagation();
            if (!key.repeat) levels.swap!();
            return;
          }
          final step = key.shiftKey ? 8 : 1;
          final y = switch (key.key) {
            'ArrowUp' || 'ArrowRight' => levels.value + step,
            'ArrowDown' || 'ArrowLeft' => levels.value - step,
            'Home' => levels.min,
            'End' => levels.max,
            _ => null,
          };
          if (y == null) return;
          e.preventDefault();
          e.stopPropagation();
          levels.set(y.clamp(levels.min, levels.max));
        },
        if (s.clearSelection!=null) 'contextmenu':(e)=>e.preventDefault(),
        'pointerdown': (e) {
          final event = e as web.PointerEvent;
          final point = Coordinates(event);
          if(pointer!=null) return;
          if(event.button==2) {s.clearSelection?.call();return;}
          panning=event.button==1 && (s.pan!=null || s.shiftRange!=null);
          if(panning) s.shiftRange?.call(point.offsetX,point.offsetY,true);
          if (event.button != 0 && !panning) return;
          if(panning) e.preventDefault();
          pointer = event.pointerId;
          localX = point.offsetX;
          localY = point.offsetY;
          (event.currentTarget as web.Element).setPointerCapture(
            event.pointerId,
          );
          startX = point.clientX;
          startY = point.clientY;
        },
        'pointermove': (e) {
          final event = e as web.PointerEvent;
          final point = Coordinates(event);
          if (pointer != null && pointer != event.pointerId) return;
          if(pointer!=null && panning) {
            s.shiftRange?.call(point.offsetX,point.offsetY,false);
            s.pan?.call(point.clientX-startX,point.clientY-startY);
            startX=point.clientX;
            startY=point.clientY;
          } else if (pointer != null && s.resize != null) {
            s.resize!(s.vertical ? point.clientY-startY : point.clientX - startX);
            startX = point.clientX;
            startY = point.clientY;
          } else if (pointer != null && s.dragStart != null) {
            move(event);
          } else {
            s.hover?.call(point.offsetX, point.offsetY);
          }
        },
        'pointercancel': cancel,
        'lostpointercapture': cancel,
        'pointerup': (e) {
          final event = e as web.PointerEvent;
          if (pointer != event.pointerId) return;
          if(panning) {
            final p=Coordinates(event);
            s.shiftRange?.call(p.offsetX,p.offsetY,false);
            pointer=null;panning=false;return;
          }
          final point = Coordinates(event);
          move(event);
          pointer = null;
          if (dragging) {
            dragging = false;
            s.drag?.call(point.clientX - startX, point.clientY - startY);
            s.dragEnd?.call(false);
          } else {
            s.pick?.call(point.offsetX, point.offsetY);
          }
        },
        'wheel': (e) {
          if (s.wheel == null && s.wheelAt==null) return;
          e.preventDefault();
          final delta=(e as web.WheelEvent).deltaY;
          s.wheel?.call(delta);
          s.wheelAt?.call(Coordinates(e).offsetX,Coordinates(e).offsetY,
            delta*(e.deltaMode==1 ? 16 : e.deltaMode==2 ? s.height : 1));
        },
      },
    );
  }
}

class BrowserTerrain extends StatefulComponent {
  final TerrainFrame data;
  const BrowserTerrain(this.data);
  @override
  State<BrowserTerrain> createState() => _BrowserTerrainState();
}

class _BrowserTerrainState extends State<BrowserTerrain> {
  final turn=TurnGesture();
  final _viewport = GlobalNodeKey<web.HTMLDivElement>();
  // Jaspr reconciles element attributes before animation callbacks. Keep the
  // backing store private so a resize and its first paint are atomic.
  final canvas = web.HTMLCanvasElement()
    ..style.cssText =
        'display:block;width:100%;height:100%;object-fit:contain;'
        'transform-origin:0 0;will-change:transform;';
  final detail = web.HTMLCanvasElement()
    ..style.cssText =
        'position:absolute;top:0;left:0;pointer-events:none;transform-origin:0 0;';
  TerrainPatch? _patch;
  web.ResizeObserver? _resize;
  Object? _shown;
  ({web.Window window, int id})? _request;

  /// The camera the GPU paints for, and the part of its frame in [detail].
  LiveCamera? _live;
  RegionCrop? _crop;
  Pixels? _copy;
  bool _stale = false, _opening = false;
  (double, double)? _size;
  Object? _camera;
  double travel = 0;
  void point(web.Event e,bool click) {
    final view = component.data;
    if (click ? view.pick == null : view.hover == null) return;
    final box = (e.currentTarget as web.Element).getBoundingClientRect();
    final pos = Coordinates(e);
    view.point(click,(pos.clientX-box.left-dx)/scale,
        (pos.clientY-box.top-dy)/scale,box.width,box.height);
  }
  double scale = 1, dx = 0, dy = 0, lastX = 0, lastY = 0;
  int? pointer;
  String get transform => 'translate3d(${dx}px, ${dy}px, 0) scale($scale)';

  /// A popped out view runs on the clock and the pixels of its own window.
  web.Window get _window => _viewport.currentNode?.ownerDocument?.defaultView ?? web.window;

  void _ask() {
    if (_request != null) return;
    final web.Window window = _window;
    _request = (window: window, id: window.requestAnimationFrame(_show.toJS));
  }

  // Only move the composited canvas. Wheel and drag events never invalidate
  // the terrain, allocate a new frame or trigger a Jaspr rebuild.
  void move({bool report = true}) {
    _place(report: report);
    if (component.data.live != null) _ask();
  }

  /// Returns to the zoom from before the view was closed.
  void _reopen(web.HTMLDivElement viewport) {
    if (!_opening) return;
    final web.DOMRect box = viewport.getBoundingClientRect();
    if (box.width <= 0 || box.height <= 0) return;
    _opening = false;
    scale = component.data.lens!.zoom;
    _size = null;
    move();
  }

  void _place({bool report = false}) {
    final view = component.data;
    final node = _viewport.currentNode;
    if (node == null) {
      canvas.style.transform = transform;
      return;
    }
    final box = node.getBoundingClientRect();
    final w = box.width, h = box.height, ratio = _window.devicePixelRatio;
    if (view.lens case final TerrainLens lens? when !_opening && w > 0 && h > 0) {
      if (_size != (w, h)) {
        final (double x, double y) = lens.shift(w, h);
        dx = x;
        dy = y;
        _size = (w, h);
      }
      lens.keep(w, h, scale, dx, dy);
    }
    canvas.style.transform = transform;
    final backing = math.min(w / canvas.width, h / canvas.height);
    canvas.style.setProperty(
      'image-rendering',
      backing * scale * ratio >= 1 ? 'pixelated' : 'auto',
    );
    if (view.viewport == null) {
      detail.style.display = 'none';
      canvas.style.removeProperty('clip-path');
      return;
    }
    if (report) {
      view.zoom(scale);
      view.viewport!(w, h, scale, dx, dy, ratio);
    }
    final crop = _live == null ? _patch?.bounds : _crop;
    if (crop == null || !view.model && !RegionCrop.enabled(scale, ratio)) {
      detail.style.display = 'none';
      canvas.style.removeProperty('clip-path');
      return;
    }
    // The camera can wait for a frame of another size already.
    final (int across, int down) = _live == null ? (_patch!.width, _patch!.height) : (view.widthUnits, view.heightUnits);
    final fit = math.min(w / across, h / down);
    final l = (w - fit * across) / 2 + crop.left * fit;
    final t = (h - fit * down) / 2 + crop.top * fit;
    final r = l + crop.width * fit, b = t + crop.height * fit;
    // Remove the backing pixels under transparent texels in the new patch. The
    // GPU paints one canvas at a time, so the whole of the other one is old.
    canvas.style.setProperty(
      'clip-path',
      _live != null ? 'inset(100%)' : 'polygon(evenodd, 0 0,100% 0,100% 100%,0 100%,0 0, ${l}px ${t}px,${r}px ${t}px,${r}px ${b}px,${l}px ${b}px,${l}px ${t}px)',
    );
    final magnification = fit * scale * crop.width / detail.width;
    detail.style
      ..display = 'block'
      ..setProperty(
        'image-rendering',
        magnification * ratio >= 1 ? 'pixelated' : 'auto',
      )
      ..transform =
          'translate3d(${dx + scale * l}px,${dy + scale * t}px,0) scale($magnification)';
  }

  void wheel(web.Event e) {
    final event = e as web.WheelEvent;
    e.preventDefault();
    if(component.data.walkKey!=null) return;
    final box = (e.currentTarget as web.Element).getBoundingClientRect();
    final point = Coordinates(e);
    final unit = switch (event.deltaMode) {
      1 => 16,
      2 => box.height,
      _ => 1,
    };
    final next = (scale * math.exp(-event.deltaY * unit / 350)).clamp(
      .5,
      component.data.orbit!=null ? 64.0 : component.data.model || component.data.viewport == null ? 12.0 : 64.0,
    );
    final change = next / scale;
    dx += (point.clientX - box.left - dx) * (1 - change);
    dy += (point.clientY - box.top - dy) * (1 - change);
    scale = next;
    if (component.data.viewport == null) component.data.zoom(scale);
    move();
  }

  @override
  void dispose() {
    turn.end();
    _resize?.disconnect();
    if (_request case (:final web.Window window, :final int id)) window.cancelAnimationFrame(id);
    final LiveCamera? live = _live;
    live
      ?..redraw = null
      ..picture = null;
    if (live != null && _filled(live)) {
      live.picture = _read;
      // Reading waits for the GPU. That would hold up the view that opens now.
      Timer(const Duration(milliseconds: 100), () {
        final Pixels last = _read();
        live.picture = () => last;
        _empty();
      });
    } else {
      _empty();
    }
    super.dispose();
  }

  void _empty() => canvas.width = canvas.height = detail.width = detail.height = 0;

  void _show(num _) {
    _request = null;
    final viewport = _viewport.currentNode;
    if (viewport == null) return;
    if (canvas.parentNode != viewport) viewport.appendChild(canvas);
    _reopen(viewport);
    if (_resize == null) {
      // An observer stays silent while the page of its window is idle.
      final JSFunction observer = _window.getProperty<JSFunction>('ResizeObserver'.toJS);
      _resize = observer.callAsConstructor<web.ResizeObserver>(
        ((JSArray<web.ResizeObserverEntry> _, web.ResizeObserver __) => move()).toJS,
      )..observe(viewport);
    }
    final LiveCamera? live = component.data.live;
    if (live != _live) _take(live);
    if (live != null) return _film(live, viewport);
    final source = component.data.source;
    final refreshModel=component.data.model && source!=_shown;
    if (source is PngImage && source != _shown) {
      _shown = source;
      unawaited(_decode(source).then((web.ImageBitmap? image) {
        if (image != null && mounted && component.data.source == source) {
          canvas.width = image.width;
          canvas.height = image.height;
          (canvas.getContext('2d') as web.CanvasRenderingContext2D).drawImage(image, 0, 0);
          move(report: false);
        }
        image?.close();
      }));
    } else if (source is Pixels && source != _shown) {
      _paint(canvas, source);
      _shown = source;
    }
    final patch = component.data.patch;
    if (patch != _patch) {
      _patch = patch;
      if (patch == null) {
        _dropDetail();
      } else {
        if (detail.parentNode != viewport) viewport.appendChild(detail);
        _paint(detail, patch.pixels);
      }
    }
    move(report: refreshModel);
  }

  void _dropDetail() {
    detail.remove();
    detail.width = detail.height = 0;
  }

  void _take(LiveCamera? live) {
    _live
      ?..redraw = null
      ..picture = null;
    _live = live;
    _shown = _patch = _copy = null;
    if (live == null) {
      _crop = null;
      _dropDetail();
      return;
    }
    _stale = true;
    live
      ..redraw = () {
        _stale = true;
        _ask();
      }
      ..picture = _picture;
  }

  /// Paints what the view shows now, unless the canvas has it already.
  void _film(LiveCamera live, web.HTMLDivElement viewport) {
    final TerrainFrame view = component.data;
    final web.DOMRect box = viewport.getBoundingClientRect();
    if (box.width <= 0 || box.height <= 0) return;
    RegionCrop? visible({required bool pad}) => live.walk != null
        ? null
        : RegionCrop.visible(view.widthUnits, view.heightUnits, box.width, box.height, scale, dx, dy,
              _window.devicePixelRatio, pad: pad, modelScale: 1);
    final RegionCrop? seen = visible(pad: false);
    if (!_stale && (seen == null ? _crop == null : _crop?.contains(seen) == true)) return;
    final RegionCrop? crop = live.moving ? seen : visible(pad: true);
    if (crop != null && detail.parentNode != viewport) viewport.appendChild(detail);
    switch ((live.stage as CanvasStage).paint(crop == null ? canvas : detail, live, crop, view.widthUnits, view.heightUnits)) {
      case Painted.later:
        _ask();
      case Painted.missing:
        break;
      case Painted.done:
        _stale = false;
        _crop = crop;
        _copy = null;
        _place();
    }
  }

  /// The whole picture, for a view that opens with the same camera.
  Pixels? _picture() => _filled(_live!) ? _read() : null;

  /// Whether [canvas] shows the whole picture at rest. A zoomed view paints it
  /// for this.
  bool _filled(LiveCamera live) {
    if (live.moving || _stale) return false;
    final TerrainFrame view = component.data;
    return _copy != null || _crop == null ||
        (live.stage as CanvasStage).paint(canvas, live, null, view.widthUnits, view.heightUnits) == Painted.done;
  }

  Pixels _read() {
    if (_copy case final Pixels known?) return known;
    final Pixels image = Pixels(canvas.width, canvas.height);
    final web.ImageData data = (canvas.getContext('2d') as web.CanvasRenderingContext2D)
        .getImageData(0, 0, canvas.width, canvas.height);
    image.rgba.setAll(0, Uint32List.sublistView(data.data.toDart));
    return _copy = image;
  }

  @override
  Component build(BuildContext context) {
    final view = component.data;
    if (_camera != view.camera) {
      _opening = _camera == null && view.lens != null;
      if (!_opening) view.lens?.fit();
      turn.end();
      _camera = view.camera;
      if(view.walkKey!=null || view.focus && _shown==null) {
        final web.FocusOptions options = web.FocusOptions(preventScroll: view.walkKey == null);
        web.window.requestAnimationFrame((double _){_viewport.currentNode?.focus(options);}.toJS);
      }
      dx = dy = 0;
      scale = 1;
      pointer = null;
      move(report: false);
    }
    if (view.live != _live || view.live == null && (view.source != _shown || view.patch != _patch)) _ask();
    return Component.element(
      tag: 'div',
      styles: dom.Styles(
        raw: {
          'position': 'relative',
          'height': '${view.height}px',
          'width': '100%',
          'overflow': 'hidden',
          'border-radius': '${studioRadius}px',
          'cursor': 'grab',
          'touch-action': 'none',
          'user-select': 'none',
        },
      ),
      events: {
        'wheel': wheel,
        if(view.rotate!=null || view.orbit!=null) 'contextmenu':(e)=>e.preventDefault(),
        if(view.walkKey case final key?) ...{
          for(final type in ['keydown','keyup'])
            type:(e){
              final event=e as web.KeyboardEvent;
              if(key(event.key==' ' ? 'SPACE' : event.key.toUpperCase(),type=='keydown')){
                e.preventDefault();
                e.stopPropagation();
              }
            },
          'blur':(_)=>key('BLUR',false),
        } else 'keydown': (e) => _panKey(e,(x,y) {
          dx += x;
          dy += y;
          move();
        }),
        if (view.model || view.still) 'dblclick': (_) {
          scale=1;
          dx=dy=0;
          move();
        },
        'pointerdown': (e) {
          final event = e as web.PointerEvent;
          if(!event.isPrimary) return;
          if(view.walkKey!=null) _viewport.currentNode?.focus();
          if((event.button==2 || event.button==0 && view.walkKey!=null) && (view.rotate!=null || view.orbit!=null)) {
            event.preventDefault();
            (event.currentTarget as web.Element).setPointerCapture(event.pointerId);
            final box=(event.currentTarget as web.Element).getBoundingClientRect();
            final point=Coordinates(event);
            view.grabAt((point.clientX-box.left-dx)/scale,(point.clientY-box.top-dy)/scale,
              box.width,box.height,scale*web.window.devicePixelRatio);
            turn.begin(event.pointerId,Coordinates(event).clientX,(d)=>component.data.rotate?.call(d),
                y:Coordinates(event).clientY,orbit:view.orbit);
            return;
          }
          if(event.button!=0) return;
          pointer = event.pointerId;
          travel = 0;
          (e.currentTarget as web.Element).setPointerCapture(event.pointerId);
          final point = Coordinates(event);
          lastX = point.clientX;
          lastY = point.clientY;
        },
        'pointermove': (e) {
          final event = e as web.PointerEvent;
          if(turn.pointer==event.pointerId) {
            turn.move(event.pointerId,Coordinates(event).clientX,view.rotate,y:Coordinates(event).clientY);
            return;
          }
          if (pointer == null) {
            this.point(e,false);
            return;
          }
          if (pointer != event.pointerId) return;
          final point = Coordinates(event);
          travel += (point.clientX-lastX).abs()+(point.clientY-lastY).abs();
          dx += point.clientX - lastX;
          dy += point.clientY - lastY;
          lastX = point.clientX;
          lastY = point.clientY;
          move();
        },
        'pointerup': (e) {
          turn.release((e as web.PointerEvent).pointerId,view.rotate);
          if (e.pointerId != pointer) return;
          pointer = null;
          if (travel < 4) point(e,true);
        },
        'lostpointercapture': (_) {turn.end();pointer=null;},
        'pointercancel': (_) {turn.end();pointer=null;},
      },
      key: _viewport,
      attributes: {'role': 'img', 'aria-label': view.label, 'tabindex':'0'},
    );
  }
}
