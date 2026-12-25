part of 'studio.dart';

class _AtlasState {
  static const int _pictureBytes = 32 << 20;
  String term = '';

  /// Null shows every family.
  String? family;

  /// The style of Iris shown large. A file of the pack is the path of the view instead.
  String style = '';

  /// An index of [wallSizes]. Null until the wall knows how much room it has.
  int? size;
  bool relief = false;
  NoiseColours palette = NoiseColours.terrain;

  /// The preview seed for the files of the pack.
  int seed = 1337;

  StyleTrial? trial;

  /// The key of the large picture that was drawn last, and whether the wall has to show it.
  String? _open;
  bool sought = false;
  final PictureShelf shelf = PictureShelf(_pictureBytes);
  late final PictureQueue queue = PictureQueue(shelf);

  final ListTop rows = ListTop();
  double top = 0;
  WallGrid? grid;
  Object? _listed, _searched;
  late NoiseWall _wall;
  late List<WallPicture> _found;
  final Map<String, NoiseInputs> _inputs = <String, NoiseInputs>{};
  ResourceIndex? _alone;

  NoiseWall wall(List<NoiseStyle> styles, PackNames names) {
    final Object listed = (styles, names);
    if (_listed != listed) {
      _listed = listed;
      _wall = NoiseWall(styles, names);
    }
    return _wall;
  }

  List<WallPicture> found(NoiseWall wall) {
    final Object searched = (wall, term, family);
    if (_searched != searched) {
      _searched = searched;
      _found = wall.find(term, family: family);
    }
    return _found;
  }

  void search(String term, String? family) {
    this.term = term;
    this.family = family;
    top = 0;
  }

  /// Notices that another [picture] is open than before.
  bool follow(WallPicture? picture) {
    if (picture?.key == _open) return false;
    _open = picture?.key;
    sought = picture != null;
    trial = picture == null || picture.file != null ? null : StyleTrial(picture.key);
    return true;
  }

  /// What a picture of [file] is made from. Edits elsewhere keep it.
  NoiseInputs inputs(ResourceIndex index, String file) => switch (_inputs[file]) {
    final NoiseInputs known? when known.matches(index.pack, file) => known,
    _ => _inputs[file] = NoiseInputs(index, file),
  };

  /// Loads [shown] for the settings that [picture] has now. Its colors are those of the wall.
  void load(_NoiseState shown, WallPicture picture, ResourceIndex index, PackInspector inspector, NoiseAtlas styles) {
    shown.palette = palette;
    final StyleTrial? tried = trial;
    if (tried == null) {
      shown
        ..trial = null
        ..seed = seed
        ..load(picture.file!, index, styles.revision);
      return;
    }
    final Pack pack = tried.pack(index.pack.key);
    final ResourceIndex alone = switch (_alone) {
      final ResourceIndex known? when identical(known.pack, pack) => known,
      _ => _alone = ResourceIndex(pack, inspector),
    };
    final Uint8List? tile = styles.tiles[tried.style];
    shown
      ..trial = tried.generator
      ..seed = tile == null ? seed : StyleTrial.middle(tile.length)
      ..load(StyleTrial.path, alone, styles.revision);
  }
}

/// A picture of the wall with its name. It is drawn once it is on the screen.
class _WallCard extends StatefulWidget {
  final _Studio app;
  final WallPicture shows;
  final WallGrid grid;
  final NoiseLook look;
  final bool active;

  /// What the picture of a file depends on. Null for a style.
  final ({NoiseInputs from, int styles, int seed})? made;
  const _WallCard(this.app, this.shows, this.grid, this.look, this.made, {required this.active, super.key});
  @override
  State<_WallCard> createState() => _WallCardState();
}

class _WallCardState extends State<_WallCard> {
  /// Half a relief is still sharper than a card of this width.
  static const double _halfUpTo = 240;
  late final _AtlasState _atlas = widget.app.atlasUI;
  Pixels? _picture;
  bool _missing = false;

  bool get _half => widget.look.relief && widget.grid.picture <= _halfUpTo;
  Object get _subject => (widget.shows.key, widget.look, widget.made, _half);

  @override
  void initState() {
    super.initState();
    _take();
  }

  @override
  void didUpdateWidget(_WallCard old) {
    super.didUpdateWidget(old);
    if (_subject == _asked) return;
    if (old.shows.key != widget.shows.key || old.look.relief != widget.look.relief) _picture = null;
    _take();
  }

  Object? _asked;
  void _take() {
    final Object subject = _asked = _subject;
    _missing = false;
    final Pixels? ready = _atlas.shelf.take(subject);
    if (ready != null) {
      _atlas.queue.drop(this);
      _picture = ready;
      return;
    }
    _atlas.queue.ask(this, subject, _draw, (Pixels? picture) {
      if (!mounted) return;
      setState(() {
        _picture = picture;
        _missing = picture == null;
      });
    });
  }

  SketchJob<Pixels> _draw() {
    final _Studio app = widget.app;
    final WallPicture shows = widget.shows;
    final NoiseLook look = widget.look;
    final bool half = _half;
    bool active = true;
    SketchJob<Object>? step;
    Future<T> run<T extends Object>(SketchJob<T> job) {
      step = job;
      return job.result;
    }

    Future<void> turn() async {
      await nextTurn();
      if (!active || !app.mounted) throw const SketchCancelled();
    }

    Future<Pixels> draw() async {
      final NoiseGrid grid;
      if (shows.file case final String file?) {
        await turn();
        grid = await run(app.sketches.noise(app.pack, widget.made!.seed, NoiseRequest(file, size: 160)));
      } else {
        await app.assets.styles(<String>{shows.key});
        await turn();
        final Uint8List tile = app.noiseAtlas.tiles[shows.key]!;
        if (!look.relief) return stylePicture(tile, look.colours);
        grid = styleGrid(tile);
      }
      final Pixels picture = await run(app.sketches.shade(grid, look));
      if (!half) return picture;
      await turn();
      return halfSize(picture);
    }

    return SketchJob<Pixels>(draw(), () {
      active = false;
      step?.cancel();
    });
  }

  @override
  void dispose() {
    _atlas.queue.drop(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final _Studio app = widget.app;
    final WallPicture shows = widget.shows;
    final WallGrid grid = widget.grid;
    return SizedBox(
      width: grid.card,
      child: _Press(
        shows.name,
        () => app.choosePicture(shows),
        fill: true,
        active: widget.active,
        height: grid.row - WallGrid.gap,
        padding: WallGrid.inset,
        child: stack(<Widget>[
          Container(
            height: grid.height,
            color: app.paint.panel,
            child: switch (_picture) {
              final Pixels picture? => _still(picture, grid),
              _ => _missing ? Center(child: label('No sketch', size: 11, muted: true)) : null,
            },
          ),
          SizedBox(
            height: WallGrid.caption,
            child: Center(child: label(shows.name, size: 11, bold: widget.active, muted: !widget.active)),
          ),
        ], gap: 0),
      ),
    );
  }

  Widget _still(Pixels image, WallGrid grid) => picture(image, alt: '', width: grid.picture, height: grid.height);
}

extension _NoiseAtlasView on _Studio {
  /// The thin bars of a browser are up to 12 pixels wide.
  static const double _families = 200, _pad = 8, _scrollbar = 12;

  _AtlasState get atlasUI => viewPictures.atlas ??= _AtlasState();

  /// The key of the large picture.
  String get _shownNoise => path.isEmpty ? atlasUI.style : path;

  void choosePicture(WallPicture picture) => setState(() {
    if (generating) cancelGeneration();
    viewError = '';
    path = picture.file ?? '';
    atlasUI.style = picture.file == null ? picture.key : '';
  });

  Widget noiseAtlasView(double w, double h) {
    final _AtlasState atlas = atlasUI;
    final NoiseWall wall = atlas.wall(widget.schemas.values.noiseStyles, index.names);
    final List<WallPicture> found = atlas.found(wall);
    final WallPicture? shown = wall[_shownNoise];
    final _NoiseState ui = noiseStateOf(shown?.key ?? '');
    // A window goes on showing the place it was opened at.
    if (atlas.follow(shown) && !noiseWindows.containsValue(ui)) {
      ui
        ..x = ui.z = 0
        ..span = 512
        ..selection = null
        ..point = null;
    }
    Widget split(double width, double height, {required Widget Function(double, double) before}) {
      if (shown != null && width < 640) return atlasPicture(width, height, found, shown, alone: true);
      final double side = shown == null ? 0 : paneWidth('Noise picture', width * .48, 340, width - 300);
      return Row(crossAxisAlignment: CrossAxisAlignment.start, children: <Widget>[
        Expanded(child: before(width - side, height)),
        if (shown != null) ...<Widget>[
          paneDivider('Noise picture', side, height, 340, width - 300),
          SizedBox(width: side - 6, child: atlasPicture(side - 6, height, found, shown, alone: false)),
        ],
      ]);
    }

    if (w < 860) {
      return split(w, h, before: (double w, double h) => stack(<Widget>[
        Container(
          height: _editorHeader,
          color: paint.panel,
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
          child: Row(spacing: 6, children: <Widget>[
            Expanded(child: _atlasSearch()),
            action(atlas.family ?? 'All families', () => _chooseFamily(wall)),
          ]),
        ),
        rule(),
        _wallPane(w, h - _editorRow, found),
      ], gap: 0));
    }
    final double side = paneWidth('Noise families', _families, 160, w - 650);
    return Row(crossAxisAlignment: CrossAxisAlignment.start, children: <Widget>[
      Container(
        width: side - 6,
        height: h,
        color: paint.panel,
        child: stack(<Widget>[
          Container(
            height: _editorHeader,
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
            child: _atlasSearch(),
          ),
          rule(),
          _familyList(wall, h - _editorRow),
        ], gap: 0),
      ),
      paneDivider('Noise families', side, h, 160, w - 650, left: true),
      Expanded(child: split(w - side, h, before: (double w, double h) => _wallPane(w, h, found))),
    ]);
  }

  Widget _atlasSearch() => searchBox(
    'Search noise',
    atlasUI.term,
    (String term) => setState(() => atlasUI.search(term, atlasUI.family)),
  );

  void _showFamily(String? family) => setState(() => atlasUI.search(atlasUI.term, family));

  Widget _familyList(NoiseWall wall, double h) => part((wall, atlasUI.family, h), () => scroll(
    inset(
      stack(<Widget>[
        rowItem(
          'All',
          () => _showFamily(null),
          active: atlasUI.family == null,
          trailing: label('${wall.pictures.length}', size: 11, muted: true),
        ),
        for (final MapEntry<String, int> family in wall.families.entries)
          rowItem(
            family.key,
            () => _showFamily(family.key),
            active: atlasUI.family == family.key,
            trailing: label('${family.value}', size: 11, muted: true),
          ),
      ], gap: 0),
      x: 6,
      y: 4,
    ),
    h,
    id: 'noise-families',
    name: 'Noise families',
  ));

  void _chooseFamily(NoiseWall wall) => pickChoice(
    'Noise families',
    atlasUI.family ?? '',
    Choices.of(<Choice>[
      Choice('', '${wall.pictures.length}', null, 'All families'),
      for (final MapEntry<String, int> family in wall.families.entries) Choice(family.key, '${family.value}'),
    ]),
    (String family) => _showFamily(family.isEmpty ? null : family),
  );

  Widget _wallPane(double w, double h, List<WallPicture> found) {
    final _AtlasState atlas = atlasUI;
    final int size = atlas.size ??= w < 500 ? 1 : 2;
    void resize(int next) => setState(() => atlas.size = next);
    return stack(<Widget>[
      Container(
        height: _editorHeader,
        color: paint.editor,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        child: Row(spacing: 3, children: <Widget>[
          ...atlasColours(),
          divider(),
          for (final bool relief in const <bool>[false, true])
            tool(
              relief ? '3D' : '2D',
              () => setState(() => atlas.relief = relief),
              active: atlas.relief == relief,
            ),
          const Spacer(),
          tool('Smaller pictures', size == 0 ? null : () => resize(size - 1), icon: ArcaneIcon.zoomOut),
          tool('Larger pictures', size + 1 == wallSizes.length ? null : () => resize(size + 1), icon: ArcaneIcon.zoomIn),
        ]),
      ),
      rule(),
      if (found.isEmpty)
        SizedBox(height: math.max(1, h - _editorRow), child: inset(hint('No matches.')))
      else
        _wallRows(w, math.max(1, h - _editorRow), found, wallSizes[size]),
    ], gap: 0);
  }

  List<Widget> atlasColours() => <Widget>[
    for (final NoiseColours colours in NoiseColours.values)
      tool(
        colours.palette.label,
        () => setState(() => atlasUI.palette = colours),
        active: atlasUI.palette == colours,
      ),
  ];

  Widget _wallRows(double w, double h, List<WallPicture> found, double size) {
    final _AtlasState atlas = atlasUI;
    final WallGrid grid = WallGrid(w - _pad - _scrollbar, size, relief: atlas.relief);
    final int chosen = found.indexWhere((WallPicture picture) => picture.key == _shownNoise);
    if (atlas.grid case final WallGrid before? when before.columns != grid.columns || before.row != grid.row) {
      final bool visible = chosen >= 0 && before.reveal(chosen, atlas.top, h) == atlas.top;
      atlas.top = grid.follow(before, atlas.top, visible ? chosen : before.first(atlas.top));
    }
    atlas.grid = grid;
    if (atlas.sought && chosen >= 0) atlas.top = grid.reveal(chosen, atlas.top, h);
    atlas.sought = false;
    final NoiseLook look = (
      colours: atlas.palette,
      fit: false,
      relief: atlas.relief,
      turn: 0,
      elevation: 1,
    );
    return ListView.builder(
      key: atlas.rows.keyFor((atlas.term, atlas.family)),
      height: h,
      itemCount: grid.rows(found.length),
      itemExtent: grid.row,
      scrollTop: atlas.top,
      onScroll: (double top) {
        atlas.top = top;
        atlas.rows.scrolled(top);
      },
      overscan: 1,
      itemBuilder: (_, int row) {
        final int start = row * grid.columns;
        final int end = math.min(start + grid.columns, found.length);
        final int active = chosen >= start && chosen < end ? chosen : -1;
        final Pack? files = found.getRange(start, end).any((WallPicture picture) => picture.file != null) ? pack : null;
        return part(
          (found, row, grid.columns, grid.card, look, active, files, files == null ? 0 : noiseAtlas.revision, files == null ? 0 : atlas.seed),
          () => Padding(
            padding: const EdgeInsets.fromLTRB(_pad, WallGrid.gap, 0, 0),
            child: Row(spacing: WallGrid.gap, children: <Widget>[
              for (int i = start; i < end; i++)
                _WallCard(
                  this,
                  found[i],
                  grid,
                  look,
                  switch (found[i].file) {
                    final String file? => (from: atlas.inputs(index, file), styles: noiseAtlas.revision, seed: atlas.seed),
                    _ => null,
                  },
                  active: i == active,
                  key: ValueKey<String>(found[i].key),
                ),
            ]),
          ),
        );
      },
    );
  }
}
