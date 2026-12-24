part of 'studio.dart';

typedef _Location = ({
  List<dynamic> trail,
  String pane,
  String filter,
  String selected,
});

typedef _Visit = ({
  String tab,
  String view,
  String file,
  String pane,
  String trail,
  String filter,
  String selected,
});

/// Navigation is independent of the pack's undo journal. Keep the last
/// selection for each visit without adding a stop per typed character.
class _Visits {
  final entries = <_Visit>[];
  int cursor = -1;
  void clear() {
    entries.clear();
    cursor = -1;
  }

  void record(_Studio app) {
    final resource = app.tab == 'Resources';
    final tool = app.tab == 'Tool';
    final next = (
      tab: app.tab,
      view: tool || app.tab == 'Maps' ? app.view : '',
      file: resource || tool ? app.path : '',
      pane: resource ? app.pane : '',
      trail: resource ? jsonEncode(app.crumbs) : '',
      filter: resource ? app.filter : '',
      selected: resource ? app.selectedKey : '',
    );
    if (cursor >= 0) {
      final old = entries[cursor];
      if (old.tab == next.tab &&
          old.view == next.view &&
          old.file == next.file &&
          old.pane == next.pane &&
          old.trail == next.trail) {
        entries[cursor] = next;
        return;
      }
    }
    entries.length = cursor + 1;
    entries.add(next);
    if (entries.length > 200) entries.removeAt(0);
    cursor = entries.length - 1;
  }

  bool move(_Studio app, int step) {
    if (app.history == null ||
        app.busy ||
        app.dialog != null ||
        app.drawer.isNotEmpty ||
        app.choose != null ||
        app.draft != null) {
      return false;
    }
    for (int i = cursor + step; i >= 0 && i < entries.length; i += step) {
      final next = entries[i];
      if (next.file.isNotEmpty && !app.pack.files.containsKey(next.file)) {
        continue;
      }
      cursor = i;
      if (next.tab == 'Resources') {
        app.openResource(
          next.file,
          trail: jsonDecode(next.trail),
          section: next.pane,
          remember: false,
        );
        app.setState(() {
          app.filter = next.filter;
          app.selectedKey = next.selected;
          app.revealBranch = true;
        });
      } else if (next.tab == 'Maps' || next.tab == 'Tool') {
        app.showView(next.view);
        if (next.tab == 'Tool' && app.toolFiles.contains(next.file)) {
          app.selectToolFile(next.file);
        }
      } else if (next.tab == 'References') {
        app.showView('Pack references');
      } else {
        app.navigate(next.tab);
      }
      return true;
    }
    return false;
  }
}

class _SearchResult {
  final String _title, _detail;
  final SettingHit? setting;
  String get title => setting?.label ?? _title;
  String get detail {
    final value = setting?.value;
    if (value == null || value.isEmpty) return _detail;
    final short = value.length > 160 ? '${value.substring(0, 160)}…' : value;
    return '$_detail   ·   $short';
  }

  final Widget Function() icon;
  final void Function() open;
  const _SearchResult(
    this._title,
    this._detail,
    this.icon,
    this.open, {
    this.setting,
  });
}

/// Results in the order of their score. Most are never looked at, so each is
/// made when its row is shown.
class _SearchResults {
  final List<(int, _SearchResult Function(int))> _parts =
      <(int, _SearchResult Function(int))>[];
  int length = 0;

  void add(int count, _SearchResult Function(int) build) {
    if (count == 0) return;
    _parts.add((count, build));
    length += count;
  }

  _SearchResult operator [](int index) {
    int at = index;
    for (final (int count, _SearchResult Function(int) build) in _parts) {
      if (at < count) return build(at);
      at -= count;
    }
    throw RangeError.index(index, this, 'index', null, length);
  }
}

class _FileTab extends StatefulWidget {
  final _Studio app;
  final String file;
  final bool active;
  final double width;
  const _FileTab(this.app, this.file, this.active, this.width, {super.key});
  @override
  State<_FileTab> createState() => _FileTabState();
}

class _FileTabState extends State<_FileTab> {
  bool hovered = false;
  @override
  Widget build(BuildContext context) {
    final app = widget.app, file = widget.file, active = widget.active;
    final paint = StudioColors(context.isDark);
    void close() => app.closeEditor(file);
    final face = Container(
      width: widget.width,
      color: active
          ? paint.editor
          : hovered
          ? paint.hover
          : paint.panel,
      child: Stack(
        children: [
          Row(
            children: [
              Expanded(
                child: _Press(
                  'Switch to $file',
                  () => app.returnToEditor(file),
                  flat: true,
                  fill: true,
                  height: _editorHeader,
                  padding: 10,
                  child: Row(
                    spacing: 7,
                    children: [
                      app.fileIcon(file),
                      Expanded(
                        child: label(
                          file.split('/').last,
                          muted: !active && !hovered,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              tool(
                'Close $file',
                close,
                icon: ArcaneIcon.x,
                padding: 4,
                height: 22,
              ),
              const SizedBox(width: 6),
              Container(width: 1, height: _editorHeader, color: paint.divider),
            ],
          ),
          if (active)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: 2,
              child: Container(color: paint.accent),
            ),
        ],
      ),
    );
    final trigger = PlatformSlot(
      editorTabSlot,
      EditorTabSurface(face, close, (value) {
        if (mounted && value != hovered) setState(() => hovered = value);
      }),
      fallback: face,
    );
    final files = app.editors.keys.toList();
    final at = files.indexOf(file);
    if (at < 0) return trigger;
    MenuItemAction closeGroup(String title, Iterable<String> group) {
      final targets = group.toSet();
      return MenuItemAction(
        label: title,
        disabled: targets.isEmpty,
        onSelect: () => app.closeEditors(targets, keep: file),
      );
    }
    return ArcaneContextMenu(
      trigger: trigger,
      items: [
        MenuItemAction(label: 'Close tab', onSelect: close),
        const MenuItemSeparator(),
        closeGroup('Close other tabs', files.where((name) => name != file)),
        closeGroup('Close tabs to the left', files.take(at)),
        closeGroup('Close tabs to the right', files.skip(at + 1)),
      ],
    );
  }
}

extension _WorkspaceTools on _Studio {
  void rememberEditor() {
    if (tab == 'Tool') lastToolFile = file;
    if (tab != 'Resources' || file == null) return;
    editors[path] = (
      trail: List.of(crumbs),
      pane: pane,
      filter: filter,
      selected: selectedKey,
    );
    recentEditors
      ..remove(path)
      ..add(path);
    trimEditors();
  }

  void trimEditors() {
    const limit = 15;
    if (editors.length <= limit) return;
    forgetEditors(recentEditors.take(editors.length - limit).toSet());
  }

  void forgetEditors(Set<String> files) {
    if (files.isEmpty) return;
    recentEditors.removeAll(files);
    for (final name in files) {
      editors.remove(name);
      expandedSettings.remove(name);
    }
    backStack.removeWhere((entry) => files.contains(entry.path));
  }

  void returnToEditor(String target) {
    if (tab == 'Resources' && target == path) return;
    final saved = editors[target];
    if (saved == null) {
      openResource(target);
      return;
    }
    openResource(
      target,
      trail: saved.trail,
      section: saved.pane,
      remember: false,
    );
    if (crumbs.length == saved.trail.length) {
      setState(() {
        filter = saved.filter;
        selectedKey = saved.selected;
        revealBranch = true;
      });
    }
  }

  void closeEditor(String target) {
    final files = editors.keys.where(pack.files.containsKey).toList();
    final at = files.indexOf(target);
    if (at < 0) return;
    final next = files.length == 1 ? null : files[at > 0 ? at - 1 : 1];
    closeEditors({target}, keep: next);
  }

  void closeEditors(Set<String> targets, {required String? keep}) {
    if (keep != null && !editors.containsKey(keep)) return;
    if (targets.contains(path)) {
      if (keep == null) {
        navigate('Overview');
      } else {
        returnToEditor(keep);
      }
    }
    setState(() => forgetEditors(targets));
  }

  Widget editorTabs(double width) {
    final files = editors.keys.where(pack.files.containsKey).toList();
    final slots = math.max(1, (width - 34) ~/ 142);
    final start = (files.indexOf(path) - slots + 1).clamp(0, files.length);
    final visible = files.skip(start).take(slots);
    final tabWidth = (width - 34) / visible.length;
    return part((width, path, files.join('\n')), () => Container(
      color: paint.panel,
      height: _editorHeader,
      child: Row(
        children: [
          for (final file in visible)
            _FileTab(
              this,
              file,
              file == path,
              math.min((82 + file.split('/').last.length * 7.3).clamp(122.0, 216.0), tabWidth),
              key: ValueKey(file),
            ),
          const Spacer(),
          tool(
            'Open editors',
            () => pickChoice(
              'Open editors',
              path,
              Choices.of([
                for (final file in files)
                  Choice(file, editors[file]!.pane, file),
              ]),
              returnToEditor,
            ),
            icon: ArcaneIcon.chevronDown,
          ),
        ],
      ),
    ));
  }

  void searchProject() {
    rememberEditor();
    final source = pack;
    final canSearchSchema =
        path.endsWith('.json') &&
        file != null &&
        widget.schemas.root(fileType).isNotEmpty;
    final FileTree tree = index.tree;
    final List<String> files = tree.visible;
    final ProjectSearch search = inspector.search;
    var term = '', scope = 'All', selected = 0;
    _SearchResults results = _SearchResults();
    final ListTop top = ListTop();
    void open(int index) {
      if (history?.current != source || index < 0 || index >= results.length) {
        return;
      }
      final _SearchResult result = results[index];
      closePanel();
      result.open();
    }

    // The name of such a file says where it stands, not what it is.
    final Set<String> layouts = index.layouts.toSet();
    _SearchResult fileResult(String name) => _SearchResult(
      layouts.contains(name) ? name.split('/').reversed.take(2).toList().reversed.join('/') : name.split('/').last,
      name,
      () => fileIcon(name),
      () => returnToEditor(name),
    );

    _SearchResult settingResult(SettingMatch match) =>
        _SearchResult(
          '',
          match.file,
          () => fileIcon(match.file),
          () => locate(match.file, match.hit.steps),
          setting: match.hit,
        );

    List<List<_SearchResult>> actions(String query) {
      final List<List<_SearchResult>> ranked = List.generate(3, (_) => <_SearchResult>[]);
      void add(
        String name,
        String group,
        Widget Function() icon,
        void Function() run,
      ) {
        final int score = ProjectSearch.rank(name, query);
        if (score >= 0) ranked[score].add(_SearchResult(name, group, icon, run));
      }

      for (final _View item in _views) {
        add(
          item.name,
          '${item.group}   /   ${item.key}',
          () => art(item.icon),
          () => showView(item.name),
        );
      }
      for (final String name in <String>[
        'Overview',
        'New resource',
        'History',
        'Export dimension',
        'Shortcuts',
        'Theme',
      ]) {
        add(name, 'Project', () => art('file'), () => navigate(name));
      }
      add(
        'World settings',
        source.dimension,
        () => art('world-3d'),
        () => openResource(source.dimension),
      );
      add(
        'My templates',
        'Project',
        () => art('objects'),
        () => templateLibrary(),
      );
      return ranked;
    }

    void update() {
      selected = 0;
      final query = ProjectSearch.normalize(term);
      bool include(String group) => scope == 'All' || scope == group;
      final List<List<int>> named = include('Files') && query.isNotEmpty
          ? search.files(tree, query)
          : const <List<int>>[];
      final List<List<_SearchResult>> commands = include('Actions')
          ? actions(query)
          : const <List<_SearchResult>>[];
      final SettingHits? hits = include('Settings') && query.isNotEmpty
          ? search.find(source, files, term)
          : null;
      results = _SearchResults();
      for (int rank = 0; rank < 2 + SettingHits.ranks; rank++) {
        if (include('Files') && query.isEmpty && (rank == 0 || rank == 4)) {
          final List<String> listed = rank == 0
              ? recentEditors
                    .where(source.files.containsKey)
                    .toList()
                    .reversed
                    .toList()
              : files.where((String name) => !editors.containsKey(name)).toList();
          results.add(listed.length, (int i) => fileResult(listed[i]));
        }
        if (rank < named.length) {
          final List<int> found = named[rank];
          results.add(found.length, (int i) => fileResult(files[found[i]]));
        }
        if (rank < commands.length) {
          final List<_SearchResult> found = commands[rank];
          results.add(found.length, (int i) => found[i]);
        }
        if (hits != null && rank >= 2) {
          results.add(
            hits.count(rank - 2),
            (int i) => settingResult(hits.match(rank - 2, i)),
          );
        }
      }
    }

    update();
    panel('Search everywhere', (w, h) {
      const rowHeight = 46.0;
      final height = math.max(rowHeight, h - 112);
      final page = math.max(1, height ~/ rowHeight);
      moveSearch = (int step) {
        if (results.length > 0) {
          setPanel(
            () => selected = (selected + step).clamp(0, results.length - 1),
          );
        }
      };
      return stack([
        searchBox(
          'Search files, settings and actions',
          term,
          (value) => setPanel(() {
            term = value;
            update();
          }),
          autofocus: true,
          onSubmitted: (_) => open(selected),
        ),
        bar([
          for (final name in ['All', 'Files', 'Settings', 'Actions'])
            tool(
              name,
              () => setPanel(() {
                scope = name;
                update();
              }),
              active: scope == name,
              tab: true,
              padding: 7,
            ),
          if (scope == 'Settings' && canSearchSchema)
            tool(
              'Available keys',
              () {
                closePanel();
                openResource(path);
                searchNested(initial: term);
              },
              icon: w < 420 ? ArcaneIcon.plus : null,
              tip: 'Search optional settings in $path',
            ),
        ], gap: 1),
        rule(),
        if (results.length == 0)
          hint(
            term.trim().isEmpty
                ? 'Enter a key, setting path or value in this project.'
                : 'No matches. Try a file name, setting key or value.',
          )
        else
          ListView.builder(
            key: top.keyFor((scope, term)),
            onScroll: top.scrolled,
            height: height,
            itemExtent: rowHeight,
            itemCount: results.length,
            scrollTop: (selected ~/ page) * page * rowHeight,
            itemBuilder: (_, i) {
              final hit = results[i];
              final String title = hit.title, detail = hit.detail;
              return part((source, i, title, detail, i == selected), () => _Press(
                'Open $title in $detail',
                () => open(i),
                tip: '$title   ·   $detail',
                fill: true,
                active: i == selected,
                height: 44,
                child: Row(
                  spacing: 9,
                  children: [
                    hit.icon(),
                    Expanded(
                      child: stack([
                        label(title, bold: i == selected),
                        label(detail, size: 11, muted: true),
                      ], gap: 1),
                    ),
                    if (i == selected) label('↵', muted: true),
                  ],
                ),
              ));
            },
          ),
        if (results.length > 0)
          label(
            '${results.length} ${results.length == 1 ? 'match' : 'matches'}    ↑ ↓ Select    Enter Open    Esc Close',
            size: 11,
            muted: true,
          ),
      ], gap: 5);
    });
    host.focusProjectSearch();
  }
}
