import 'dart:js_interop';

import 'package:arcane_ui/arcane_ui.dart' show Widget;
import 'package:jaspr/dom.dart' show Styles;
import 'package:jaspr/jaspr.dart';
import 'package:web/web.dart' as web;

const String _settings = '[data-settings]';

Component browserSettings(Widget child, Component Function(Widget) render) =>
    Component.element(
      tag: 'div',
      attributes: const <String, String>{'data-settings': ''},
      styles: const Styles(raw: <String, String>{'display': 'contents'}),
      children: <Component>[render(child)],
    );

/// Tells which keys belong to the control that has the focus.
class KeyFocus {
  /// The settings pressed or focused last. Safari does not focus buttons.
  web.Element? _region;

  KeyFocus() {
    final JSFunction follow = ((web.Event event) {
      _region = (event.target as web.Element?)?.closest(_settings);
    }).toJS;
    web.document
      ..addEventListener('pointerdown', follow, true.toJS)
      ..addEventListener('focusin', follow, true.toJS);
  }

  /// Checkboxes and sliders cannot undo or search on their own.
  static bool _isField(web.Element element) => switch (element.tagName) {
    'TEXTAREA' => true,
    'INPUT' => !const <String>{'checkbox', 'radio', 'range', 'button', 'color', 'file'}
        .contains((element as web.HTMLInputElement).type),
    _ => false,
  };

  /// [steps] is true while up and down in a field move through a list.
  bool keeps(String key, bool command, {required bool steps}) {
    if (key == 'ESCAPE') return false;
    final web.Element? active = web.document.activeElement;
    final bool vertical = key == 'ARROWUP' || key == 'ARROWDOWN';
    if (vertical && steps) return false;
    if (active != null && _isField(active)) return true;
    if (command) return false;
    if (const <String>{'INPUT', 'SELECT'}.contains(active?.tagName)) return true;
    if (key.startsWith('ARROW')) return active?.closest('[role=list]') != null;
    return _region?.isConnected ?? false;
  }
}
