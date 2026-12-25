part of 'studio.dart';

typedef _PackList = ({ResourceIndex index, PackKind? kind, String type, String query, bool byUse, List<String> files});

/// What the Pack side shows.
class _PackSideState {
  /// The list that is open. The kinds are shown without one.
  PackKind? kind;

  /// The type that the list is limited to.
  String type = '';
  String query = '';
  bool byUse = false;
  final Map<PackKind?, double> _tops = <PackKind?, double>{};
  int _mounts = 0;

  /// Whether the list still has to scroll to the open file.
  bool _seeks = false;
  _PackList? _list;

  void open(PackKind? next) {
    kind = next;
    type = query = '';
    _seeks = false;
    _mounts++;
  }

  /// Leads to the open [file] on the list of its [kind]. A list that already has it stays.
  void lead(String file, PackKind? kind, ResourceIndex index) {
    if ((kind != null || this.kind != null) && !files(index).contains(file)) open(kind);
    _seeks = true;
  }

  /// Another list starts at its top.
  void change(void Function() edit) {
    edit();
    _tops.remove(kind);
    _mounts++;
  }

  /// The files on the list in their order.
  List<String> files(ResourceIndex index) {
    if (_list case final _PackList known?
        when identical(known.index, index) && known.kind == this.kind && known.type == type && known.query == query && known.byUse == byUse) {
      return known.files;
    }
    final PackKind? kind = this.kind;
    final PackNames names = index.names;
    List<String> files = query.trim().isNotEmpty
        ? names.search(query, kind).expand((List<String> rank) => rank).toList()
        : kind == null ? const <String>[] : names.sorted(kind);
    if (type.isNotEmpty) files = files.where((String file) => Schemas.forPath(file) == type).toList();
    if (byUse && kind != null) files = _byUse(index, files);
    _list = (index: index, kind: kind, type: type, query: query, byUse: byUse, files: files);
    return files;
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

const double _entryRow = 44, _entryPicture = 36;

extension _PackSide on _Studio {
  static const Set<PackKind> _onWall = <PackKind>{
    PackKind.trees,
    PackKind.plants,
    PackKind.objects,
    PackKind.recipes,
    PackKind.parts,
  };

  Widget packSide(double w, double h) => packUI.kind == PackKind.mods ? modList(w, h) : part(
    (index, mods.all, packUI._mounts, packUI._seeks, _shownEntry, _shownKind, narrow, w, h, widget.atlas),
    () => switch (packUI.kind) {
      final PackKind kind => _kindList(kind, w, h),
      null => _kinds(w, h),
    },
  );

  Widget _packHeader(List<Widget> children) => Container(
    color: paint.panel,
    height: _filterRow,
    padding: const EdgeInsets.symmetric(horizontal: 8),
    child: Row(spacing: 4, children: children),
  );

  Widget _packSearch(String name) => Expanded(
    child: searchBox(name, packUI.query, (String text) => setState(() => packUI.change(() => packUI.query = text))),
  );

  Widget _kinds(double w, double h) => stack(<Widget>[
    _packHeader(<Widget>[
      _packSearch('Search pack'),
      ?speedTool(),
      tool('New', newThing, icon: ArcaneIcon.plus, padding: 5),
    ]),
    rule(),
    if (packUI.query.trim().isNotEmpty) _entries(w, h - _filterRow - 1) else _kindRows(h - _filterRow - 1),
  ], gap: 0);

  Widget _kindRows(double h) {
    final Map<PackKind, List<String>> files = index.names.files;
    final PackKind? open = _shownKind;
    final List<PackKind> kinds = <PackKind>[
      for (final PackKind kind in PackKind.values)
        if (kind == PackKind.water || kind == PackKind.mods || files.containsKey(kind)) kind,
    ];
    return scroll(
      inset(stack(<Widget>[
        for (final (int i, PackKind kind) in kinds.indexed) ...<Widget>[
          if (i == 0 || kinds[i - 1].group != kind.group) group(kind.group),
          rowItem(
            kind.title,
            () => openKind(kind),
            leading: art(kind.icon),
            height: narrow ? 40 : 28,
            active: kind == open,
            trailing: _isOne(kind) ? null : label('${files[kind]?.length ?? mods.all.length}', size: 11, muted: true),
          ),
        ],
      ], gap: 0), x: 6, y: 4),
      h,
      id: 'kinds',
      name: 'Pack',
    );
  }

  /// The kind of the open file. Water is a part of the dimension.
  PackKind? get _shownKind => tab != 'Resources' || file == null
      ? null
      : path == pack.dimension && pane == 'Design' && shownPart == 'Water'
      ? PackKind.water
      : nameOf(_shownEntry).kind;

  /// The entry of the open file. A part of another file is there with that one.
  String get _shownEntry => tab == 'Resources' ? index.names.entryOf(path) : '';

  /// Shows the open file on its list. A kind that is one thing is on the list of kinds.
  void leadToFile() {
    final PackKind kind = nameOf(_shownEntry).kind;
    if (kind == PackKind.mods) return packUI.kind == kind ? null : packUI.open(kind);
    packUI.lead(_shownEntry, _isOne(kind) ? null : kind, index);
  }

  /// Whether [kind] is one thing and not a list.
  bool _isOne(PackKind kind) =>
      kind == PackKind.water || kind == PackKind.dimension && index.names.files[kind]!.length == 1;

  /// Opens the list of [kind]. A kind that is one thing opens in its editor.
  void openKind(PackKind kind) {
    if (!_isOne(kind)) return setState(() => packUI.open(kind));
    if (kind == PackKind.water) return openResource(pack.dimension, section: 'Design', part: 'Water');
    openResource(pack.dimension);
  }

  Widget _kindList(PackKind kind, double w, double h) {
    final List<String> types = <String>{
      for (final String file in index.names.files[kind] ?? const <String>[]) Schemas.forPath(file),
    }.toList();
    void sort(bool byUse) => setState(() => packUI.change(() => packUI.byUse = byUse));
    return stack(<Widget>[
      _packHeader(<Widget>[
        tool('Back to Pack', () => setState(() => packUI.open(null)), icon: ArcaneIcon.arrowLeft, padding: 5),
        Expanded(child: label(kind.title, bold: true)),
        if (_onWall.contains(kind)) tool('Object grid', editObjects, icon: ArcaneIcon.layoutGrid, padding: 5),
        if (typesOf(kind).isNotEmpty) tool('New ${kind.noun}', () => newThing(kind), icon: ArcaneIcon.plus, padding: 5),
      ]),
      _packHeader(<Widget>[_packSearch('Search ${kind.title.toLowerCase()}')]),
      Container(
        color: paint.panel,
        height: 32,
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Row(children: <Widget>[
          tool('By name', () => sort(false), active: !packUI.byUse, tab: true, height: 32, padding: 6),
          tool('By use', () => sort(true), active: packUI.byUse, tab: true, height: 32, padding: 6),
          const Spacer(),
          if (types.length > 1) _typeFilter(kind, types),
        ]),
      ),
      rule(),
      _entries(w, h - _filterRow * 2 - 33),
    ], gap: 0);
  }

  Widget _typeFilter(PackKind kind, List<String> types) {
    final String name = packUI.type.isEmpty ? 'All' : typeTitle(packUI.type);
    return _Press(
      'Show $name',
      () => pickChoice(
        kind.title,
        packUI.type,
        Choices.of(<Choice>[
          const Choice('', '', null, 'All'),
          for (final String type in types..sort((String a, String b) => typeTitle(a).compareTo(typeTitle(b)))) Choice(type, '', null, typeTitle(type)),
        ]),
        (String type) => setState(() => packUI.change(() => packUI.type = type)),
      ),
      padding: 6,
      child: Row(mainAxisSize: MainAxisSize.min, spacing: 4, children: <Widget>[
        Container(constraints: const BoxConstraints(maxWidth: 108), child: label(name, size: 12)),
        ArcaneIcon.chevronDown(size: IconSize.xs),
      ]),
    );
  }

  Widget _entries(double w, double h) {
    final List<String> files = packUI.files(index);
    if (files.isEmpty) return inset(hint('No matches.'));
    final double height = math.max(1, h);
    final PackKind? kind = packUI.kind;
    double top = packUI._tops[kind] ??= _reveal(files, height);
    if (packUI._seeks) {
      packUI._seeks = false;
      top = packUI._tops[kind] = _reveal(files, height, top);
    }
    return ListView.builder(
      key: ValueKey<int>(packUI._mounts),
      height: height,
      itemExtent: _entryRow,
      itemCount: files.length,
      scrollTop: top,
      onScroll: (double top) => packUI._tops[kind] = top,
      itemBuilder: (_, int i) => _entry(files[i], w),
    );
  }

  /// Where a list that is at [top] shows the open file.
  double _reveal(List<String> files, double height, [double top = 0]) {
    final int at = files.indexOf(_shownEntry);
    if (at < 0) return top;
    return revealRows(top, height: height, extent: _entryRow, branch: at, from: at, to: at);
  }

  Widget _entry(String file, double w) {
    final PackName name = nameOf(file);
    final PackKind? kind = packUI.kind;
    final String sort = switch (kind) {
      null => name.what,
      PackKind.shared => typeTitle(name.type),
      PackKind.parts || PackKind.images => name.what,
      _ => '',
    };
    final String below = <String>[
      if (sort.isNotEmpty && packUI.type.isEmpty && sort != name.suffix) sort,
      if (name.suffix.isNotEmpty) name.suffix,
    ].join(' · ');
    final int? uses = kind != null && packUI.byUse ? index.usedBy[file]?.length ?? 0 : null;
    final bool active = file == _shownEntry;
    // A name that does not fit takes the line of its type.
    final bool long = name.suffix.isEmpty && name.title.length * 6.4 > w - _entryPicture - 66;
    return part(
      (index, widget.atlas, below, uses, active, long),
      () => inset(
        fileMenu(file, _Press(
          'Open ${kind == null ? called(file) : name.full}',
          () => setState(() {
            returnToEditor(file);
            mobileMenu = false;
          }),
          fill: true,
          height: _entryRow - 2,
          padding: 6,
          active: active,
          child: Row(spacing: 9, children: <Widget>[
            filePicture(file, _entryPicture, listed: true),
            Expanded(
              child: below.isEmpty || long
                  ? label(name.title, lines: 2)
                  : stack(<Widget>[nameLine(name.title), label(below, size: 11, muted: true)], gap: 1),
            ),
            if (uses != null) label('$uses', size: 11, muted: true),
          ]),
        )),
        x: 6,
        y: 1,
      ),
      key: ValueKey<String>(file),
    );
  }
}

const double _filterRow = 40;
