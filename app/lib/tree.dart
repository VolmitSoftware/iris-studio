part of 'studio.dart';

const double _filterRow = 40, _entryRow = 44, _entryPicture = 36;

/// What the tree remembers.
class _TreeState {
  /// The list that is open. Another one closes it, so the places below stay near.
  PackKind? open;

  /// The type that the open list is limited to.
  String type = '';
  String query = '';
  bool byUse = false;

  /// The groups that are folded away, and the lists that are while something is searched.
  final Set<String> groups = <String>{};
  final Set<PackKind> lists = <PackKind>{};
  double top = 0;

  /// Whether the cursor is in the search, and the row that its arrow keys chose.
  bool typing = false;
  int chosen = -1;

  /// Counts the search fields. A new one takes the cursor when [_asked], and the one before it gives it up.
  int _field = 0;
  bool _asked = false;

  /// Whether the row of what is shown has to come into sight.
  bool _seeks = false;

  /// The place and the entry that were shown last.
  (String, String)? _seen;

  /// Whether the search has just ended, and the list of the open file has to open.
  bool _leads = false;

  /// The place that stays where it is on screen while a list opens or closes.
  (String place, double at)? _held;
  Object? _key;
  List<TreeRow> _rows = const <TreeRow>[];
  SettingHits? _settings;

  bool get searches => query.trim().isNotEmpty;

  /// Puts the cursor into the search, or takes it out of there.
  void focus(bool asked) {
    _field++;
    _asked = asked;
    typing = false;
  }

  /// How many rows there are with the settings that were found, and with their heading.
  int get length => _rows.length + (_settings == null || _settings!.isEmpty ? 0 : _settings!.length + 1);

  void search(String text) {
    if (text.trim().isEmpty && searches) _leads = _seeks = true;
    query = text;
    lists.clear();
    top = 0;
    chosen = -1;
  }

  void show(PackKind? next) {
    open = next;
    type = '';
  }

  static List<String> _byUse(ResourceIndex index, List<String> files) {
    final Map<int, List<String>> groups = <int, List<String>>{};
    for (final String file in files) {
      (groups[index.usedBy[file]?.length ?? 0] ??= <String>[]).add(file);
    }
    return <String>[
      for (final int count in groups.keys.toList()..sort((int a, int b) => b - a)) ...groups[count]!,
    ];
  }
}

/// The only way to everything that Studio shows.
extension _Tree on _Studio {
  double get _treeRow => narrow ? 40 : 30;

  /// Whether [kind] is one thing and not a list.
  bool _isOne(PackKind kind) => kind == PackKind.water || kind == PackKind.dimension && (index.names.files[kind]?.length ?? 0) == 1;

  bool _isOffered(TreePlace place) => switch (place.name) {
    speedPage => _measures,
    agentPage => host.agent != null,
    linkedPage => host.folders != null,
    _ => true,
  };

  /// The things of [kind] on its list, the open one in the order that was chosen.
  List<String>? _listed(PackKind kind) {
    if (_isOne(kind)) return null;
    if (kind == PackKind.mods) return <String>[for (final ProjectMod mod in mods.all) '$_modTab${mod.key}'];
    if (kind != tree.open) return index.names.files[kind] ?? const <String>[];
    List<String> files = index.names.sorted(kind);
    if (tree.type.isNotEmpty) files = files.where((String file) => Schemas.forPath(file) == tree.type).toList();
    return tree.byUse ? _TreeState._byUse(index, files) : files;
  }

  void _fillTree() {
    final _TreeState ui = tree;
    final Object key = (index, mods.all, ui.open, ui.type, ui.query, ui.byUse, ui.groups.join(), ui.lists.length);
    if (ui._key == key) return;
    ui._key = key;
    if (!ui.searches) {
      ui
        .._settings = null
        .._rows = treeRows(_listed, open: (PackKind kind) => kind == ui.open, shows: _isOffered, folded: ui.groups);
      return;
    }
    final String query = ProjectSearch.normalize(ui.query);
    bool named(TreePlace place) => ProjectSearch.rank(place.name, query) >= 0;
    final Map<PackKind, List<String>> found = <PackKind, List<String>>{};
    for (final String file in index.names.search(ui.query).expand((List<String> rank) => rank)) {
      (found[nameOf(file).kind] ??= <String>[]).add(file);
    }
    final List<String> brought = <String>[
      for (final ProjectMod mod in mods.all)
        if (ProjectSearch.normalize('${mod.name} ${mod.contents.map((ModContent each) => each.id).join(' ')}').contains(query)) '$_modTab${mod.key}',
    ];
    if (brought.isNotEmpty) found[PackKind.mods] = brought;
    ui
      .._rows = treeRows(
        (PackKind kind) => _isOne(kind) && kind == PackKind.water ? null : found[kind] ?? const <String>[],
        open: (PackKind kind) => !ui.lists.contains(kind),
        shows: (TreePlace place) => _isOffered(place) && (named(place) || (found[place.kind]?.isNotEmpty ?? false)),
      )
      .._settings = inspector.search.find(pack, index.visibleFiles, ui.query);
  }

  /// The place whose page is on screen.
  String get _shownPlace => switch (tab) {
    'Maps' => view,
    'Objects' => wallUI.kind.title,
    'Noise' => atlasUI.place,
    'Mods' => PackKind.mods.title,
    'List' => listKind.title,
    'Iris' => irisPage,
    'Resources' when tree.open == _shownKind || tree.searches => '',
    'Resources' => _shownKind.title,
    _ => tab,
  };

  /// The kind of the open file.
  PackKind get _shownKind => inWater ? PackKind.water : nameOf(_shownEntry).kind;

  /// The entry of the open file. A part of another file is there with that one.
  String get _shownEntry => tab == 'Resources' ? index.names.rowOf(path) : '';

  /// Opens the list with the open file, and brings the file into sight.
  void leadToFile() {
    final PackKind kind = _shownKind;
    if (tree.searches) return;
    tree._seeks = true;
    if (_isOne(kind) || tree.open == kind && (_listed(kind)?.contains(_shownEntry) ?? false)) return;
    tree
      ..show(kind)
      ..groups.remove(kind.group);
  }

  void openFile(String file) {
    returnToEditor(file);
    setState(() => mobileMenu = false);
  }

  void toggleList(PackKind kind) => setState(() {
    final _TreeState ui = tree;
    final int row = _rowOf(kind.title);
    if (row >= 0) ui._held = (kind.title, row * _treeRow - ui.top);
    if (ui.searches) {
      if (!ui.lists.remove(kind)) ui.lists.add(kind);
    } else {
      ui.show(ui.open == kind ? null : kind);
    }
  });

  /// Opens the list of [kind] where it is closed. A kind that is one thing opens as that.
  void openKind(PackKind kind) {
    if (kind == PackKind.water) return openResource(pack.dimension, section: 'Design', part: 'Water');
    if (_isOne(kind)) return openResource(pack.dimension);
    if (!tree.searches && tree.open != kind) toggleList(kind);
    setState(() => tree.groups.remove(kind.group));
  }

  /// Shows [place]. The list of a place opens with it.
  void openPlace(TreePlace place) {
    final PackKind? kind = place.kind;
    if (kind == null || _isOne(kind)) return goTo(place.name);
    if (_shownPlace == place.name) return toggleList(kind);
    openKind(kind);
    goTo(place.name);
  }

  /// Shows the page called [name], whatever lists are open.
  void goTo(String name) {
    if (name == _caveWindow) return showRegion(caves: true);
    final PackKind? kind = placeNamed(name)?.kind;
    if (kind != null) return _isOne(kind) ? openKind(kind) : _showAll(kind);
    if (name == stylesView) return showNoise(null);
    if (irisPages.any((StudioPage page) => page.name == name)) return showIris(name);
    if (projectPages.any((StudioPage page) => page.name == name)) return navigate(name);
    showView(name);
  }

  /// Shows all things of [kind] at once.
  void _showAll(PackKind kind) => switch (kind) {
    PackKind.trees || PackKind.plants || PackKind.objects || PackKind.parts => showObjects(kind),
    PackKind.terrain || PackKind.noise => showNoise(kind),
    PackKind.mods => showMods(),
    _ => showKind(kind),
  };

  int _rowOf(String place) => tree._rows.indexWhere((TreeRow row) => row is TreeItem && row.place.name == place);

  /// Puts the cursor into the search.
  void searchTree() => setState(() {
    drawer = '';
    dialog = null;
    if (narrow) {
      mobileMenu = true;
    } else {
      showSide = true;
    }
    tree.focus(true);
  });

  /// The first row that the search found, and not only the list that a found thing is on.
  int get _firstHit {
    final String query = ProjectSearch.normalize(tree.query);
    final int at = tree._rows.indexWhere((TreeRow row) => switch (row) {
      TreeHeading() => false,
      TreeItem(:final TreePlace place) => ProjectSearch.rank(place.name, query) >= 0,
      TreeFile() => true,
    });
    return at < 0 ? tree._rows.length + 1 : at;
  }

  void _moveChoice(int step) {
    final _TreeState ui = tree;
    int at = ui.chosen + step;
    while (at >= 0 && at < ui.length && _opens(at) == null) {
      at += step;
    }
    if (at < 0 || at >= ui.length) return;
    setState(() {
      ui.chosen = at;
      ui._seeks = true;
    });
  }

  /// What a click on row [at] does. Null for a heading.
  void Function()? _opens(int at) {
    final List<TreeRow> rows = tree._rows;
    if (at < 0 || at == rows.length || at >= tree.length) return null;
    if (at > rows.length) {
      final SettingMatch match = tree._settings![at - rows.length - 1];
      return () => locate(match.file, match.hit.steps);
    }
    return switch (rows[at]) {
      TreeHeading() => null,
      TreeItem(:final TreePlace place) => () => openPlace(place),
      TreeFile(:final String file) => () => openFile(file),
    };
  }

  Widget sidebar(double w, double h) {
    final _TreeState ui = tree;
    if (ui._leads) {
      ui._leads = false;
      if (tab == 'Resources') leadToFile();
    }
    _fillTree();
    final double body = math.max(1, h - _filterRow - 1);
    final Widget field = searchBox(
      'Search',
      ui.query,
      (String text) => setState(() => ui.search(text)),
      onSubmitted: (_) {
        final void Function()? open = _opens(ui.chosen < 0 ? _firstHit : ui.chosen);
        if (open == null) return;
        setState(() => ui.focus(false));
        open();
      },
      onFocus: (bool focused) => ui.typing = focused,
    );
    return stack(<Widget>[
      Container(
        color: paint.panel,
        height: _filterRow,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Row(children: <Widget>[
          Expanded(
            child: Container(key: ValueKey<int>(ui._field), child: startControl(field, takes: ui._asked)),
          ),
        ]),
      ),
      rule(),
      if (ui.length == 0) inset(hint('No matches.')) else _treeList(w, body),
    ], gap: 0);
  }

  Widget _treeList(double w, double h) {
    final _TreeState ui = tree;
    final double row = _treeRow;
    if (ui._held case (final String place, final double at)) {
      ui._held = null;
      final int next = _rowOf(place);
      if (next >= 0) ui.top = math.max(0, next * row - at);
    }
    final String entry = _shownEntry, shown = _shownPlace;
    if (ui._seen != (shown, entry)) {
      ui
        .._seen = (shown, entry)
        .._seeks = true;
    }
    if (ui._seeks) {
      ui._seeks = false;
      final int at = ui.chosen >= 0 && ui.searches
          ? ui.chosen
          : ui._rows.indexWhere((TreeRow each) => each is TreeFile && each.file == entry || each is TreeItem && each.place.name == shown);
      if (at >= 0) ui.top = revealRows(ui.top, height: h, extent: row, branch: at, from: at, to: at);
    }
    final int open = ui.searches || ui.open == null ? -1 : _rowOf(ui.open!.title);
    int until = open + 1;
    while (until < ui._rows.length && ui._rows[until] is TreeFile) {
      until++;
    }
    return _PinnedList(
      height: h,
      extent: row,
      count: ui.length,
      top: ui.top,
      pinned: open,
      until: until,
      color: paint.navigation,
      onScroll: (double top) => ui.top = top,
      row: (int at) => _treeAt(at, w, entry, shown),
    );
  }

  Widget _treeAt(int at, double w, String entry, String shown) {
    final _TreeState ui = tree;
    final bool chosen = ui.searches && at == ui.chosen;
    if (at == ui._rows.length) return _treeHeading('Settings', null);
    if (at > ui._rows.length) return _treeSetting(ui._settings![at - ui._rows.length - 1], chosen, w);
    return switch (ui._rows[at]) {
      TreeHeading(:final String text, :final bool open) => _treeHeading(text, open),
      final TreeItem item => _treeItem(item, item.place.name == shown, chosen, w),
      TreeFile(:final PackKind kind, :final String file) => _treeFile(kind, file, file == entry, chosen, w),
    };
  }

  /// One row: what opens it, and the [tools] that it has at its end.
  Widget _treeLine(
    String name,
    void Function() open,
    Widget child, {
    required bool active,
    required bool chosen,
    double indent = 0,
    Widget? lead,
    String? tip,
    List<ArcaneMenuItem>? menu,
    List<Widget> Function(bool hover)? tools,
  }) {
    final double row = _treeRow;
    return _HoverRow((bool hover) {
      final Color? back = active ? paint.selected : hover || chosen ? paint.hover : null;
      final Widget press = _Press(name, open, flat: true, back: back, fill: true, height: row, padding: 4, tip: tip, child: child);
      return inset(
        Container(
          height: row,
          padding: EdgeInsets.only(left: indent, right: 2),
          decoration: BoxDecoration(
            color: back,
            borderRadius: Radius.xs,
          ),
          child: Row(children: <Widget>[
            ?lead,
            Expanded(child: menu == null ? press : ArcaneContextMenu(trigger: press, items: menu)),
            ...?tools?.call(hover || active),
          ]),
        ),
        x: 4,
        y: 0,
      );
    });
  }

  /// [text] at the end of a row, which leaves more than half of the row to the name.
  Widget _beside(String text, double w) => Container(
    constraints: BoxConstraints(maxWidth: w * .32),
    child: label(text, size: 11, muted: true),
  );

  Widget _treeHeading(String text, bool? open) => part((text, open, narrow), () {
    final Widget name = Row(spacing: 4, children: <Widget>[
      label(text, size: 12, bold: true, muted: true),
      if (open == false) ArcaneIcon.chevronRight(size: IconSize.xs),
    ]);
    return Container(
      height: _treeRow,
      padding: const EdgeInsets.fromLTRB(4, 6, 4, 0),
      child: open == null
          ? inset(name, x: 8, y: 0)
          : _Press(
              '${open ? 'Fold' : 'Unfold'} $text',
              () => setState(() {
                if (!tree.groups.remove(text)) tree.groups.add(text);
              }),
              fill: true,
              height: _treeRow - 6,
              padding: 8,
              child: name,
            ),
    );
  });

  /// What is worth to know of a page before it is opened.
  String _stateOf(TreePlace place) => switch (place.name) {
    connectionPage => connected.isEmpty ? 'Not connected' : connected,
    agentPage => host.agent!.status,
    overviewPage => switch (issues) {
      (errors: 0, warnings: 0) => '',
      (errors: 0, :final int warnings) => counted(warnings, 'warning'),
      (:final int errors, warnings: _) => counted(errors, 'error'),
    },
    _ => '',
  };

  Widget _treeItem(TreeItem row, bool active, bool chosen, double w) {
    final TreePlace place = row.place;
    final PackKind? kind = place.kind;
    final bool lists = row.count != null;
    final String state = kind == null ? _stateOf(place) : '';
    final bool sorts = row.open && !tree.searches && row.count! > 1 || tree.type.isNotEmpty && kind == tree.open;
    final String? only = kind == PackKind.dimension && !lists ? pack.dimension : null;
    return part((
      place.name, row.count, row.open, active, chosen, state, narrow, w, sorts ? (tree.byUse, tree.type) : null, only == null ? null : index,
    ), () => _treeLine(
      place.name,
      () => openPlace(place),
      Row(spacing: 7, children: <Widget>[
        art(place.icon),
        Expanded(child: label(place.name)),
        if (state.isNotEmpty) _beside(state, w),
        if (lists) label('${row.count}', size: 11, muted: true),
      ]),
      active: active,
      chosen: chosen,
      lead: SizedBox(
        width: 22,
        child: !lists
            ? null
            : tool(
                '${row.open ? 'Close' : 'Open'} ${place.name}',
                () => toggleList(kind!),
                icon: row.open ? ArcaneIcon.chevronDown : ArcaneIcon.chevronRight,
                height: _treeRow,
                padding: 3,
              ),
      ),
      menu: only == null ? null : fileMenu(only),
      tools: kind == null ? null : (bool hover) => <Widget>[
        if (hover && only != null) _moreTool(only),
        if (sorts) _sortTool(kind),
        ?_newTool(kind),
      ],
    ));
  }

  /// The only way to make a thing of [kind] that nothing refers to yet.
  Widget? _newTool(PackKind kind) {
    if (kind == PackKind.mods) {
      final Future<NamedFile?> Function()? folder = host.chooseDatapackFolder;
      return folder == null
          ? tool('Add mod or datapack', pickMods, icon: ArcaneIcon.plus, height: 24, padding: 4)
          : _MenuTool('Add mod or datapack', ArcaneIcon.plus, height: 24, padding: 4, items: <ArcaneMenuItem>[
              MenuItemAction(label: 'Files', onSelect: pickMods),
              MenuItemAction(label: 'Datapack folder', onSelect: pickModFolder),
            ]);
    }
    if (typesOf(kind).isEmpty) return null;
    return tool('New ${kind.noun}', () => newResource(kind: kind), icon: ArcaneIcon.plus, height: 24, padding: 4);
  }

  Widget _moreTool(String file) =>
      _MenuTool('More for ${nameOf(file).full}', ArcaneIcon.ellipsis, items: fileMenu(file), height: 24, padding: 4);

  Widget _sortTool(PackKind kind) {
    final List<String> types = <String>{for (final String file in index.names.files[kind] ?? const <String>[]) Schemas.forPath(file)}.toList()
      ..sort((String a, String b) => typeTitle(a).compareTo(typeTitle(b)));
    void choose(String type) => setState(() => tree.type = type);
    return _MenuTool('Sort and filter', ArcaneIcon.listFilter, height: 24, padding: 4, active: tree.byUse || tree.type.isNotEmpty, items: <ArcaneMenuItem>[
      for (final bool byUse in const <bool>[false, true])
        MenuItemRadio(
          label: byUse ? 'By use' : 'By name',
          group: 'order',
          value: '$byUse',
          selected: tree.byUse == byUse,
          onChanged: (_) => setState(() => tree.byUse = byUse),
        ),
      if (types.length > 1) ...<ArcaneMenuItem>[
        const MenuItemSeparator(),
        for (final String type in <String>['', ...types.take(8)])
          MenuItemRadio(
            label: type.isEmpty ? 'All' : typeTitle(type),
            group: 'type',
            value: type,
            selected: tree.type == type,
            onChanged: choose,
          ),
        if (types.length > 8)
          MenuItemAction(
            label: 'More types',
            onSelect: () => pickChoice(
              kind.title,
              tree.type,
              Choices.of(<Choice>[
                const Choice('', '', null, 'All'),
                for (final String type in types) Choice(type, '', null, typeTitle(type)),
              ]),
              choose,
            ),
          ),
      ],
    ]);
  }

  Widget _treeFile(PackKind kind, String file, bool active, bool chosen, double w) {
    final PackName name = nameOf(file);
    final int? uses = tree.byUse && !tree.searches ? index.usedBy[file]?.length ?? 0 : null;
    final String sort = tree.type.isEmpty && !name.saysType && (kind == PackKind.shared || kind == PackKind.images) ? typeTitle(name.type) : '';
    return part((index, widget.atlas, file, active, chosen, uses, sort, narrow, w), () => _treeLine(
      'Open ${name.full}',
      () => openFile(file),
      Row(spacing: 7, children: <Widget>[
        kind == PackKind.mods ? art('mod') : filePicture(file, 22, listed: true),
        Expanded(child: nameLabel(file)),
        if (sort.isNotEmpty) _beside(sort, w),
        if (uses != null) label('$uses', size: 11, muted: true),
      ]),
      active: active,
      chosen: chosen,
      indent: 22,
      tip: name.full,
      menu: fileMenu(file),
      tools: (bool hover) => <Widget>[
        if (hover && fileMenu(file).isNotEmpty) _moreTool(file),
      ],
    ), key: ValueKey<String>(file));
  }

  Widget _treeSetting(SettingMatch match, bool chosen, double w) {
    final List<dynamic> steps = match.hit.steps;
    final String value = match.hit.value.isEmpty ? '' : describe(match.file, steps, match.hit.value);
    final String name = settingTitle(steps);
    return part((index, match.file, name, value, chosen, narrow, w), () => _treeLine(
      'Open $name in ${called(match.file)}',
      () => locate(match.file, steps),
      Row(spacing: 7, children: <Widget>[
        fileIcon(match.file),
        Expanded(child: label(value.isEmpty ? name : '$name   $value')),
        _beside(nameOf(match.file).full, w),
      ]),
      active: false,
      chosen: chosen,
      indent: 22,
      tip: <String>[called(match.file), name, if (value.isNotEmpty) value.length > 160 ? '${value.substring(0, 160)}…' : value].join('   ·   '),
    ));
  }
}

/// A list that keeps the row [pinned] in sight while the rows before [until] scroll by.
class _PinnedList extends StatefulWidget {
  final double height, extent, top;
  final int count, pinned, until;
  final Color color;
  final Widget Function(int at) row;
  final void Function(double top) onScroll;
  const _PinnedList({
    required this.height,
    required this.extent,
    required this.top,
    required this.count,
    required this.pinned,
    required this.until,
    required this.color,
    required this.row,
    required this.onScroll,
  });

  @override
  State<_PinnedList> createState() => _PinnedListState();
}

class _PinnedListState extends State<_PinnedList> {
  late double _top = widget.top;

  bool _pins(double top) => widget.pinned >= 0 && top > widget.pinned * widget.extent && top < (widget.until - 1) * widget.extent;

  @override
  void didUpdateWidget(_PinnedList old) {
    super.didUpdateWidget(old);
    _top = widget.top;
  }

  @override
  Widget build(BuildContext context) => Stack(children: <Widget>[
    ListView.builder(
      height: widget.height,
      itemExtent: widget.extent,
      itemCount: widget.count,
      scrollTop: widget.top,
      onScroll: (double top) {
        final bool moved = _pins(top) != _pins(_top);
        _top = top;
        widget.onScroll(top);
        if (moved && mounted) setState(() {});
      },
      itemBuilder: (_, int at) => widget.row(at),
    ),
    if (_pins(_top))
      Positioned(
        left: 0,
        right: 0,
        top: 0,
        height: widget.extent,
        child: Container(color: widget.color, child: widget.row(widget.pinned)),
      ),
  ]);
}
