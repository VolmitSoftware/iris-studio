import 'dart:js_interop';

import 'package:web/web.dart' as web;

import 'surface.dart' show Coordinates;

/// Tooltips open when the pointer enters a control. A browser also reports
/// that when the page changes under a pointer that rests, so the event waits
/// until the pointer moves.
void holdTooltips() {
  final Set<web.Element> waiting = <web.Element>{};
  bool passing = false;
  double x = -1, y = -1;
  web.window.addEventListener(
    'pointerenter',
    ((web.PointerEvent event) {
      if (passing || event.pointerType != 'mouse') return;
      final web.EventTarget? target = event.target;
      if (target == null || !target.isA<web.Element>()) return;
      event.stopImmediatePropagation();
      waiting.add(target as web.Element);
    }).toJS,
    true.toJS,
  );
  web.window.addEventListener(
    'pointermove',
    ((web.PointerEvent event) {
      final Coordinates at = Coordinates(event);
      if (event.pointerType != 'mouse' || at.clientX == x && at.clientY == y) return;
      x = at.clientX;
      y = at.clientY;
      if (waiting.isEmpty) return;
      final List<web.Element> entered = waiting.toList();
      waiting.clear();
      passing = true;
      for (final web.Element element in entered) {
        if (!element.isConnected || !element.matches(':hover')) continue;
        element.dispatchEvent(
          web.PointerEvent(
            'pointerenter',
            web.PointerEventInit(
              pointerId: event.pointerId,
              pointerType: event.pointerType,
            ),
          ),
        );
      }
      passing = false;
    }).toJS,
    true.toJS,
  );
}
