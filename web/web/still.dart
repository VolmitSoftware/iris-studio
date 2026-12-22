import 'dart:js_interop';

import 'package:iris_studio/still.dart';
import 'package:iris_studio/surface.dart' show studioRadius;
import 'package:jaspr/dom.dart' as dom;
import 'package:jaspr/jaspr.dart';
import 'package:web/web.dart' as web;

import 'app_data.dart';

// Pointer positions have fractions, unlike package:web's mouse coordinates.
extension type _Press(JSObject _) implements JSObject {
  external bool get isPrimary;
  external double get offsetX;
  external double get offsetY;
}

class BrowserStill extends StatefulComponent {
  final Still data;
  const BrowserStill(this.data);
  @override
  State<BrowserStill> createState() => _BrowserStillState();
}

class _BrowserStillState extends State<BrowserStill> {
  // The sharp copy is decoded first, so the picture never goes blank.
  web.HTMLImageElement? _next;
  String? _sharp;

  Still get _data => component.data;

  void _sharpen() {
    if (!_data.region || _next != null || _data.fit(web.window.devicePixelRatio) <= 1) return;
    final String path = appFile('stills/${_data.name}-2x.webp');
    final web.HTMLImageElement picture = _next = web.HTMLImageElement()..src = path;
    picture.onLoad.first.then((_) {
      if (mounted) setState(() => _sharp = path);
    });
  }

  @override
  Component build(BuildContext context) {
    final Still view = _data;
    final double fit = view.fit(web.window.devicePixelRatio);
    final Component image = Component.element(
      tag: 'img',
      key: ValueKey(view.name),
      styles: dom.Styles(raw: <String, String>{
        'display': 'block',
        'width': '100%',
        'height': '100%',
        'pointer-events': 'none',
        if (view.region) ...<String, String>{
          'object-fit': 'contain',
          'image-rendering': fit / (_sharp == null ? 1 : 2) >= 1 ? 'pixelated' : 'auto',
        } else ...<String, String>{
          'object-fit': 'cover',
          'object-position': '${view.count < 2 ? 0 : view.index * 100 / (view.count - 1)}% 0',
        },
      }),
      attributes: <String, String>{
        'src': _sharp ?? appFile('stills/${view.name}.webp'),
        'alt': view.region ? '' : view.label,
        'draggable': 'false',
      },
      events: <String, EventCallback>{
        'load': (_) => _sharpen(),
        'error': (_) => view.failed(),
      },
    );
    if (!view.region) {
      return Component.element(
        tag: 'div',
        styles: dom.Styles(raw: <String, String>{'width': '${view.width}px', 'height': '${view.height}px'}),
        children: <Component>[image],
      );
    }
    return Component.element(
      tag: 'div',
      styles: dom.Styles(raw: <String, String>{
        'height': '${view.height}px',
        'width': '100%',
        'overflow': 'hidden',
        'border-radius': '${studioRadius}px',
        'cursor': 'grab',
        'touch-action': 'none',
        'user-select': 'none',
      }),
      attributes: <String, String>{'role': 'img', 'aria-label': view.label, 'tabindex': '0'},
      events: <String, EventCallback>{
        'focus': (_) => view.focus?.call(true),
        'blur': (_) => view.focus?.call(false),
        'contextmenu': (web.Event event) => event.preventDefault(),
        'pointerdown': (web.Event event) {
          final _Press press = _Press(event);
          if (press.isPrimary) view.pressAt(press.offsetX, press.offsetY);
        },
        'wheel': (web.Event event) {
          event.preventDefault();
          view.pressAt(view.width / 2, view.height / 2);
        },
        'keydown': (web.Event event) {
          final web.KeyboardEvent key = event as web.KeyboardEvent;
          if (key.key != 'Enter' && key.key != ' ' && !key.key.startsWith('Arrow')) return;
          key.preventDefault();
          view.pressAt(view.width / 2, view.height / 2);
        },
      },
      children: <Component>[image],
    );
  }
}
