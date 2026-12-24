part of 'studio.dart';

typedef _TreeRow = ({String path, int level, bool folder});
typedef _GroupedRow = ({String title, FileGroup? group, String? file});

/// The grouped files of a tool: the groups someone opened or closed, and what is in sight.
class _FileGroups {
  final Map<String, bool> open = <String, bool>{}, found = <String, bool>{};
  int changes = 0;
  double top = 0;
  String file = '';
}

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

  /// The [files] of a tool in their groups, under a heading for each type.
  Widget groupedFiles(List<String> files, double h) {
    const double extent = 28;
    final _FileGroups state = fileGrouping;
    final Map<String, List<FileGroup>> types = <String, List<FileGroup>>{
      for (final String type in _toolTypes[view]!)
        type: fileGroups(files.where((String file) => Schemas.forPath(file) == type)),
    }..removeWhere((_, List<FileGroup> groups) => groups.isEmpty);
    final int most = types.values.fold(types.length + files.length, (int n, List<FileGroup> groups) => n + groups.length);
    final bool all = query.isNotEmpty || most * extent <= h;
    if (state.file != path) state.open[groupFolder(path)] = true;
    final List<_GroupedRow> rows = <_GroupedRow>[];
    int branch = 0, at = -1;
    for (final MapEntry<String, List<FileGroup>> type in types.entries) {
      rows.add((title: '${words(resourceName(type.key))}s', group: null, file: null));
      for (final FileGroup group in type.value) {
        final int start = rows.length;
        if (group.name.isNotEmpty) rows.add((title: '', group: group, file: null));
        if (group.name.isNotEmpty && !_isOpen(group, all)) continue;
        for (final String file in group.files) {
          if (file == path) (branch, at) = (start, rows.length);
          rows.add((title: '', group: group, file: file));
        }
      }
    }
    if (query.isEmpty && state.file != path) {
      state.file = path;
      if (at >= 0) state.top = revealRows(state.top, height: h, extent: extent, branch: branch, from: at, to: at);
    }
    return ListView.builder(
      key: ValueKey<String>('groups-$query'),
      height: h,
      itemCount: rows.length,
      itemExtent: extent,
      scrollTop: query.isEmpty ? state.top : 0,
      onScroll: (double top) {
        if (query.isEmpty) state.top = top;
      },
      itemBuilder: (_, int i) => switch (rows[i]) {
        (title: _, group: final FileGroup group, file: final String file) => _groupedFile(group, file),
        (title: _, group: final FileGroup group, file: null) => _groupRow(group, _isOpen(group, all)),
        (title: final String title, group: _, file: _) => group(title),
      },
    );
  }

  Map<String, bool> get _groupsOpen => query.isEmpty ? fileGrouping.open : fileGrouping.found;

  bool _isOpen(FileGroup group, bool all) => _groupsOpen[group.folder] ?? all;

  Widget _groupRow(FileGroup group, bool open) => part((group.folder, group.files.length, open), () => inset(rowItem(
    group.folder,
    () => setState(() {
      _groupsOpen[group.folder] = !open;
      fileGrouping.changes++;
    }),
    text: group.title,
    leading: (open ? ArcaneIcon.folderOpen : ArcaneIcon.folderClosed)(size: IconSize.sm),
    tip: group.folder,
    trailing: label('${group.files.length}', size: 11, muted: true),
  ), x: 6, y: 0));

  Widget _groupedFile(FileGroup group, String file) => part((file, path == file), () => inset(rowItem(
    file,
    () => _pickToolFile(file),
    active: path == file,
    text: group.short(file),
    leading: fileIcon(file),
    indent: group.name.isEmpty ? 0 : 10,
    tip: file,
  ), x: 6, y: 0));
}
