part of 'studio.dart';

const double _thingRow = 44, _thingPicture = 36;

/// What a list of things remembers: the kinds that were opened or closed, and how far it is
/// scrolled.
class _ThingList {
  String selected = '';
  final Map<PackKind, bool> open = <PackKind, bool>{};
  double top = 0;

  /// Counts what changes the rows without changing the things.
  int changes = 0;
}

extension _Things on _Studio {
  _ThingList things(String id) => thingLists[id] ??= _ThingList();

  /// The [files] by kind, each kind in the order of the names.
  Map<PackKind, List<String>> sortedThings(Iterable<String> files) {
    final Set<String> wanted = files.toSet();
    return <PackKind, List<String>>{
      for (final PackKind kind in PackKind.values)
        if (index.names.sorted(kind).where(wanted.contains).toList() case final List<String> list when list.isNotEmpty) kind: list,
    };
  }

  /// A list of pictures and names under their kinds. Only the rows in sight are drawn.
  Widget thingList(
    String id,
    Map<PackKind, List<String>> found,
    String selected,
    void Function(String file) open,
    double h,
  ) {
    final _ThingList list = things(id);
    final int count = found.values.fold(0, (int n, List<String> files) => n + files.length);
    final PackKind? home = pack.files.containsKey(selected) ? nameOf(selected).kind : null;
    bool isOpen(PackKind kind) => list.open[kind] ??
        (count <= 40 || found[kind]!.length <= 3 || kind == home);
    final List<ThingRow> rows = thingRows(found, isOpen);
    if (list.selected != selected) {
      list.selected = selected;
      final int at = rows.indexWhere((ThingRow row) => row.file == selected);
      final double top = at * _thingRow;
      if (at >= 0 && (top < list.top || top + _thingRow > list.top + h)) {
        list
          ..top = math.max(0, top - (h - _thingRow) / 2)
          ..changes += 1;
      }
    }
    return ListView.builder(
      key: ValueKey<String>('things-$id'),
      height: h,
      itemCount: rows.length,
      itemExtent: _thingRow,
      scrollTop: list.top,
      onScroll: (double top) => list.top = top,
      itemBuilder: (_, int i) {
        final ThingRow row = rows[i];
        return switch (row.file) {
          final String file => thingRow(file, file == selected, () => open(file)),
          null => _kindRow(list, row),
        };
      },
    );
  }

  Widget _kindRow(_ThingList list, ThingRow row) => _Press(
    row.kind.title,
    () => setState(() {
      list
        ..open[row.kind] = !row.open
        ..changes += 1;
    }),
    fill: true,
    height: _thingRow,
    padding: 8,
    child: Row(spacing: 6, children: <Widget>[
      (row.open ? ArcaneIcon.chevronDown : ArcaneIcon.chevronRight)(size: IconSize.xs),
      Expanded(child: label(row.kind.title, bold: true)),
      label('${row.count}', size: 11, muted: true),
    ]),
  );

  Widget thingRow(String file, bool active, void Function() open) => part((index.names, file, active), () {
    final PackName name = nameOf(file);
    return _Press(
      name.full,
      open,
      fill: true,
      active: active,
      height: _thingRow,
      padding: 8,
      child: Row(spacing: 8, children: <Widget>[
        filePicture(file, _thingPicture),
        Expanded(
          child: name.suffix.isEmpty
              ? label(name.title)
              : stack(<Widget>[label(name.title), label(name.suffix, size: 11, muted: true)], gap: 1),
        ),
      ]),
    );
  });
}
