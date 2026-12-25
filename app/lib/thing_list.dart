part of 'studio.dart';

const double _thingRow = 44, _thingPicture = 36;

/// What one list of things remembers: the search, the kinds that were opened or closed, and
/// how far it is scrolled.
class _ThingList {
  String query = '', selected = '';
  final Map<PackKind, bool> open = <PackKind, bool>{};
  double top = 0;

  /// Counts what changes the rows without changing the things.
  int changes = 0;

  Object? _key;
  Map<PackKind, List<String>> _things = const <PackKind, List<String>>{};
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

  /// The things of [view] that match its search.
  Map<PackKind, List<String>> viewThings(StudioView view) {
    final _ThingList list = things(view.name);
    final Object key = (index.names, list.query);
    if (list._key == key) return list._things;
    list._key = key;
    final String query = list.query.trim();
    return list._things = sortedThings(query.isEmpty
        ? view.types.expand((String type) => index.byType[type] ?? const <String>[])
        : index.names.search(query).expand((List<String> rank) => rank).where((String file) => view.types.contains(Schemas.forPath(file))));
  }

  /// What a view shows before anything was chosen. The wall of noises shows them all.
  String? _firstThing(StudioView view) {
    if (view.name == noiseView) return null;
    final Map<PackKind, List<String>> found = viewThings(view);
    bool main(String file) => Schemas.forPath(file) == view.types.first;
    final Iterable<String> files = found.values.expand((List<String> list) => list);
    return files.where(main).firstOrNull ?? files.firstOrNull;
  }

  /// A list of pictures and names under their kinds. Only the rows in sight are drawn.
  Widget thingList(
    String id,
    Map<PackKind, List<String>> found,
    String selected,
    void Function(String file) open,
    double h, {
    Widget? first,
  }) {
    final _ThingList list = things(id);
    final int count = found.values.fold(0, (int n, List<String> files) => n + files.length);
    final PackKind? home = pack.files.containsKey(selected) ? nameOf(selected).kind : null;
    bool isOpen(PackKind kind) => list.open[kind] ??
        (count <= 40 || found[kind]!.length <= 3 || list.query.isNotEmpty && count <= 400 || kind == home);
    final List<ThingRow> rows = thingRows(found, isOpen);
    final int ahead = first == null ? 0 : 1;
    if (list.selected != selected) {
      list.selected = selected;
      final int at = rows.indexWhere((ThingRow row) => row.file == selected) + ahead;
      final double top = at * _thingRow;
      if (at >= ahead && (top < list.top || top + _thingRow > list.top + h)) {
        list
          ..top = math.max(0, top - (h - _thingRow) / 2)
          ..changes += 1;
      }
    }
    return ListView.builder(
      key: ValueKey<String>('things-$id-${list.query}'),
      height: h,
      itemCount: rows.length + ahead,
      itemExtent: _thingRow,
      scrollTop: list.top,
      onScroll: (double top) => list.top = top,
      itemBuilder: (_, int i) {
        if (i < ahead) return first!;
        final ThingRow row = rows[i - ahead];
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

  /// The search and the list beside a picture, or in a panel where there is no room.
  Widget thingChooser(StudioView view, double h) {
    final _ThingList list = things(view.name);
    final String selected = inRegion ? '' : path;
    return part((index.names, view.name, list.query, list.changes, selected, inRegion, h), () {
      final Map<PackKind, List<String>> found = viewThings(view);
      final Widget? first = view.name != cavesView || list.query.isNotEmpty ? null : _Press(
        'Region caves',
        () => _choose(() => showRegionCaves()),
        fill: true,
        active: inRegion,
        height: _thingRow,
        padding: 8,
        child: Row(spacing: 8, children: <Widget>[
          SizedBox(width: _thingPicture, child: Center(child: art('world-3d', size: 20))),
          Expanded(child: label('Region caves')),
        ]),
      );
      return stack(<Widget>[
        Container(
          height: _editorHeader,
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
          child: searchBox('Search ${view.name.toLowerCase()}', list.query, (String text) => setState(() => list
            ..query = text
            ..top = 0)),
        ),
        rule(),
        if (found.isEmpty && first == null)
          SizedBox(height: math.max(1, h - _editorRow), child: inset(hint(list.query.isEmpty ? 'None in this pack.' : 'No matches.')))
        else
          thingList(view.name, found, selected, (String file) => _choose(() => showFile(file)), math.max(1, h - _editorRow), first: first),
      ], gap: 0);
    });
  }

  void _choose(void Function() show) {
    if (dialog != null) closePanel();
    show();
  }

  void showRegionCaves() {
    leaveScreen();
    setState(() {
      regionCaves = true;
      _followLayer();
      viewError = message = '';
    });
  }

  /// A view that shows one thing at a time.
  Widget thingView(double w, double h) {
    final StudioView item = viewNamed(view)!;
    final bool beside = w >= 860;
    final double side = beside ? paneWidth('Things', 264, 200, w - 560) : 0;
    final double width = w - side;
    final Widget choice = _Press(
      'Choose from $view',
      () => panel(view, (double w, double h) => thingChooser(item, h)),
      outlined: true,
      padding: 7,
      child: Row(mainAxisSize: MainAxisSize.min, spacing: 6, children: <Widget>[
        art(item.icon),
        ArcaneIcon.chevronDown(size: IconSize.xs),
      ]),
    );
    final Widget body = inRegion
        ? worldRegion(width, h, caves: true, left: Row(mainAxisSize: MainAxisSize.min, spacing: 7, children: <Widget>[
            if (!beside) choice,
            label('Region caves', bold: true),
          ]))
        : _thing(item, width, h, beside ? null : choice);
    if (!beside) return body;
    return Row(crossAxisAlignment: CrossAxisAlignment.start, children: <Widget>[
      Container(width: side - 6, height: h, color: paint.panel, child: thingChooser(item, h)),
      paneDivider('Things', side, h, 200, w - 560, left: true),
      Expanded(child: body),
    ]);
  }

  Widget _thing(StudioView item, double w, double h, Widget? choice) {
    final double body = math.max(1, h - _editorRow);
    final bool some = pack.files.containsKey(path);
    return stack(<Widget>[
      viewHeader(<Widget>[
        ?choice,
        if (some) ...<Widget>[fileIcon(path), Expanded(child: label(nameOf(path).full, bold: true))]
        else Expanded(child: label(view, bold: true)),
      ], window: some ? previewKey : null),
      rule(),
      if (!some)
        SizedBox(height: body, child: Center(child: stack(<Widget>[
          hint('This pack has no ${view.toLowerCase()}.'),
          Center(child: action('Open Pack', () {
            switchSide(Side.pack);
            openKind(PackKind.ofType(item.types.first));
          })),
        ])))
      else if (previewDetached)
        _poppedOut(previewKey, body)
      else
        thingPicture(w, body),
    ], gap: 0);
  }

  /// The picture of the file on screen. It never changes the pack.
  Widget thingPicture(double w, double h) {
    try {
      return switch (fileType) {
        'structures' => structurePicture(w, h),
        'jigsaw-pieces' => piecePicture(w, h),
        'jigsaw-pools' => poolPicture(w, h),
        'objects' => objectPicture(w, h),
        'procedural' => recipePicture(w, h),
        'image-maps' || 'images' => imagePicture(w, h),
        _ => view == cavesView ? cavePicture(w, h) : palettePicture(w, h),
      };
    } on FormatException catch (error) {
      return SizedBox(height: h, child: inset(hint(readable(error.message))));
    }
  }

  /// Leads to where Iris or a desktop with it can be connected, for a picture that cannot do without.
  Widget? needsIris() => canSampleTools ? null : action('Connect Iris', () => showIris(connectionPage));
}
