part of 'studio.dart';

/// The page of a list that has no wall of its own: all things of one kind beside each other.
extension _KindPage on _Studio {
  static const double _least = 230, _cell = 56, _picture = 44, _pad = 8, _scrollbar = 12;

  void showKind(PackKind kind) {
    leaveScreen();
    setState(() {
      tab = 'List';
      listKind = kind;
      mobileMenu = false;
      message = '';
    });
  }

  Widget kindPage(double w, double h) {
    final PackKind kind = listKind;
    final List<String> files = (tree.open == kind ? _listed(kind) : index.names.sorted(kind)) ?? const <String>[];
    final double body = math.max(1, h - _editorRow), room = w - 2 * _pad - _scrollbar;
    final int columns = math.max(1, room ~/ _least);
    return stack(<Widget>[
      viewHeader(<Widget>[
        art(kind.icon),
        label(kind.title, bold: true),
        label('${files.length}', size: 12, muted: true),
      ]),
      rule(),
      if (files.isEmpty)
        emptyKind(kind, body)
      else
        ListView.builder(
          key: ValueKey<PackKind>(kind),
          height: body,
          itemExtent: _cell,
          itemCount: (files.length / columns).ceil(),
          itemBuilder: (_, int row) {
            final List<String> shown = files.skip(row * columns).take(columns).toList();
            return part((index, widget.atlas, kind, columns, room, shown.join('\n')), () => inset(
              Row(spacing: 4, children: <Widget>[
                for (int i = 0; i < columns; i++)
                  Expanded(child: i < shown.length ? _kindCell(kind, shown[i]) : const SizedBox.shrink()),
              ]),
              x: _pad,
              y: 2,
            ));
          },
        ),
    ], gap: 0);
  }

  /// A list without anything in it, and the way to the first thing.
  Widget emptyKind(PackKind kind, double h) => SizedBox(
    height: h,
    child: Center(
      child: typesOf(kind).isEmpty
          ? hint('This pack has no ${kind.title.toLowerCase()}.')
          : action('New ${kind.noun}', () => newResource(kind: kind)),
    ),
  );

  Widget _kindCell(PackKind kind, String file) {
    final PackName name = nameOf(file);
    final int uses = index.usedBy[file]?.length ?? 0;
    return ArcaneContextMenu(
      trigger: _Press(
        'Open ${name.full}',
        () => openFile(file),
        fill: true,
        height: _cell - 4,
        padding: 4,
        child: Row(spacing: 10, children: <Widget>[
          filePicture(file, _picture),
          Expanded(
            child: stack(<Widget>[
              nameLabel(file),
              label(
                <String>[if (kind == PackKind.shared || kind == PackKind.images) typeTitle(name.type), counted(uses, 'use')].join('  ·  '),
                size: 11,
                muted: true,
              ),
            ], gap: 1),
          ),
        ]),
      ),
      items: fileMenu(file),
    );
  }
}
