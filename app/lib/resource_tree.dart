part of 'studio.dart';

typedef _TreeRow = ({String path, int level, bool folder});

extension _ResourceTree on _Studio {
  Widget browser(double w, double h) {
    final String query = browserQuery.toLowerCase().trim();
    final FileTree tree = index.tree;
    return stack(<Widget>[
      part(browserQuery, () => Container(
        color: paint.panel,
        height: 44,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        child: Row(spacing: 3, children: <Widget>[
          Expanded(child: searchBox(
            'Search pack',
            browserQuery,
            (String text) => setState(() => browserQuery = text),
          )),
          tool('Collapse folders', () => setState(() => folders = const <String>{}),
              icon: ArcaneIcon.chevronsUp, padding: 5),
          tool('New resource', () => newResource(), icon: ArcaneIcon.plus, padding: 5),
        ]),
      )),
      rule(),
      part((tree, folders, query, path, w, h), () {
        final List<_TreeRow> rows = _treeRows(tree, query);
        if (rows.isEmpty) return inset(hint('No files match this path.'));
        return ListView.builder(
          key: _treeTop.keyFor(query),
          onScroll: _treeTop.scrolled,
          height: math.max(1, h - 45),
          itemExtent: 30,
          itemCount: rows.length,
          itemBuilder: (_, int i) => _treeRow(tree, rows[i], w * .44, query.isNotEmpty),
        );
      }),
    ], gap: 0);
  }

  List<_TreeRow> _treeRows(FileTree tree, String query) {
    if (query.isNotEmpty) {
      return <_TreeRow>[
        for (final String path in tree.matching(query)) (path: path, level: 0, folder: false),
      ];
    }
    final List<_TreeRow> rows = <_TreeRow>[];
    void visit(String folder, int level) {
      for (final String entry in tree.children[folder] ?? const <String>[]) {
        final bool branch = tree.children.containsKey(entry);
        rows.add((path: entry, level: level, folder: branch));
        if (branch && folders.contains(entry)) visit(entry, level + 1);
      }
    }

    visit('', 0);
    return rows;
  }

  Widget _treeRow(FileTree tree, _TreeRow row, double most, bool found) {
    final String file = row.path;
    final double indent = math.min(row.level * 10.0, most);
    final bool open = row.folder && folders.contains(file);
    final bool active = !row.folder && path == file;
    final int? count = row.folder ? tree.children[file]!.length : null;
    final bool cave = index.caveBiomes.contains(file);
    return part((file, indent, open, active, count, found, cave), () => inset(rowItem(
      file,
      row.folder
          ? () => setState(() => folders = folders.contains(file)
              ? folders.difference(<String>{file})
              : <String>{...folders, file})
          : () => openResource(file),
      leading: row.folder
          ? (open ? ArcaneIcon.folderOpen : ArcaneIcon.folderClosed)(size: IconSize.sm)
          : fileIcon(file),
      text: found ? file : file.split('/').last,
      indent: indent,
      tip: file,
      active: active,
      trailing: count == null ? null : label('$count', size: 11, muted: true),
    ), x: 6, y: 1));
  }
}
