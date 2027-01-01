import 'dart:async';
import 'dart:js_interop';

import 'package:iris_studio/surface.dart' show DragRows;
import 'package:jaspr/dom.dart' show Styles;
import 'package:jaspr/jaspr.dart';
import 'package:web/web.dart' as web;

import 'surface.dart' show Coordinates;

class BrowserDragRows extends StatefulComponent {
  final DragRows rows;
  final Component child;
  const BrowserDragRows(this.rows, this.child);

  @override
  State<BrowserDragRows> createState() => _BrowserDragRowsState();
}

class _BrowserDragRowsState extends State<BrowserDragRows> {
  final GlobalNodeKey<web.HTMLElement> _list = GlobalNodeKey<web.HTMLElement>();
  int? _pointer;
  double _x = 0, _y = 0;
  bool _drags = false, _ended = false;

  /// The list misses what the mouse does outside of it, so the window follows a press.
  static const List<String> _steps = <String>['pointerdown', 'pointermove', 'pointerup', 'pointercancel'];
  late final JSFunction _listener = _follow.toJS;

  @override
  void initState() {
    super.initState();
    for (final String type in _steps) {
      web.window.addEventListener(type, _listener, true.toJS);
    }
    // The browser turns the end of a drag into a click. Only a capturing listener is ahead of the rows.
    final JSFunction swallow = ((web.Event event) {
      if (_ended) event.stopPropagation();
    }).toJS;
    context.binding.addPostFrameCallback(() => _list.currentNode?.addEventListener('click', swallow, true.toJS));
  }

  @override
  void didUpdateComponent(BrowserDragRows old) {
    super.didUpdateComponent(old);
    final String from = old.rows.chosen;
    final web.Element? row = _focused;
    if (component.rows.chosen != from && row?.getAttribute('aria-label') == from) _passFocus(row!);
  }

  /// The button of the row that has the focus, if one has it.
  web.Element? get _focused {
    final web.Element? active = web.document.activeElement;
    if (active == null || !active.matches('button[aria-label^="Select "]')) return null;
    return _list.currentNode?.contains(active) == true ? active : null;
  }

  /// Hands the focus from [row] to the chosen row once the list has changed.
  void _passFocus(web.Element row) {
    final web.FocusOptions options = web.FocusOptions(preventScroll: true, focusVisible: row.matches(':focus-visible'));
    context.binding.addPostFrameCallback(() {
      // A button belongs to a place in the list, so by now it shows another part or is gone.
      final web.Element? active = web.document.activeElement;
      if (active != row && active != web.document.body) return;
      final String name = web.CSS.escape(component.rows.chosen);
      (_list.currentNode?.querySelector('button[aria-label="$name"]') as web.HTMLElement?)?.focus(options);
    });
  }

  @override
  void dispose() {
    for (final String type in _steps) {
      web.window.removeEventListener(type, _listener, true.toJS);
    }
    super.dispose();
  }

  void _down(web.PointerEvent event) {
    // A finger or a second pointer does not take over the press of the first one.
    if (_pointer != null || event.pointerType != 'mouse' || event.button != 0) return;
    // The menus of the rows are in here as well.
    if ((event.target as web.Element?)?.closest('[popover],dialog') != null) return;
    _pointer = event.pointerId;
    _x = Coordinates(event).clientX;
    _y = Coordinates(event).clientY;
  }

  void _follow(web.PointerEvent event) {
    if (event.pointerId != _pointer) return;
    final web.HTMLElement? list = _list.currentNode;
    final bool lifted = event.type == 'pointerup', moved = event.type == 'pointermove' && event.buttons == 1;
    // Another press of the same pointer means that its release was lost.
    if (list == null || !list.isConnected || !lifted && !moved) return _end(dropped: false);
    final double x = Coordinates(event).clientX, y = Coordinates(event).clientY;
    final web.DOMRect box = list.getBoundingClientRect();
    final bool over = x >= box.left && x < box.right;
    if (!_drags) {
      if (lifted) return _end(dropped: false);
      // A press that has left the list starts no drag out there.
      if (!over || y < box.top || y >= box.bottom) return;
      if ((x - _x).abs() + (y - _y).abs() <= DragRows.slack) return;
      if (!component.rows.take(_y - box.top)) {
        _pointer = null;
        return;
      }
      setState(() => _drags = true);
      // Only for the cursor and the hover of other controls. Firefox can lose the capture.
      list.setPointerCapture(event.pointerId);
    }
    // A release counts where it happens, which can be away from the last move.
    component.rows.move(y - box.top, over: over);
    if (lifted) _end(dropped: true);
  }

  void _end({required bool dropped}) {
    _pointer = null;
    if (!_drags) return;
    setState(() => _drags = false);
    _ended = true;
    Timer.run(() => _ended = false);
    // The press gave the focus to the row where the drag began.
    final web.Element? row = _focused;
    if (component.rows.release(dropped: dropped) && row != null) _passFocus(row);
  }

  @override
  Component build(BuildContext context) => Component.element(
    tag: 'div',
    key: _list,
    styles: Styles(raw: <String, String>{
      '-webkit-user-select': 'none',
      'user-select': 'none',
      if (_drags) 'cursor': 'grabbing',
    }),
    events: <String, EventCallback>{'pointerdown': (web.Event event) => _down(event as web.PointerEvent)},
    children: <Component>[component.child],
  );
}
