import 'dart:js_interop';
import 'dart:math' as math;

import 'package:arcane_ui/arcane_ui.dart'
    show ArcaneIcon, Color, IconSize, Widget;
import 'package:iris_studio/choice_box.dart';
import 'package:iris_studio/choices.dart';
import 'package:iris_studio/studio.dart' show tool;
import 'package:jaspr/client.dart';
import 'package:jaspr/dom.dart' as dom;
import 'package:web/web.dart' as web;

/// The control pressed last outside a picker. Safari does not focus buttons,
/// so the active element cannot tell what opened the picker.
web.Element? _pressed;

/// Set while the Enter key that picked a value is still down. Its repeats
/// would press the control that got the focus back.
bool _held = false;

/// The adapter for [choiceSlot]. Call it once per page.
Component Function(ChoiceBox, RenderWidget<Component>) browserChoices() {
  web.document.addEventListener(
    'click',
    ((web.Event event) {
      final web.Element? control = (event.target as web.Element?)?.closest(
        'button,[role=button]',
      );
      if (control != null && control.closest('[data-choices]') == null) {
        _pressed = control;
      }
    }).toJS,
    true.toJS,
  );
  web.document.addEventListener(
    'keydown',
    ((web.KeyboardEvent key) {
      if (!key.repeat) {
        _held = false;
      } else if (_held) {
        key
          ..preventDefault()
          ..stopPropagation();
      }
    }).toJS,
    true.toJS,
  );
  return (ChoiceBox box, RenderWidget<Component> render) =>
      _BrowserChoices(box, render);
}

String _css(Color color) {
  final int value = color.value;
  return '#${(value & 0xffffff).toRadixString(16).padLeft(6, '0')}';
}

const String _rules = '''
[data-choices] input::placeholder {color:var(--choice-muted);opacity:1}
[data-choices] [role=option] {position:absolute;left:0;right:0;padding:0 9px;display:grid;align-items:center;border-radius:2px;cursor:pointer;user-select:none}
[data-choices] [role=option][data-active] {background:var(--choice-active)}
@media (hover:hover) {[data-choices] [role=option]:hover:not([data-active]) {background:var(--choice-hover)}}
@media (forced-colors:active) {[data-choices] [data-active] {outline:2px solid Highlight;outline-offset:-2px}}
''';

const Map<String, ChoiceStep> _steps = {
  'ArrowUp': ChoiceStep.up,
  'ArrowDown': ChoiceStep.down,
  'PageUp': ChoiceStep.pageUp,
  'PageDown': ChoiceStep.pageDown,
  'Home': ChoiceStep.first,
  'End': ChoiceStep.last,
};

class _BrowserChoices extends StatefulComponent {
  final ChoiceBox box;
  final RenderWidget<Component> render;
  const _BrowserChoices(this.box, this.render);
  @override
  State<_BrowserChoices> createState() => _BrowserChoicesState();
}

class _BrowserChoicesState extends State<_BrowserChoices> {
  static const String _list = 'choice-list';
  final GlobalNodeKey<web.HTMLInputElement> _field =
      GlobalNodeKey<web.HTMLInputElement>();
  final GlobalNodeKey<web.HTMLDivElement> _rows =
      GlobalNodeKey<web.HTMLDivElement>();
  final web.Element? _opener = _pressed;
  final String? _openerName = _pressed?.getAttribute('aria-label');
  late double _top = component.box.center;

  ChoiceBox get _box => component.box;
  ChoiceCursor get _cursor => component.box.cursor;

  @override
  void initState() {
    super.initState();
    context.binding.addPostFrameCallback(() {
      final web.HTMLInputElement? field = _field.currentNode;
      if (!mounted || field == null) return;
      // Focus alone would raise a touch keyboard over the list.
      if (web.window.matchMedia('(pointer: coarse)').matches) {
        field.inputMode = 'none';
      }
      field.focus(web.FocusOptions(preventScroll: true));
      _rows.currentNode?.scrollTop = _top;
    });
  }

  @override
  void dispose() {
    final web.Element? opener = _opener;
    final String? name = _openerName;
    final bool Function() returns = _box.returns;
    web.window.requestAnimationFrame(
      ((num _) {
        final web.Element? active = web.document.activeElement;
        if (active != null && active != web.document.body || !returns()) return;
        final web.Element? target = opener?.isConnected == true
            ? opener
            : name == null
            ? null
            : _named(name) ?? _named(name.replaceFirst('Add ', 'Edit '));
        (target as web.HTMLElement?)?.focus(
          web.FocusOptions(preventScroll: true),
        );
      }).toJS,
    );
    super.dispose();
  }

  static web.Element? _named(String name) {
    final web.NodeList found = web.document.querySelectorAll(
      'button[aria-label="${web.CSS.escape(name)}"]',
    );
    return found.length == 0
        ? null
        : found.item(found.length - 1) as web.Element?;
  }

  void _follow(double top) {
    setState(() => _top = top);
    context.binding.addPostFrameCallback(() {
      final web.HTMLDivElement? rows = _rows.currentNode;
      if (mounted && rows != null) rows.scrollTop = top;
    });
  }

  void _type(String text) {
    _cursor.type(text);
    _follow(text.trim().isEmpty ? _box.center : _box.reveal(0));
  }

  void _clear() {
    _field.currentNode
      ?..value = ''
      ..focus();
    _type('');
  }

  void _key(web.Event event) {
    final web.KeyboardEvent key = event as web.KeyboardEvent;
    if (key.isComposing || key.altKey || key.ctrlKey || key.metaKey) return;
    final ChoiceStep? step = key.shiftKey ? null : _steps[key.key];
    if (step == null && key.key != 'Enter') return;
    key
      ..preventDefault()
      ..stopPropagation();
    if (step != null) {
      _cursor.move(step, _box.page);
      _follow(_box.reveal(_top));
    } else if (!key.repeat) {
      if (_cursor.entered case final String value) {
        _held = true;
        _box.pick(value);
      }
    }
  }

  Component _row(int i) {
    final Choice choice = _cursor.rows[i];
    final String detail = [
      if (_cursor.unlisted(choice)) 'Unknown',
      if (choice.detail.isNotEmpty) choice.detail,
    ].join(', ');
    return Component.element(
      tag: 'div',
      key: ValueKey<int>(i),
      id: '$_list-$i',
      attributes: {
        'role': 'option',
        'aria-label': choice.key.isEmpty ? 'Empty string' : choice.key,
        if (detail.isNotEmpty) 'aria-description': detail,
        'aria-selected': '${_cursor.isSelected(choice)}',
        'aria-setsize': '${_cursor.rows.length}',
        'aria-posinset': '${i + 1}',
        if (i == _cursor.active) 'data-active': '',
      },
      styles: dom.Styles(
        raw: {
          'top': '${i * _box.rowHeight}px',
          'height': '${_box.rowHeight}px',
        },
      ),
      events: {'click': (_) => _box.pick(choice.key)},
      children: [component.render(_box.row(i))],
    );
  }

  @override
  Component build(BuildContext context) {
    final int count = _cursor.rows.length;
    final double most = math.max(0, count * _box.rowHeight - _box.listHeight);
    if (_top > most) _top = most;
    final (int first, int end) = _box.window(_top);
    final int active = _cursor.active;
    final Widget? footer = _box.footer();
    return Component.element(
      tag: 'div',
      attributes: {'data-choices': ''},
      styles: dom.Styles(
        raw: {
          'display': 'flex',
          'flex-direction': 'column',
          'gap': '${ChoiceBox.gap}px',
          'height': '${_box.height}px',
          '--choice-active': _css(_box.colors.selected),
          '--choice-hover': _css(_box.colors.hover),
          '--choice-muted': _css(_box.colors.muted),
        },
      ),
      children: [
        Component.element(tag: 'style', children: [Component.text(_rules)]),
        Component.element(
          tag: 'div',
          styles: dom.Styles(
            raw: {
              'display': 'flex',
              'align-items': 'center',
              'gap': '6px',
              'flex': 'none',
              'height': '${ChoiceBox.fieldHeight}px',
              'padding': '0 7px',
              'border': '1px solid ${_css(_box.colors.border)}',
              'border-radius': '2px',
              'background': _css(_box.colors.editor),
            },
          ),
          children: [
            component.render(ArcaneIcon.search(size: IconSize.sm)),
            Component.element(
              tag: 'input',
              key: _field,
              attributes: {
                'type': 'search',
                'name': ChoiceBox.field,
                'placeholder': ChoiceBox.field,
                'autocomplete': 'off',
                'autocapitalize': 'off',
                'spellcheck': 'false',
                'role': 'combobox',
                'aria-label': _box.title,
                'aria-expanded': 'true',
                'aria-haspopup': 'listbox',
                'aria-autocomplete': 'list',
                'aria-controls': _list,
                if (active >= 0) 'aria-activedescendant': '$_list-$active',
              },
              styles: dom.Styles(
                raw: {
                  'flex': '1',
                  'min-width': '0',
                  'padding': '0',
                  'border': 'none',
                  'background': 'transparent',
                  'color': _css(_box.colors.ink),
                  'font-size': '13px',
                },
              ),
              events: {
                'input': (web.Event event) =>
                    _type((event.target as web.HTMLInputElement).value),
                'keydown': _key,
                'pointerdown': (_) => _field.currentNode?.inputMode = 'search',
              },
            ),
            if (_cursor.term.isNotEmpty)
              component.render(
                tool(
                  'Clear ${ChoiceBox.field}',
                  _clear,
                  icon: ArcaneIcon.x,
                  height: 20,
                  padding: 2,
                ),
              ),
          ],
        ),
        Component.element(
          tag: 'div',
          attributes: {'role': 'status'},
          styles: dom.Styles(
            raw: {
              'flex': 'none',
              'height': '${ChoiceBox.lineHeight}px',
              'color': _css(_box.colors.muted),
              'font-size': '11px',
              'line-height': '${ChoiceBox.lineHeight}px',
            },
          ),
          children: [Component.text(count == 0 ? ChoiceBox.empty : _box.count)],
        ),
        Component.element(
          tag: 'div',
          key: _rows,
          id: _list,
          attributes: {
            'role': 'listbox',
            'aria-label': _box.title,
            'tabindex': '-1',
          },
          styles: dom.Styles(
            raw: {
              'position': 'relative',
              'flex': 'none',
              'height': '${_box.listHeight}px',
              'overflow-y': 'auto',
              'overscroll-behavior': 'contain',
            },
          ),
          events: {
            // The field keeps the focus and with it the keyboard.
            'mousedown': (web.Event event) => event.preventDefault(),
            'scroll': (web.Event event) {
              // A scroll event can still arrive after the list is gone.
              if (!mounted) return;
              final double top = (event.target as web.Element).scrollTop;
              if (_box.window(top) == _box.window(_top)) {
                _top = top;
              } else {
                setState(() => _top = top);
              }
            },
          },
          children: [
            Component.element(
              tag: 'div',
              attributes: {'role': 'presentation'},
              styles: dom.Styles(
                raw: {'height': '${count * _box.rowHeight}px'},
              ),
            ),
            if (active >= 0 && active < first) _row(active),
            for (int i = first; i < end; i++) _row(i),
            if (active >= end) _row(active),
          ],
        ),
        if (footer != null) component.render(footer),
      ],
    );
  }
}
