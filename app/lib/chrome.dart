part of 'studio.dart';

Widget label(
  String value, {
  double size = 13,
  bool bold = false,
  bool muted = false,
  bool mono = false,
  Color? color,
  bool wrap = false,
  bool selectable = false,
  int lines = 1,
}) => Text(
  value,
  style: TextStyle(
    fontSize: size,
    fontWeight: bold ? FontWeight.w600 : FontWeight.normal,
    color: color,
    height: 1.25,
    letterSpacing: 0,
  ),
  family: mono ? FontFamily.mono : FontFamily.sans,
  muted: muted,
  selectable: selectable,
  maxLines: wrap ? null : lines,
  softWrap: wrap || lines > 1,
  overflow: wrap ? null : TextOverflow.ellipsis,
);
Widget heading(String s) => label(s, size: 14, bold: true, wrap: true);
Widget title(String s) => label(s, size: 17, bold: true);
Widget hint(String s) => label(s, muted: true, size: 12, wrap: true);
Widget stack(List<Widget> children, {double gap = 12}) => Column(
  mainAxisSize: MainAxisSize.min,
  crossAxisAlignment: CrossAxisAlignment.stretch,
  spacing: gap,
  children: children,
);
Widget bar(List<Widget> children, {double gap = 6}) => Wrap(
  spacing: gap,
  runSpacing: gap,
  crossAxisAlignment: WrapCrossAlignment.center,
  children: children,
);

/// Tabs in one line, which scrolls when there is no room for all of them.
Widget tabLine(List<Widget> tabs) => SingleChildScrollView(
  scrollDirection: Axis.horizontal,
  child: Row(mainAxisSize: MainAxisSize.min, children: tabs),
);
Widget inset(Widget child, {double x = 12, double y = 8}) => Padding(
  padding: EdgeInsets.symmetric(horizontal: x, vertical: y),
  child: child,
);
Widget action(
  String name,
  void Function()? onTap, {
  bool primary = false,
  bool quiet = false,
}) => _Press(name, onTap, primary: primary, outlined: !quiet && (!primary || onTap == null));

class _Press extends StatelessWidget {
  final String name;
  final void Function()? onTap;
  final Widget? child;
  final bool primary, outlined, fill, active, tab;
  final bool flat;

  /// The color of the row that a flat one fills.
  final Color? back;
  final double height, padding, size;
  final String? tip;

  /// The least height that a click on a control needs. A lower one is drawn in the middle of it.
  static const double _target = 28;
  const _Press(
    this.name,
    this.onTap, {
    this.child,
    this.primary = false,
    this.outlined = false,
    this.active = false,
    this.fill = false,
    this.tab = false,
    this.flat = false,
    this.back,
    this.height = 28,
    this.padding = 9,
    this.size = 13,
    this.tip,
  });
  @override
  Widget build(BuildContext context) {
    final colors = StudioColors(context.isDark);
    final enabled = onTap != null;
    Widget face(bool hover) {
      final contents =
          child ??
          label(
            name,
            size: size,
            muted: !enabled,
            bold: primary || (tab && active),
            color: primary && enabled ? Color(colors.palette.onAccent) : null,
          );
      final box = Container(
        height: height,
        padding: EdgeInsets.symmetric(horizontal: padding),
        decoration: BoxDecoration(
          color: primary && enabled
              ? (hover ? colors.pressed : colors.accent)
              : tab && active
              ? colors.panel
              : active && !tab
              ? (fill ? colors.selected : colors.toggle)
              : flat
              ? back
              : hover
              ? colors.hover
              : null,
          border: outlined ? Border.all(color: colors.border) : null,
          borderRadius: tab ? Radius.none : Radius.xs,
        ),
        child: Row(
          mainAxisSize: fill ? MainAxisSize.max : MainAxisSize.min,
          children: [
            SizedBox(width: 0, height: outlined ? height - 2 : height),
            if (fill)
              Expanded(child: contents)
            else if (child == null)
              Flexible(child: contents)
            else
              contents,
          ],
        ),
      );
      if (height < _target && enabled) {
        return Row(
          mainAxisSize: fill ? MainAxisSize.max : MainAxisSize.min,
          children: <Widget>[
            const SizedBox(width: 0, height: _target),
            if (fill) Expanded(child: box) else box,
          ],
        );
      }
      if (!tab || !active) return box;
      return Stack(
        children: [
          box,
          Positioned(
            left: 0,
            bottom: 0,
            right: 0,
            height: 2,
            child: Container(color: const Color(0xff3574f0)),
          ),
        ],
      );
    }

    Widget control = enabled
        ? Card(
            ariaLabel: name,
            onTap: onTap,
            variant: CardVariant.ghost,
            fillWidth: fill,
            padding: EdgeInsets.zero,
            border: false,
            borderRadius: tab || flat ? 0 : studioRadius,
            feedbackChild: () => face(true),
            child: face(false),
          )
        : face(false);
    if (tip != null) control = Tooltip(message: tip!, child: control);
    return control;
  }
}

/// A button that opens a menu.
class _MenuTool extends StatefulWidget {
  final String name;

  /// The tooltip, which is [name] unless it is set. An empty one never opens.
  final String? tip;
  final IconData icon;
  final List<ArcaneMenuItem> items;
  final double height, padding;
  final bool active;
  const _MenuTool(this.name, this.icon, {required this.items, this.tip, this.height = 28, this.padding = 6, this.active = false});

  @override
  State<_MenuTool> createState() => _MenuToolState();
}

class _MenuToolState extends State<_MenuTool> {
  bool _hover = false, _open = false;

  @override
  Widget build(BuildContext context) {
    final StudioColors colors = StudioColors(context.isDark);
    return OnHover(
      action: (bool hover) {
        if (mounted && hover != _hover) setState(() => _hover = hover);
      },
      child: Tooltip(
        message: widget.tip ?? widget.name,
        child: ArcaneDropdownMenu(
          triggerLabel: widget.name,
          alignment: DropdownAlignment.right,
          onOpenChange: (bool open) {
            if (mounted) setState(() => _open = open);
          },
          trigger: Container(
            height: widget.height,
            padding: EdgeInsets.symmetric(horizontal: widget.padding),
            decoration: BoxDecoration(
              color: _open || widget.active ? colors.toggle : _hover ? colors.hover : null,
              borderRadius: Radius.xs,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                SizedBox(width: 0, height: widget.height),
                widget.icon(size: IconSize.sm),
              ],
            ),
          ),
          items: widget.items,
        ),
      ),
    );
  }
}

/// A row that is drawn anew when the pointer comes and goes.
class _HoverRow extends StatefulWidget {
  final Widget Function(bool hover) row;
  const _HoverRow(this.row, {super.key});

  @override
  State<_HoverRow> createState() => _HoverRowState();
}

class _HoverRowState extends State<_HoverRow> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) => OnHover(
    action: (bool hover) {
      if (mounted && hover != _hover) setState(() => _hover = hover);
    },
    child: widget.row(_hover),
  );
}

Widget tool(
  String name,
  void Function()? fn, {
  bool active = false,
  String? tip,
  IconData? icon,
  double height = 28,
  bool tab = false,
  double? padding,
  double size = 13,
}) => _Press(
  name,
  fn,
  active: active,
  tab: tab,
  size: size,
  tip: tip ?? (icon == null ? null : name),
  height: height,
  padding: padding ?? (icon == null ? 9 : 6),
  child: icon == null ? null : icon(size: IconSize.sm),
);

Widget _switch({
  required String label,
  required bool value,
  required void Function(bool) onChanged,
  bool inline = false,
}) => ToggleSwitch(
  label: inline ? '' : label,
  ariaLabel: label,
  states: const ('True', 'False'),
  size: ComponentSize.sm,
  value: value,
  onChanged: onChanged,
);

Widget scroll(
  Widget child,
  double height, {
  String? id,
  double padding = 0,
  String? name,
}) => ArcaneScrollArea(
  key: id == null ? null : ValueKey(id),
  height: math.max(1, height),
  label: name,
  padding: padding > 0 ? EdgeInsets.all(padding) : null,
  child: child,
);

/// The [fields] of a dialog over its [buttons]. In a low window the fields scroll, and the buttons stay in sight.
Widget form(double height, List<Widget> fields, List<Widget> buttons, {double gap = 12}) => stack(<Widget>[
  ArcaneScrollArea(maxHeight: math.max(1, height - gap - _Press._target), child: stack(fields, gap: gap)),
  bar(buttons),
], gap: gap);

// Give single-line editors the same inset surface in the inspector and
// tool windows. Arcane retains text selection and keyboard navigation.
class _FieldFrame extends StatelessWidget {
  final Widget child;
  final bool focused;
  const _FieldFrame(this.child, {this.focused = false});
  @override
  Widget build(BuildContext context) {
    final colors = StudioColors(context.isDark);
    return Container(
      height: 28,
      padding: const EdgeInsets.symmetric(horizontal: 7),
      alignment: Alignment.centerLeft,
      decoration: BoxDecoration(
        color: colors.editor,
        borderRadius: Radius.xs,
        border: Border.all(color: focused ? colors.link : colors.border),
      ),
      child: SizedBox(width: double.infinity, child: child),
    );
  }
}

Widget searchBox(
  String name,
  String text,
  void Function(String) change, {
  bool autofocus = false,
  void Function(String)? onSubmitted,
  void Function(bool focused)? onFocus,
}) => _FieldFrame(
  SizedBox(
    height: 20,
    child: Row(
      spacing: 6,
      children: [
        ArcaneIcon.search(size: IconSize.sm),
        Expanded(
          child: TextInput(
            key: ValueKey(name),
            placeholder: name,
            name: name,
            autofocus: autofocus,
            value: text,
            type: TextInputType.search,
            size: ComponentSize.sm,
            fullWidth: true,
            borderless: true,
            onChanged: change,
            onSubmitted: onSubmitted,
            onFocus: onFocus == null ? null : () => onFocus(true),
            onBlur: onFocus == null ? null : () => onFocus(false),
          ),
        ),
        if (text.isNotEmpty)
          tool(
            'Clear $name',
            () => change(''),
            icon: ArcaneIcon.x,
            height: 20,
            padding: 2,
          ),
      ],
    ),
  ),
);

String importName(String type) => 'Import ${typeNoun(type)}';

/// [value] in a few words. [named] says how the text at a place inside it is called.
String summary(dynamic value, {String? Function(List<Object> at, String text)? named, List<Object> at = const <Object>[]}) {
  if (value is List) {
    if (value.isEmpty) return 'Empty list';
    if (value.length <= 3 && value.every((e) => e is num || e is String)) {
      return <String>[
        for (int i = 0; i < value.length; i++) summary(value[i], named: named, at: <Object>[...at, i]),
      ].join('  ·  ');
    }
    return '${value.length} ${value.length == 1 ? "entry" : "entries"}';
  }
  if (value is Map) {
    if (value['param'] is String) return valueText(value);
    // A piece of furniture by its spot, and a material by its role.
    if (value case {'at': final String spot, 'blocks': [final Map<dynamic, dynamic> first, ...]}) {
      return '${words(spot)}  ·  ${summary(first, named: named, at: <Object>[...at, 'blocks', 0])}';
    }
    if (value case {'role': final String role, 'block': final String block}) {
      return '$role  ·  ${named?.call(<Object>[...at, 'block'], block) ?? block.replaceFirst('minecraft:', '')}';
    }
    for (final key in [
      'block',
      'name',
      'biome',
      'generator',
      'region',
      'role',
      'type',
      'style',
      'place',
      'palette',
      'id',
      'shape',
      'fixture',
      'form',
    ]) {
      if (value[key] != null) return summary(value[key], named: named, at: <Object>[...at, key]);
    }
    if (value['min'] != null && value['max'] != null) {
      return '${value["min"]} to ${value["max"]}';
    }
    if (value.isEmpty) return 'Defaults';
    if (value.length <= 3 && value.values.every((Object? each) => each is num)) {
      return value.entries.map((MapEntry<dynamic, dynamic> each) => '${settingWords('${each.key}')} ${each.value}').join('  ·  ');
    }
    return value.keys.take(3).map((dynamic key) => '$key'.contains(':') ? '$key'.replaceFirst('minecraft:', '') : settingWords('$key')).join(', ');
  }
  return value is String ? named?.call(at, value) ?? value : '$value';
}

/// What tells those of [blocks] apart that are the same block with other states.
Map<String, String> stateDifferences(Iterable<String> blocks) {
  final Map<String, List<String>> same = <String, List<String>>{};
  for (final String block in blocks) {
    same.putIfAbsent(block.split('[').first, () => <String>[]).add(block);
  }
  final Map<String, String> result = <String, String>{};
  for (final List<String> group in same.values.where((List<String> group) => group.length > 1)) {
    final List<Map<String, String>> states = <Map<String, String>>[for (final String block in group) inlineStates(block)];
    final Set<String> keys = <String>{for (final Map<String, String> state in states) ...state.keys};
    keys.removeWhere((String key) => states.every((Map<String, String> state) => state[key] == states.first[key]));
    for (final (int i, String block) in group.indexed) {
      result[block] = <String>[
        for (final String key in keys)
          if (states[i][key] case final String value) '$key=$value',
      ].join(', ');
    }
  }
  return result;
}

final _icons = <String, PngImage>{};

/// Icons without a drawing.
const Map<String, ArcaneGlyph Function({IconSize size})> _glyphs = <String, ArcaneGlyph Function({IconSize size})>{
  'map': ArcaneIcon.map,
  'region-3d': ArcaneIcon.mountain,
  'biomes': ArcaneIcon.trees,
  'land-biomes': ArcaneIcon.landPlot,
  'noise': ArcaneIcon.squareFunction,
  'tree': ArcaneIcon.treePine,
  'plant': ArcaneIcon.sprout,
  'castle': ArcaneIcon.castle,
  'dungeon': ArcaneIcon.doorOpen,
  'objects': ArcaneIcon.boxes,
  'town': ArcaneIcon.house,
  'structure': ArcaneIcon.building2,
  'part': ArcaneIcon.puzzle,
  'door': ArcaneIcon.doorClosed,
  'creature': ArcaneIcon.pawPrint,
  'spawn': ArcaneIcon.egg,
  'loot': ArcaneIcon.archive,
  'marker': ArcaneIcon.mapPin,
  'shared': ArcaneIcon.slidersHorizontal,
  'block': ArcaneIcon.box,
  'mod': ArcaneIcon.plug,
  'checks': ArcaneIcon.listChecks,
  'speed': ArcaneIcon.gauge,
  'connection': ArcaneIcon.link,
  'changes': ArcaneIcon.gitCompare,
  'monitor': ArcaneIcon.activity,
  'agent': ArcaneIcon.bot,
  'overview': ArcaneIcon.layoutDashboard,
  'history': ArcaneIcon.history,
  'folder': ArcaneIcon.folderSync,
  'export': ArcaneIcon.download,
};

extension _Chrome on _Studio {
  /// See [ScreenPart]. Colors and the seed of the world need no input of their own.
  Widget part(Object inputs, Widget Function() build, {Key? key}) => PlatformSlot(
    partSlot,
    ScreenPart((dark, seed, inputs), build),
    key: key,
    fallback: Builder(builder: (_) => build()),
  );
  // Align both rows and the shared lower border across the split pane.
  Widget filterHeader(Widget heading, Widget filter) => stack([
    Container(
      height: _filterHeight - 1,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      child: stack([
        SizedBox(height: 28, child: heading),
        SizedBox(height: 28, child: filter),
      ], gap: 4),
    ),
    rule(),
  ], gap: 0);
  StudioColors get paint => StudioColors(dark);
  Widget art(String name, {double size = 16}) {
    if (_glyphs[name] case final ArcaneGlyph Function({IconSize size}) glyph) {
      return glyph(size: size <= 16 ? IconSize.sm : IconSize.md);
    }
    final id = '$name${dark ? "_dark" : ""}';
    final data = studioIcons[id];
    if (data == null) return ArcaneIcon.file(size: IconSize.sm);
    return picture(
      _icons.putIfAbsent(id, () => PngImage(base64Decode(data))),
      alt: '',
      width: size,
      height: size,
    );
  }

  Widget rule() => Container(height: 1, color: paint.divider);
  Widget divider() => Container(
    width: 1,
    height: 22,
    margin: const EdgeInsets.symmetric(horizontal: 5),
    color: paint.divider,
  );
  Widget island(Widget child, {bool border = false, double padding = 4}) =>
      Container(
        padding: EdgeInsets.all(padding),
        decoration: BoxDecoration(
          color: paint.panel,
          border: border ? Border.all(color: paint.border) : null,
          borderRadius: Radius.md,
        ),
        child: child,
      );
  /// A box that fills a column, six pixels from everything around it. A pane
  /// divider next to it already leaves five of them.
  Widget boxColumn(Widget child, double height,
          {bool dividerLeft = false, bool dividerRight = false, String? id}) =>
      Padding(
        padding: EdgeInsets.fromLTRB(dividerLeft ? 1 : 6, 6, dividerRight ? 1 : 6, 6),
        child: island(scroll(child, height - 20, id: id)),
      );
  /// A heading in line with the names of rows, or with fields when it is [flush].
  Widget group(String text, {bool flush = false}) => Container(
    height: 28,
    padding: EdgeInsets.only(left: flush ? 0 : 8, top: 6),
    alignment: Alignment.centerLeft,
    child: label(text, size: 13, bold: true),
  );
  Widget rowItem(
    String name,
    void Function()? fn, {
    Widget? leading,
    Widget? trailing,
    String? text,
    bool active = false,
    double indent = 0,
    Color? color,
    String? tip,
    double height = 28,
  }) => _Press(
    name,
    fn,
    active: active,
    fill: true,
    height: height,
    tip: tip,
    padding: 8,
    child: Row(
      spacing: 8,
      children: [
        if (indent != 0) SizedBox(width: indent),
        ?leading,
        Expanded(child: label(text ?? name, color: color)),
        ?trailing,
      ],
    ),
  );
  Widget keycap(String code) => Container(
    height: 17,
    width: code.length > 1 ? 23 : 17,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      borderRadius: Radius.xs,
      border: Border.all(color: paint.border),
    ),
    child: label(code, size: 11, muted: true),
  );
}

const _editorHeader = 38.0;
const _editorRow = _editorHeader + 1;
const _filterHeight = 73.0;
