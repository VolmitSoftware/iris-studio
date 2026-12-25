part of 'studio.dart';

/// A design with the places of its nodes. Ids mean the same node in all designs
/// that were made from the same [origin].
typedef _DesignShot = ({Design design, Map<int, Spot> places, bool arranged, Object origin});

class _DesignState {
  static const int _coarse = 32, _fine = 64;
  static const Duration _rest = Duration(milliseconds: 160), _still = Duration(milliseconds: 400);
  static const String _store = 'noise-designs';
  static const int _storedDesigns = 60;

  /// The designs that files were read as or written from, so undo returns to
  /// the same nodes, also those that a file has no place for.
  static final Expando<_DesignShot> _shots = Expando<_DesignShot>();

  final _Studio app;
  _DesignState(this.app);

  String path = '';

  /// Why a graph cannot show the file.
  String problem = '';
  Design design = Design.empty;
  Map<int, Spot> places = <int, Spot>{};

  /// True until a node is moved by hand.
  bool arranged = true;
  Object _origin = Object();
  Uint8List? _bytes;

  int? selected;

  /// The port of [selected] whose wire was clicked.
  int? port;

  /// The node that the large picture shows instead of the result.
  int? solo;
  bool large = false;

  /// The corner of the canvas in its own pixels, and its scale.
  double x = 0, y = 0, zoom = 1;

  /// Whether the canvas keeps the whole design in view.
  bool framed = true;
  _DesignViewState? view;
  _DesignCanvasState? canvas;

  final _NoiseState shown = _NoiseState();

  /// Shows as much land as one looks over, with hills as high as hills are.
  void home() => shown
    ..reset()
    ..span = 1024
    ..elevation = .45;

  void refresh() => view == null ? app.refresh() : view!.redraw();

  void stop() {
    _commit?.cancel();
    _slice?.cancel();
    _calm?.cancel();
    _keeping?.cancel();
  }

  // The file

  void open() {
    if (_kept == null) _readKept();
    final Uint8List bytes = app.pack.files[app.path]!;
    final bool same = path == app.path;
    if (same && identical(bytes, _bytes)) return;
    final Map<String, Spot> before = same ? _named(design, places) : const <String, Spot>{};
    final Map<int, Spot> kept = same ? places : const <int, Spot>{};
    final Object origin = _origin;
    if (!same) {
      solo = null;
      large = false;
      framed = true;
      home();
    }
    path = app.path;
    _bytes = bytes;
    problem = '';
    final _DesignShot shot;
    try {
      shot = _shots[bytes] ??= _read(before);
    } on FormatException catch (error) {
      problem = error.message;
      design = Design.empty;
      _select(null);
      return;
    }
    design = shot.design;
    _origin = shot.origin;
    if (!same) arranged = shot.arranged;
    places = <int, Spot>{
      ...shot.places,
      if (identical(origin, _origin))
        for (final MapEntry<int, Spot> place in kept.entries)
          if (shot.places.containsKey(place.key)) place.key: place.value,
    };
    if (arranged) places = arrange(design);
    if (!identical(origin, _origin) || selected != Design.output && !design.nodes.containsKey(selected)) _select(null);
    if (solo != null && (!identical(origin, _origin) || !design.nodes.containsKey(solo))) solo = null;
  }

  _DesignShot _read(Map<String, Spot> before) {
    final Json? kept = _kept?[_key(path)] as Json?;
    final Object? loose = kept?['loose'], at = kept?['at'];
    final Design design = Design.read(
      app.pack.read(path),
      snippets: _snippet,
      loose: loose is List ? loose.whereType<String>() : const <String>[],
    );
    final Map<String, Spot> known = <String, Spot>{
      if (at is Json)
        for (final MapEntry<String, dynamic> place in at.entries)
          if (place.value case <dynamic>[final num x, final num y]) place.key: (x: x.toDouble(), y: y.toDouble()),
      ...before,
    };
    return (design: design, places: _settle(design, known), arranged: known.isEmpty, origin: Object());
  }

  /// Puts every node where [known] has it, and a new one close to its inputs.
  static Map<int, Spot> _settle(Design design, Map<String, Spot> known) {
    final List<int> ids = <int>[...design.nodes.keys, Design.output];
    final Map<int, Spot> places = <int, Spot>{
      for (final int id in ids) id: ?known[_nodeKey(design, id)],
    };
    if (places.isEmpty) return arrange(design);
    // Reading a file numbers the inputs of a node before the node itself.
    for (final int id in ids) {
      places[id] ??= _freeSpot(design, places, id);
    }
    return places;
  }

  Json? _snippet(String folder, String key) {
    final String? file = snippetFile(folder, key);
    return file != null && app.pack.files.containsKey(file) ? app.pack.read(file) : null;
  }

  // Edits

  Timer? _commit;
  ({String path, _DesignShot shot})? _pending;
  bool get staged => _pending != null;
  _DesignShot get _shot => (design: design, places: places, arranged: arranged, origin: _origin);

  /// Shows [next] now, and writes it once the slider rests.
  void stage(Design next) {
    if (_tooLong(next)) return;
    design = next;
    _pending = (path: path, shot: _shot);
    _commit?.cancel();
    _commit = Timer(_still, commit);
    refresh();
  }

  /// Writes [next]. New nodes go to [at], or close to what they belong to.
  void apply(Design next, {Spot? at}) {
    if (_tooLong(next)) return;
    final Set<int> added = next.nodes.keys.toSet().difference(design.nodes.keys.toSet());
    design = next;
    if (at != null) arranged = false;
    if (arranged) {
      places = arrange(design);
    } else {
      places = <int, Spot>{
        for (final MapEntry<int, Spot> place in places.entries)
          if (place.key == Design.output || design.nodes.containsKey(place.key)) place.key: place.value,
      };
      for (final int id in added) {
        places[id] = _freeSpot(design, places, id, at);
      }
    }
    if (selected != Design.output && !design.nodes.containsKey(selected)) _select(null);
    if (!design.nodes.containsKey(solo)) solo = null;
    _pending = (path: path, shot: _shot);
    commit();
  }

  /// Writes [next] that has no node in common with the design before.
  void replace(Design next) {
    final Map<String, Spot> before = arranged ? const <String, Spot>{} : _named(design, places);
    design = next;
    _origin = Object();
    solo = null;
    _select(null);
    places = _settle(design, before);
    _pending = (path: path, shot: _shot);
    commit();
  }

  /// A file that already is too long can still be made shorter.
  bool _tooLong(Design next) {
    if (next.fits || !design.fits) return false;
    app.setState(() => app.message = 'The formula of this mix would be too long.');
    return true;
  }

  void commit() {
    _commit?.cancel();
    _commit = null;
    final ({String path, _DesignShot shot})? edit = _pending;
    _pending = null;
    if (edit == null || app.history == null || !app.pack.files.containsKey(edit.path)) return;
    final Pack next = app.pack.write(edit.path, edit.shot.design.write());
    final Uint8List bytes = next.files[edit.path]!;
    _shots[bytes] = edit.shot;
    if (edit.path == path) _bytes = bytes;
    app.change(() => app.history!.edit(next));
    if (edit.path == path) keep();
  }

  static Spot _freeSpot(Design design, Map<int, Spot> places, int id, [Spot? at]) {
    final Spot? source = design.feedsOf(id).whereType<Wire>().map((Wire wire) => places[wire.from]).nonNulls.firstOrNull;
    final Spot? user = design.usesOf(id).map(((int, int) use) => places[use.$1]).nonNulls.firstOrNull;
    const double step = NodeBox.width + 48;
    double x = at?.x ?? (source != null && user != null
        ? (source.x + user.x) / 2
        : source != null ? source.x + step : (user?.x ?? 0) - step);
    double y = at?.y ?? source?.y ?? user?.y ?? 0;
    if (at == null && source != null && user != null && (user.x - source.x) < 2 * step) y += 60;
    final double height = NodeBox.heightOf(design, id);
    bool taken(Spot place, int other) =>
        x < place.x + NodeBox.width + 10 && place.x < x + NodeBox.width + 10 &&
        y < place.y + NodeBox.heightOf(design, other) + 10 && place.y < y + height + 10;
    while (places.entries.any((MapEntry<int, Spot> place) => place.key != id && taken(place.value, place.key))) {
      y += 12;
    }
    return (x: x, y: y);
  }

  /// The node that the canvas moves into view next.
  int? sought;

  void _select(int? node, [int? input]) {
    selected = node;
    port = input;
  }

  void pick(int? node, [int? input]) {
    if (selected == node && port == input) return;
    if (node != null && !places.containsKey(node)) return;
    _select(node, input);
    refresh();
  }

  void select(int? node) {
    sought = node;
    pick(node);
  }

  void nudge(double dx, double dy) {
    final Spot place = places[selected]!;
    arranged = framed = false;
    places = <int, Spot>{...places, selected!: (x: place.x + dx, y: place.y + dy)};
    keep();
    refresh();
  }

  void tidy() {
    arranged = framed = true;
    places = arrange(design);
    keep();
    refresh();
  }

  // The keys, while the canvas is on screen

  /// False leaves the key to the rest of Studio.
  bool takeKey(String key, bool command, bool shift) {
    if (view == null || problem.isNotEmpty) return false;
    final double step = shift ? 40 : 10;
    final (double, double)? arrow = switch (key) {
      'ARROWLEFT' => (-step, 0),
      'ARROWRIGHT' => (step, 0),
      'ARROWUP' => (0, -step),
      'ARROWDOWN' => (0, step),
      _ => null,
    };
    final int? id = selected;
    if (arrow case (final double dx, final double dy) when !command) {
      if (canvas == null) return false;
      id == null ? canvas!._pan(-dx * 4, -dy * 4) : nudge(dx, dy);
      return true;
    }
    if (id == null) return false;
    if (command) {
      if (key != 'D' || id == Design.output) return false;
      app._duplicate(id);
      return true;
    }
    if (key != 'DELETE' && key != 'BACKSPACE') return false;
    if (port case final int input) {
      apply(design.disconnect(id, input));
    } else if (id != Design.output) {
      app._delete(id);
    }
    return true;
  }

  /// Leaves what is open on the canvas, one thing after the other.
  bool leave() {
    if (view == null) return false;
    if (selected != null) {
      select(null);
    } else if (solo case final int node) {
      app._solo(node);
    } else if (large) {
      large = false;
      refresh();
    } else {
      return false;
    }
    return true;
  }

  // What only this browser remembers

  Map<String, dynamic>? _kept;
  Timer? _keeping;
  String _key(String path) => '${app.draftId}/$path';

  static String _nodeKey(Design design, int id) {
    if (id == Design.output) return '';
    if (design[id].name.isNotEmpty) return design[id].name;
    // Long formulas would fill the storage. Two of a design hardly collide.
    int hash = 7;
    for (final int unit in '${design.termOf(id)}'.codeUnits) {
      hash = (hash * 31 + unit) & 0x3fffffff;
    }
    return '#${hash.toRadixString(36)}';
  }

  static Map<String, Spot> _named(Design design, Map<int, Spot> places) => <String, Spot>{
    for (final MapEntry<int, Spot> place in places.entries)
      if (place.key == Design.output || design.nodes.containsKey(place.key)) _nodeKey(design, place.key): place.value,
  };

  void _readKept() {
    _kept = <String, dynamic>{};
    unawaited(app.host.read(_store).then((String? text) {
      final Object? stored = text == null ? null : jsonDecode(text);
      if (stored is! Json) return;
      _kept = <String, dynamic>{...stored, ..._kept!};
      final Uint8List? bytes = _bytes;
      if (!app.mounted || bytes == null || !stored.containsKey(_key(path)) || staged) return;
      _shots[bytes] = null;
      path = '';
      refresh();
    }).onError((Object _, StackTrace _) {}));
  }

  void keep() {
    _keeping?.cancel();
    _keeping = Timer(_still, () {
      final Map<String, dynamic> kept = _kept!;
      final String key = _key(path);
      kept.remove(key);
      final List<String> loose = design.loose;
      if (!arranged || loose.isNotEmpty) {
        kept[key] = <String, dynamic>{
          if (!arranged)
            'at': <String, dynamic>{
              for (final MapEntry<String, Spot> place in _named(design, places).entries)
                place.key: <int>[place.value.x.round(), place.value.y.round()],
            },
          if (loose.isNotEmpty) 'loose': loose,
        };
      }
      while (kept.length > _storedDesigns) {
        kept.remove(kept.keys.first);
      }
      unawaited(app.host.write(_store, jsonEncode(kept)).onError((Object _, StackTrace _) {}));
    });
  }

  // The large picture

  Object? _subject, _written;
  late Json _document;

  /// Loads the large picture for the design it has now.
  void show() {
    if (_written != (design, solo)) {
      _written = (design, solo);
      _document = design.write(of: solo);
      final Object subject = <String>[
        '${_document['expression']}',
        for (final int id in design.behind(solo ?? Design.output))
          if (design[id].name.isNotEmpty) jsonEncode(design[id].data),
      ].join('\n');
      if (_subject != subject) shown.source = null;
      _subject = subject;
    }
    // An engine reads the file, so it only knows the design that is written.
    final bool own = staged || solo != null || !app.host.hasEngine, sketched = own && app.host.hasEngine;
    if (shown.solo != sketched) {
      shown.source = null;
    } else if (own && shown.source != null && shown.source != app.pack && !_readsFiles) {
      // The picture is made from this document and not from the pack.
      shown
        ..source = app.pack
        ..inputs = NoiseInputs(app.index, path);
    }
    shown
      ..trial = own ? _document : null
      ..solo = sketched
      ..load(path, app.index, app.noiseAtlas.revision);
  }

  bool get _readsFiles => design.nodes.values.any((DesignNode node) => node.style != null && readsFiles(node.style));

  /// Makes the values fill 0 to 1. The visible part may not have all of them.
  Future<void> fit() async {
    final Design from = design;
    final NoiseGrid? seen = shown.grid;
    final NoiseGrid wide;
    try {
      wide = await app.sketches
          .noise(app.pack, shown.seed, NoiseRequest(path, x: shown.x, z: shown.z, span: 16384, size: 192), override: from.write())
          .result;
    } on SketchCancelled {
      return;
    }
    if (!app.mounted || design != from) return;
    final double low = math.min(wide.min, seen?.min ?? wide.min), high = math.max(wide.max, seen?.max ?? wide.max);
    if (!(high - low > 1e-6) || !(high - low).isFinite) {
      return app.setState(() => app.message = 'The result has the same value everywhere.');
    }
    final (double start, double end) = roundRange(low, high);
    apply(from.fit(start, end).$1);
  }

  // The pictures of the nodes

  late final DesignFields fields = _fields();
  late final DesignFields _trials = _fields();
  DesignFields _fields() => DesignFields(
    (Object? style) => NoiseSketch.style(app.pack, app.noiseAtlas, shown.seed, style),
  );
  final Set<void Function()> watchers = <void Function()>{};

  /// The pictures of the finished mixes.
  final Map<String, Pixels> mixes = <String, Pixels>{};
  final Expando<(NoiseColours, Pixels)> _images = Expando<(NoiseColours, Pixels)>();
  Timer? _slice, _calm;
  Object? _asked, _drawn;
  DesignArea? _area;
  bool _fast = false;

  DesignArea get area => (x: shown.x, z: shown.z, span: shown.span);

  Object _inputs(Object? style) =>
      (shown.seed, app.noiseAtlas.revision, readsFiles(style) ? app.pack : null);

  /// Draws the node pictures again where something behind them changed.
  void sample() {
    if (_area != null && _area != area) {
      _calm ??= Timer(_rest, () {
        _calm = null;
        if (!app.mounted) return;
        _area = area;
        sample();
      });
      return;
    }
    _area ??= area;
    final Object wanted = (design, _area, shown.seed, app.noiseAtlas.revision);
    if (_asked == wanted) return;
    _asked = wanted;
    // A moving slider would never get to the last node of a long chain.
    if (_fast && fields.busy) return;
    _follow(_coarse);
  }

  void _follow(int size) {
    _drawn = _asked;
    _fast = size == _coarse;
    fields.follow(design, _area!, _inputs, size);
    _slice?.cancel();
    _slice = Timer(Duration.zero, _work);
  }

  void _work() {
    if (!app.mounted || app.history == null) return;
    if (fields.work(6)) _tell();
    if (fields.busy) {
      _slice = Timer(Duration.zero, _work);
    } else if (_drawn != _asked) {
      _follow(_coarse);
    } else if (_fast) {
      _tell();
      _slice = Timer(_rest, () => _follow(_fine));
    }
  }

  void _tell() {
    for (final void Function() watcher in watchers.toList()) {
      watcher();
    }
  }

  Pixels image(NoiseGrid grid) {
    if (_images[grid] case (final NoiseColours colours, final Pixels image) when colours == shown.palette) return image;
    final Pixels image = _draw(grid);
    _images[grid] = (shown.palette, image);
    return image;
  }

  /// Positions and long distances would be one flat colour in their own values.
  Pixels _draw(NoiseGrid grid) =>
      (grid.min < -1 || grid.max > 2 ? grid.fitted() : grid).image(colours: shown.palette);

  /// What [kind] makes of node [from], for the list to choose from.
  Pixels operationPicture(NodeKind kind, int? from) {
    Design trial = design;
    int? source = from;
    if (source == null) {
      if (design.result case Wire(from: final int result)) {
        source = result;
      } else {
        (trial, source) = trial.addNoise(_shiftStyle, zoom: 3, seed: trial.freeSeed);
      }
    }
    final int other;
    (trial, other) = trial.addNoise(_shiftStyle, zoom: 1.5, seed: trial.freeSeed);
    final bool warp = kind.id == 'warp';
    final (Design made, int id) = trial.add(kind, feeds: <int, Feed>{
      0: Wire(kind.pattern == null || trial.freePortOf(kind, source) == 0 ? source : other),
      // One node alone does not show what a mix or a warp does.
      if (kind.group == KindGroup.mix || warp) 1: Wire(other),
      if (warp) 2: Wire(other),
    });
    _trials.follow(made, area, _inputs, _coarse, only: <int>{id});
    while (_trials.busy) {
      _trials.work(1000);
    }
    final NodeField field = _trials[id]!;
    if (field.grid case final NoiseGrid grid) return _draw(grid);
    throw FormatException(field.problem);
  }
}

/// The noise that moves another one until the user chooses something else.
const String _shiftStyle = 'SIMPLEX';

/// Follows the samples of one node.
class _NodeWatch extends StatefulWidget {
  final _DesignState ui;
  final int id;
  final NoiseColours palette;
  final Widget Function(NodeField? field) show;
  const _NodeWatch(this.ui, this.id, this.palette, this.show);
  @override
  State<_NodeWatch> createState() => _NodeWatchState();
}

class _NodeWatchState extends State<_NodeWatch> {
  NodeField? _field;

  void _take() {
    final NodeField? field = widget.ui.fields[widget.id];
    if (field == null || identical(field, _field)) return;
    setState(() => _field = field);
  }

  @override
  void initState() {
    super.initState();
    _field = widget.ui.fields[widget.id];
    widget.ui.watchers.add(_take);
  }

  @override
  void didUpdateWidget(_NodeWatch old) {
    super.didUpdateWidget(old);
    if (old.id != widget.id) _field = null;
    _field = widget.ui.fields[widget.id] ?? _field;
  }

  @override
  void dispose() {
    widget.ui.watchers.remove(_take);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.show(_field);
}
