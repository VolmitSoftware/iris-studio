import 'package:arcane_ui/arcane_ui.dart' as a;
import 'package:flutter/rendering.dart' show RenderObject, RenderSemanticsAnnotations;
import 'package:flutter/semantics.dart' show SemanticsRole;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:iris_studio/choice_box.dart';
import 'package:iris_studio/choices.dart';
import 'package:iris_studio/studio.dart' show hint, searchBox;

Widget nativeChoices(ChoiceBox box, RenderWidget<Widget> render) =>
    _NativeChoices(box, render);

final Map<LogicalKeyboardKey, ChoiceStep> _steps = {
  LogicalKeyboardKey.arrowUp: ChoiceStep.up,
  LogicalKeyboardKey.arrowDown: ChoiceStep.down,
  LogicalKeyboardKey.pageUp: ChoiceStep.pageUp,
  LogicalKeyboardKey.pageDown: ChoiceStep.pageDown,
  LogicalKeyboardKey.home: ChoiceStep.first,
  LogicalKeyboardKey.end: ChoiceStep.last,
};

class _NativeChoices extends StatefulWidget {
  final ChoiceBox box;
  final RenderWidget<Widget> render;
  const _NativeChoices(this.box, this.render);
  @override
  State<_NativeChoices> createState() => _NativeChoicesState();
}

class _NativeChoicesState extends State<_NativeChoices> {
  static _NativeChoicesState? _open;
  final FocusScopeNode _scope = FocusScopeNode(debugLabel: 'Choices');
  // A picker that opens from a choice hands the focus back to the first control.
  final (FocusNode?, String?) _opener = _open?._scope.hasFocus == true
      ? _open!._opener
      : (FocusManager.instance.primaryFocus, _nameOf(FocusManager.instance.primaryFocus));
  late final ScrollController _rows = ScrollController(
    initialScrollOffset: widget.box.center,
  );
  int _hover = -1;

  ChoiceBox get _box => widget.box;
  ChoiceCursor get _cursor => widget.box.cursor;

  /// The name of a control for a screen reader.
  static String? _nameOf(FocusNode? node) {
    RenderObject? box = (node?.context as Element?)?.renderObject;
    for (; box != null; box = box.parent) {
      if (box is RenderSemanticsAnnotations && box.properties.label != null) return box.properties.label;
    }
    return null;
  }

  static FocusNode? _named(String name) => FocusManager.instance.rootScope.descendants
      .where((FocusNode node) => node.canRequestFocus && _nameOf(node) == name)
      .lastOrNull;

  /// A dialog that the picker replaced is built again, so its control is found by name.
  void _giveBack() {
    final (FocusNode? opener, String? name) = _opener;
    if (opener?.context?.mounted == true) {
      opener!.requestFocus();
      return;
    }
    if (name == null) return;
    final bool Function() returns = _box.returns;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!returns()) return;
      (_named(name) ?? _named(name.replaceFirst('Add ', 'Edit ')))?.requestFocus();
    });
  }

  @override
  void initState() {
    super.initState();
    _open = this;
    // Autofocus never takes the focus from a control that has it.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _scope.requestFocus();
    });
  }

  // The focus is still in the picker here. On dispose Flutter has moved it.
  @override
  void deactivate() {
    if (_scope.hasFocus) {
      if (!_box.returns()) {
        _scope.unfocus();
      } else {
        _giveBack();
      }
    }
    super.deactivate();
  }

  @override
  void dispose() {
    if (_open == this) _open = null;
    _scope.dispose();
    _rows.dispose();
    super.dispose();
  }

  void _follow(double top) {
    setState(() => _hover = -1);
    if (_rows.hasClients && top <= _rows.position.maxScrollExtent) {
      _rows.jumpTo(top);
      return;
    }
    // A longer list has to be laid out before it can scroll that far.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _rows.hasClients) _rows.jumpTo(top);
    });
  }

  void _type(String text) {
    _cursor.type(text);
    _follow(text.trim().isEmpty ? _box.center : _box.reveal(0));
  }

  KeyEventResult _key(FocusNode node, KeyEvent event) {
    final HardwareKeyboard keys = HardwareKeyboard.instance;
    if (event is KeyUpEvent ||
        keys.isAltPressed ||
        keys.isMetaPressed ||
        keys.isControlPressed ||
        keys.isShiftPressed ||
        _composing) {
      return KeyEventResult.ignored;
    }
    if (_steps[event.logicalKey] case final ChoiceStep step) {
      _cursor.move(step, _box.page);
      _follow(_box.reveal(_rows.hasClients ? _rows.offset : 0));
      return KeyEventResult.handled;
    }
    if (event.logicalKey != LogicalKeyboardKey.enter &&
            event.logicalKey != LogicalKeyboardKey.numpadEnter ||
        !_typing) {
      return KeyEventResult.ignored;
    }
    if (event is KeyDownEvent) {
      if (_cursor.entered case final String value) {
        FocusManager.instance.addEarlyKeyEventHandler(_held);
        _box.pick(value);
      }
    }
    return KeyEventResult.handled;
  }

  // Repeats of the key that picked would press the control that got the focus.
  static KeyEventResult _held(KeyEvent event) {
    if (event is KeyRepeatEvent) return KeyEventResult.handled;
    FocusManager.instance.removeEarlyKeyEventHandler(_held);
    return KeyEventResult.ignored;
  }

  EditableTextState? get _field => FocusManager.instance.primaryFocus?.context
      ?.findAncestorStateOfType<EditableTextState>();
  bool get _typing => _field != null;
  bool get _composing => _field?.textEditingValue.composing.isValid == true;

  Widget _row(int i) {
    final Choice choice = _cursor.rows[i];
    final a.Color? fill = i == _cursor.active
        ? _box.colors.selected
        : i == _hover
        ? _box.colors.hover
        : null;
    return Semantics(
      container: true,
      excludeSemantics: true,
      selected: _cursor.isSelected(choice),
      label: choice.name,
      value: _cursor.unlisted(choice) ? 'Unknown' : choice.detail,
      onTap: () => _box.pick(choice.key),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hover = i),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => _box.pick(choice.key),
          child: Container(
            alignment: Alignment.centerLeft,
            padding: const EdgeInsets.symmetric(horizontal: 9),
            decoration: BoxDecoration(
              color: fill == null ? null : Color(fill.value),
              borderRadius: BorderRadius.circular(2),
            ),
            child: widget.render(_box.row(i)),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final int count = _cursor.rows.length;
    final a.Widget? footer = _box.footer();
    return FocusScope(
      key: const ValueKey<String>('choices'),
      node: _scope,
      onKeyEvent: _key,
      child: SizedBox(
        height: _box.height,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: ChoiceBox.gap,
          children: [
            widget.render(
              searchBox(ChoiceBox.field, _cursor.term, _type, autofocus: true),
            ),
            SizedBox(
              height: ChoiceBox.lineHeight,
              child: Semantics(
                liveRegion: true,
                child: widget.render(
                  hint(count == 0 ? ChoiceBox.empty : _box.count),
                ),
              ),
            ),
            SizedBox(
              height: _box.listHeight,
              child: MouseRegion(
                onExit: (_) => setState(() => _hover = -1),
                child: Semantics(
                  role: SemanticsRole.list,
                  container: true,
                  explicitChildNodes: true,
                  label: _box.title,
                  child: ListView.builder(
                    controller: _rows,
                    itemExtent: _box.rowHeight,
                    itemCount: count,
                    itemBuilder: (BuildContext context, int i) => _row(i),
                  ),
                ),
              ),
            ),
            if (footer != null) widget.render(footer),
          ],
        ),
      ),
    );
  }
}
