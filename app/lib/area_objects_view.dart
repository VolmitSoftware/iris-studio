part of 'studio.dart';

/// The list of what the area on the map can hold.
Widget drawArea(State<Studio> studio, WorldMap map, double w, double h) => (studio as _Studio)._areaList(map, w, h);

const double _areaRow = 44;

class _AreaState {
  final AreaReader reader = AreaReader();
  String term = '';
  AreaOrder order = AreaOrder.object;
  bool down = false;
  final ListTop list = ListTop();
  double top = 0;

  /// Null until the first area was read. It stays on screen while the next one is read.
  List<AreaObject>? rows;
  Object? _asked;
  SketchJob<WorldMap>? _map;

  /// The sizes of the first variants of recipes in [_sizedPack]. Null for one that cannot be drawn.
  final Map<String, (int, int, int)?> _sizes = <String, (int, int, int)?>{};
  Pack? _sizedPack;
  Future<void>? _growth;
  bool saving = false;

  /// How many rows are on screen, and how many were looked at for a size.
  int _sight = 0, _looked = 0;

  /// The order by size stays the same while sizes arrive.
  int _changes = 0;
  Object? _listed;
  List<AreaObject> _shown = const <AreaObject>[];

  bool get everySize => saving || order == AreaOrder.size;
  double get progress => _looked / math.max(1, rows?.length ?? 0);

  static String _drawn(AreaObject row) => '${row.file}#${row.variant ?? 0}';
  static bool _isRecipe(AreaObject row) => row.file.startsWith('procedural/');

  void _usePack(Pack pack) {
    if (identical(_sizedPack, pack)) return;
    _sizedPack = pack;
    _sizes.clear();
    _looked = 0;
  }

  bool _sized(AreaObject row) => row.missing || !_isRecipe(row) || _sizes.containsKey(_drawn(row));

  (int, int, int)? sizeOf(Pack pack, AreaObject row) {
    _usePack(pack);
    if (_isRecipe(row)) return _sizes[_drawn(row)];
    final Uint8List? file = pack.files[row.file];
    return file == null || file.length < 12 ? null : objectSize(file);
  }

  List<AreaObject> shown(Pack pack) {
    final List<AreaObject> rows = this.rows ?? const <AreaObject>[];
    final Object listed = (rows, term, order, down, order == AreaOrder.size ? (_changes, pack) : null);
    if (_listed != listed) {
      _listed = listed;
      _shown = sortArea(findArea(rows, term), order, down: down, size: (AreaObject row) => sizeOf(pack, row));
    }
    return _shown;
  }

  /// The next recipe that has to be drawn for its size. Those on screen come first.
  AreaObject? next(Pack pack) {
    _usePack(pack);
    final List<AreaObject> rows = shown(pack), all = this.rows ?? const <AreaObject>[];
    final int first = math.min(rows.length, top ~/ _areaRow);
    for (final AreaObject row in rows.getRange(first, math.min(rows.length, first + _sight))) {
      if (!_sized(row)) return row;
    }
    if (!everySize) return null;
    for (; _looked < all.length; _looked++) {
      if (!_sized(all[_looked])) return all[_looked];
    }
    return null;
  }

  void sort(AreaOrder next) {
    // Numbers begin with the largest, names with the first letter.
    down = order == next ? !down : next != AreaOrder.object && next != AreaOrder.owner;
    order = next;
    top = 0;
  }

  /// Nothing came of it, so it is read once it is needed again.
  void _forget(Object asked) {
    if (_asked == asked) _asked = null;
  }

  void stop() {
    _map?.cancel();
    _map = null;
    _asked = null;
  }
}

extension _AreaObjectsView on _Studio {
  static const double _picture = 36, _scrollbar = 12;

  _AreaState get areaUI => viewPictures.area ??= _AreaState();

  Widget _areaList(WorldMap map, double w, double h) {
    final _AreaState area = areaUI;
    _followArea(area, map);
    final List<AreaObject> rows = area.shown(pack);
    final double body = math.max(1, h - 2 * _editorHeader - 28 - 1);
    return Container(
      color: paint.panel,
      height: h,
      child: stack(<Widget>[
        Container(
          height: _editorHeader,
          padding: const EdgeInsets.only(left: 8, right: 4),
          child: Row(children: <Widget>[
            Expanded(child: label(area.rows == null ? 'Objects' : '${rows.length} in ${measured == null ? 'view' : 'selection'}', bold: true)),
            if (area.everySize && area._growth != null) SizedBox(width: 60, child: ProgressBar(value: area.progress)),
            if (area.saving)
              tool('Cancel', () => setState(() => area.saving = false))
            else
              tool('Save list', rows.isEmpty ? null : () => unawaited(_saveArea(area))),
            if (areaOpen) tool('Hide objects', () => showArea(false), icon: ArcaneIcon.x),
          ]),
        ),
        Container(
          height: _editorHeader,
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
          child: searchBox('Search objects', area.term, (String term) => setState(() => area
            ..term = term
            ..top = 0)),
        ),
        _areaHeader(area, w),
        rule(),
        if (area.rows == null)
          _RegionLoader('Reading placements…', body)
        else if (rows.isEmpty)
          SizedBox(height: body, child: inset(hint(area.term.isEmpty ? 'No objects here.' : 'No matches.')))
        else
          _areaRows(area, rows, w, body),
      ], gap: 0),
    );
  }

  /// The columns that have room. Without its own, the size stands where the placement was.
  ({bool size, bool share}) _columns(double w) => (size: w >= 440, share: w >= 370);

  Widget _areaHeader(_AreaState area, double w) {
    final ({bool share, bool size}) columns = _columns(w);
    Widget column(String name, AreaOrder order, [double? width]) {
      final Widget press = _Press(
        name,
        () => setState(() => area.sort(order)),
        tip: 'Sort by ${name.toLowerCase()}',
        height: 24,
        padding: 0,
        child: Row(mainAxisSize: MainAxisSize.min, spacing: 2, children: <Widget>[
          label(name, size: 11, muted: area.order != order, bold: area.order == order),
          if (area.order == order) (area.down ? ArcaneIcon.arrowDown : ArcaneIcon.arrowUp)(size: IconSize.xs),
        ]),
      );
      return width == null ? press : SizedBox(width: width, child: Row(mainAxisAlignment: MainAxisAlignment.end, children: <Widget>[press]));
    }

    return Container(
      height: 28,
      padding: const EdgeInsets.only(left: 8, right: 8 + _edit + _scrollbar),
      child: Row(spacing: 6, children: <Widget>[
        Expanded(child: Row(spacing: 12, children: <Widget>[
          column('Object', AreaOrder.object),
          if (w >= 310) column('Placed by', AreaOrder.owner),
        ])),
        if (columns.size) column('Size', AreaOrder.size, _sizeWidth),
        column('Chance', AreaOrder.chance, _chanceWidth),
        column('Density', AreaOrder.density, _densityWidth),
        if (columns.share) column('Share', AreaOrder.share, _shareWidth),
      ]),
    );
  }

  static const double _sizeWidth = 74, _chanceWidth = 54, _densityWidth = 56, _shareWidth = 46, _edit = 30;

  Widget _areaRows(_AreaState area, List<AreaObject> rows, double w, double h) {
    final Pack source = pack;
    final ({bool share, bool size}) columns = _columns(w);
    area._sight = (h / _areaRow).ceil() + 1;
    _growSizes(area);
    return ListView.builder(
      key: area.list.keyFor((area.term, area.order, area.down)),
      height: h,
      itemCount: rows.length,
      itemExtent: _areaRow,
      scrollTop: area.top,
      onScroll: (double top) {
        area.top = top;
        area.list.scrolled(top);
        _growSizes(area);
      },
      itemBuilder: (_, int i) {
        final AreaObject row = rows[i];
        return part((row, area.sizeOf(source, row), columns, index.names), () => _areaEntry(area, row, source, columns));
      },
    );
  }

  Widget _areaEntry(_AreaState area, AreaObject row, Pack source, ({bool share, bool size}) columns) {
    final String size = switch (area.sizeOf(source, row)) {
      (final int width, final int height, final int depth) => '${row.variants > 1 ? '≈ ' : ''}$width × $height × $depth',
      null => row.missing ? 'Missing' : '',
    };
    final String name = row.variant == null ? row.title : '${row.title} #${row.variant}', place = settingTitle(row.trail);
    Widget number(String text, double width, {bool muted = false}) =>
        SizedBox(width: width, child: Align(alignment: Alignment.centerRight, child: label(text, size: 11, muted: muted)));
    return Row(children: <Widget>[
      Expanded(
        child: _Press(
          name,
          row.missing ? null : () => _openAreaObject(row),
          tip: '${row.ownerTitle}  ·  $place',
          fill: true,
          height: _areaRow,
          padding: 8,
          child: Row(spacing: 6, children: <Widget>[
            filePicture(row.file, _picture),
            Expanded(child: stack(<Widget>[
              label(name),
              label(<String>[row.ownerTitle, if (columns.size) place else if (size.isNotEmpty) size].join('  ·  '), size: 11, muted: true),
            ], gap: 1)),
            if (columns.size) number(size, _sizeWidth, muted: true),
            number(_percent(row.chance), _chanceWidth),
            number('${row.density}', _densityWidth),
            if (columns.share) number(_percent(row.share), _shareWidth, muted: true),
          ]),
        ),
      ),
      SizedBox(
        width: _edit,
        child: tool('Edit $place', () {
          if (dialog != null) closePanel();
          locate(row.owner, row.trail);
        }, icon: ArcaneIcon.slidersHorizontal, tip: 'Edit $place of ${row.ownerTitle}'),
      ),
      const SizedBox(width: _scrollbar),
    ]);
  }

  void _openAreaObject(AreaObject row) {
    if (picked == row.file) picked = '';
    if (dialog != null) closePanel();
    showFile(row.file);
    if (row.variant case final int variant) setState(() => showVariant(row.file, variant));
  }

  /// Reads the area again once the map shows another one.
  void _followArea(_AreaState area, WorldMap map) {
    if (generating) return;
    final MapRequest r = map.request;
    final MapStats stats = measured ?? map.visible;
    final MapBounds box = stats.box;
    final Object asked = (
      index, worldSeed, _WorldSpot._spotLayers.contains(r.layer) ? r.layer : '', r.region, //
      (r.x, r.z, r.size, r.scale), (box.x0, box.z0, box.x1, box.z1),
    );
    if (area._asked == asked) return;
    area
      ..stop()
      .._asked = asked;
    scheduleMicrotask(() => unawaited(_readArea(area, asked, map, stats)));
  }

  Future<void> _readArea(_AreaState area, Object asked, WorldMap map, MapStats stats) async {
    bool active() => _isWanted(area) && area._asked == asked;
    final ResourceIndex files = index;
    final int drawn = worldSeed ?? seed;
    final MapRequest r = map.request;
    final Map<String, double> shares = <String, double>{if (r.region case final String region?) 'regions/$region.json': 1};
    List<AreaObject>? rows;
    try {
      for (final String layer in _WorldSpot._spotLayers) {
        if (r.region != null && layer == 'REGION') continue;
        final bool here = r.layer == layer || r.region != null && r.layer == 'REGION' && layer == 'BIOME';
        final List<Share> found;
        if (here) {
          found = stats.shares;
        } else {
          final SketchJob<WorldMap> job = area._map = sketches.map(files.pack, drawn, _areaRequest(layer, r, stats.box));
          found = (await job.result).shares;
        }
        if (!active()) return area._forget(asked);
        for (final Share share in found) {
          final String file = share.subject.path;
          if (files.pack.files.containsKey(file)) shares[file] = math.max(shares[file] ?? 0, share.fraction);
        }
      }
      rows = await area.reader.read(
          files, <AreaOwner>[for (final MapEntry<String, double> owner in shares.entries) (file: owner.key, share: owner.value)], active);
    } on SketchCancelled {
      return area._forget(asked);
    } on Object {
      // The map says what is wrong with the pack.
      rows = const <AreaObject>[];
    }
    if (rows == null || !active()) return area._forget(asked);
    setState(() => area
      ..rows = rows
      .._looked = 0);
  }

  /// A small map of only the part of [r] inside [box].
  static MapRequest _areaRequest(String layer, MapRequest r, MapBounds box) {
    final double width = (box.x1 - box.x0) * r.scale, height = (box.z1 - box.z0) * r.scale, span = math.max(width, height);
    final double scale = math.max(span / 224, .25);
    return MapRequest(
      layer,
      region: r.region,
      x: (r.x + ((box.x0 + box.x1 - r.size) / 2) * r.scale).round(),
      z: (r.z + ((box.z0 + box.z1 - r.size) / 2) * r.scale).round(),
      visibleWidth: width / span,
      visibleHeight: height / span,
      size: math.max(8, (span / scale).ceil()),
      scale: scale,
      shading: false,
      borders: false,
      water: false,
    );
  }

  /// Whether somebody looks at the list or waits for its file.
  bool _isWanted(_AreaState area) =>
      mounted && history != null && identical(viewPictures.area, area) && (area.saving || onMap && (areaOpen || dialogName == _areaPanel));

  void _growSizes(_AreaState area) {
    if (area._growth != null || area.next(pack) == null) return;
    area._growth = _grow(area).whenComplete(() {
      area
        .._growth = null
        .._changes += 1;
      if (mounted) setState(() {});
    });
  }

  Future<void> _grow(_AreaState area) async {
    final Stopwatch since = Stopwatch()..start();
    while (_isWanted(area)) {
      final Pack source = pack;
      final AreaObject? row = area.next(source);
      if (row == null) break;
      (int, int, int)? size;
      try {
        size = objectSize(await wallUI.pictures.load(sketches, source, WallObject(row.file, row.variant ?? 0, '')).result);
      } on SketchCancelled {
        return;
      } on Object {
        // The recipe itself says what is wrong with it.
      }
      if (!mounted) return;
      if (!identical(source, pack)) continue;
      area._sizes[_AreaState._drawn(row)] = size;
      if (since.elapsedMilliseconds < 150) continue;
      since.reset();
      setState(() {});
    }
  }

  /// The table holds every size, so recipes are drawn first.
  Future<void> _saveArea(_AreaState area) async {
    final Pack source = pack;
    bool active() => area.saving && _isWanted(area) && identical(pack, source);
    setState(() => area.saving = true);
    while (active() && area.next(source) != null) {
      _growSizes(area);
      await area._growth;
    }
    final bool done = active();
    area.saving = false;
    if (!mounted) return;
    setState(() {});
    if (!done) return;
    await run(() async {
      final String table = areaTable(area.shown(source), size: (AreaObject row) => area.sizeOf(source, row));
      await host.save('${source.key}-objects.csv', utf8.encode(table));
    });
  }
}
