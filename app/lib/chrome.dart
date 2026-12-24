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
  maxLines: wrap ? null : 1,
  softWrap: wrap,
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
}) => _Press(name, onTap, primary: primary, outlined: !quiet && !primary);

class _Press extends StatelessWidget {
  final String name;
  final void Function()? onTap;
  final Widget? child;
  final bool primary, outlined, fill, active, tab;
  final bool flat;
  final double height, padding, size;
  final String? tip;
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
              : hover && !flat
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
}) => _FieldFrame(
  Row(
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
);

final RegExp _count = RegExp(r'([a-z])(\d+D)(?![a-z])'),
    _capitals = RegExp(r'([a-z]|\d(?!D(?![a-z])))([A-Z]+)(?![a-z])'),
    _hump = RegExp(r'([a-zA-Z0-9])([A-Z])(?=[a-z])'),
    _joints = RegExp('[_-]');

/// "Terrain 3D" for terrain3D and "World Y range" for worldYRange.
String words(String key) {
  final String spaced = key
      .replaceAllMapped(_count, (Match m) => '${m[1]} ${m[2]}')
      .replaceAllMapped(_capitals, (Match m) => '${m[1]} ${m[2]}')
      .replaceAllMapped(_hump, (Match m) => '${m[1]} ${m[2]!.toLowerCase()}')
      .replaceAll(_joints, ' ');
  return spaced.isEmpty
      ? spaced
      : '${spaced[0].toUpperCase()}${spaced.substring(1)}';
}

/// What one file of [folder] holds, such as "image map".
String resourceName(String folder) {
  final String name = words(folder.split('/').last).toLowerCase();
  return switch (folder) {
    'entities' => 'entity',
    'loot' => 'loot table',
    'procedural' => 'procedural object',
    _ => folder.startsWith('snippet/') || !name.endsWith('s') ? name : name.substring(0, name.length - 1),
  };
}

String importName(String folder) => folder == 'images' ? 'Import PNG' : 'Import .${extensionFor(folder)}';

String summary(dynamic value) {
  if (value is List) {
    if (value.isEmpty) return 'Empty list';
    if (value.length <= 3 && value.every((e) => e is num || e is String)) {
      return value.join('  ·  ');
    }
    return '${value.length} ${value.length == 1 ? "entry" : "entries"}';
  }
  if (value is Map) {
    if (value['param'] is String) return valueText(value);
    for (final key in [
      'block',
      'name',
      'biome',
      'generator',
      'region',
      'role',
      'piece',
      'type',
      'style',
      'place',
      'palette',
      'id',
      'shape',
    ]) {
      if (value[key] != null) return summary(value[key]);
    }
    if (value['min'] != null && value['max'] != null) {
      return '${value["min"]} to ${value["max"]}';
    }
    return value.isEmpty
        ? 'Defaults'
        : value.keys.take(3).map((k) => words('$k')).join(', ');
  }
  return '$value';
}

final _icons = <String, PngImage>{};

extension _Chrome on _Studio {
  /// See [ScreenPart]. Colors need no input of their own.
  Widget part(Object inputs, Widget Function() build, {Key? key}) => PlatformSlot(
    partSlot,
    ScreenPart((dark, inputs), build),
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
    if (name == 'biomes') {
      return Icon.catalogue(ArcaneIcon.trees, size: size <= 16 ? IconSize.sm : IconSize.md,
          tint: Color(dark ? 0xff82bd83 : 0xff306f40));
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

  Widget fileIcon(String name) => art(switch (name.split('/').skipWhile((String part) => part == 'snippet').firstOrNull) {
    'dimensions' => 'world-3d',
    'regions' => 'regions',
    'biomes' => history != null && index.caveBiomes.contains(name) ? 'caves' : 'biomes',
    'generators' => 'noise',
    'expressions' => 'noise',
    'caves' || 'cave-profile' || 'cave-field-module' => 'caves',
    'objects' => 'objects',
    'procedural' || 'procedural-objects' => 'procedural',
    'images' || 'image-maps' => 'image-maps',
    'blocks' => 'palettes',
    'jigsaw-pieces' || 'jigsaw-pools' || 'structures' => 'objects',
    _ => 'file',
  });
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
  Widget group(String text) => Container(
    height: 28,
    padding: const EdgeInsets.only(left: 8, top: 6),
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
