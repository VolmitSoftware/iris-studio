part of 'studio.dart';

class _AtlasState {
  static const int _pictureBytes = 32 << 20;
  String term = '';

  /// A family of the wall, or null for every picture.
  String? family = NoiseWall.styles;

  /// The place in the tree of what the wall shows.
  String get place => family == PackKind.terrain.title || family == PackKind.noise.title ? family! : stylesView;

  /// The style of Iris shown large. A file of the pack opens its own page instead.
  String style = '';

  /// An index of [wallSizes]. Null until the wall knows how much room it has.
  int? size;
  bool relief = false;
  NoiseColours palette = NoiseColours.terrain;

  /// The preview seed for the files of the pack.
  int seed = StyleTrial.world;

  StyleTrial? trial;

  /// The key of the large picture that was drawn last, and whether the wall has to show it.
  String? _open;
  bool sought = false;
  final _CostState costs = _CostState();
  final PictureQueue queue = PictureQueue(shelf: PictureShelf(_pictureBytes));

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
    trial = picture == null ? null : StyleTrial(picture.key);
    return true;
  }

  /// What a picture of [file] is made from. Edits elsewhere keep it.
  NoiseInputs inputs(ResourceIndex index, String file) => switch (_inputs[file]) {
    final NoiseInputs known? when known.matches(index.pack, file) => known,
    _ => _inputs[file] = NoiseInputs(index, file),
  };

  /// Loads [shown] for the settings that [picture] has now. Its colors are those of the wall.
  void load(_NoiseState shown, WallPicture picture, ResourceIndex index, PackInspector inspector) {
    shown.palette = palette;
    final StyleTrial tried = trial!;
    final Pack pack = tried.pack(index.pack.key);
    final ResourceIndex alone = switch (_alone) {
      final ResourceIndex known? when identical(known.pack, pack) => known,
      _ => _alone = ResourceIndex(pack, inspector),
    };
    shown
      ..trial = tried.generator
      ..seed = StyleTrial.world
      ..load(StyleTrial.path, alone);
  }
}

/// A picture of the wall with its name. It is drawn once it is on the screen.
class _WallCard extends StatelessWidget {
  /// Half a relief is still sharper than a card of this width.
  static const double _halfUpTo = 240;
  final _Studio app;
  final WallPicture shows;
  final WallGrid grid;
  final NoiseLook look;
  final bool active;

  /// What the picture of a file depends on. Null for a style.
  final ({NoiseInputs from, int seed})? made;
  final String? cost;
  const _WallCard(this.app, this.shows, this.grid, this.look, this.made, this.cost, {required this.active, super.key});

  bool get _half => look.relief && grid.picture <= _halfUpTo;

  SketchJob<Pixels> _draw() => SketchSteps.job((SketchSteps steps) async {
    if (!app.mounted) throw const SketchCancelled();
    final Sketches sketches = app.sketches;
    final NoiseGrid samples = await steps(switch (shows.file) {
      final String file? => sketches.noise(app.pack, made!.seed, NoiseRequest(file, size: 160)),
      null => StyleTrial.sample(sketches, app.pack, shows.key),
    });
    final Pixels picture = await steps(sketches.shade(samples, look));
    if (!_half) return picture;
    await steps.turn();
    return halfSize(picture);
  });

  @override
  Widget build(BuildContext context) => SizedBox(
    width: grid.card,
    child: _Press(
      shows.name,
      () => app.choosePicture(shows),
      fill: true,
      active: active,
      height: grid.row - WallGrid.gap,
      padding: WallGrid.inset,
      child: stack(<Widget>[
        Container(
          height: grid.height,
          color: app.paint.panel,
          child: _Sketched(
            app.atlasUI.queue,
            (shows.key, look, made, _half),
            look.relief,
            _draw,
            width: grid.picture,
            height: grid.height,
            missing: Center(child: label('No picture', size: 11, muted: true)),
          ),
        ),
        SizedBox(
          height: grid.below,
          child: Center(child: stack(<Widget>[
            Center(child: label(shows.name, size: 11, bold: active, muted: !active)),
            if (cost case final String cost?) Center(child: label(cost, size: 11)),
          ], gap: 1)),
        ),
      ], gap: 0),
    ),
  );
}

extension _NoiseAtlasView on _Studio {
  /// The thin bars of a browser are up to 12 pixels wide.
  static const double _pad = 8, _scrollbar = 12;

  _AtlasState get atlasUI => pictures.atlas ??= _AtlasState();

  /// Every noise of [kind] at once, or the styles that Iris has.
  void showNoise(PackKind? kind) {
    leaveScreen();
    setState(() {
      tab = 'Noise';
      final String wanted = kind?.title ?? stylesView;
      if (atlasUI.place != wanted) {
        atlasUI
          ..style = ''
          ..search('', kind?.title ?? NoiseWall.styles);
      }
      mobileMenu = false;
      message = viewError = '';
    });
  }

  /// Whether a style of Iris is large beside the wall.
  bool get noiseOpen => tab == 'Noise' && atlasUI.style.isNotEmpty;

  void closeNoise() => setState(() {
    if (generating) cancelGeneration();
    atlasUI.style = '';
  });

  void choosePicture(WallPicture picture) {
    if (picture.file case final String file?) return openResource(file, section: 'Design');
    setState(() {
      if (generating) cancelGeneration();
      viewError = '';
      atlasUI.style = picture.key;
    });
  }

  Widget noiseAtlasView(double w, double h) {
    final _AtlasState atlas = atlasUI;
    final NoiseWall wall = atlas.wall(widget.schemas.values.noiseStyles, index.names);
    final List<WallPicture> found = atlas.costs.order(atlas.found(wall), pack);
    final WallPicture? shown = wall[atlas.style];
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

    return split(w, h, before: (double w, double h) => _wallPane(w, h, wall, found));
  }

  Widget _atlasSearch() => searchBox(
    'Filter noise',
    atlasUI.term,
    (String term) => setState(() => atlasUI.search(term, atlasUI.family)),
  );

  void _showFamily(String? family) => setState(() => atlasUI.search(atlasUI.term, family));

  void _chooseFamily(NoiseWall wall) => pickChoice(
    'Noise families',
    atlasUI.family ?? '',
    Choices.of(<Choice>[
      Choice('', '${wall.pictures.length}', null, 'All noise'),
      Choice(NoiseWall.styles, '${wall.pictures.where((WallPicture each) => each.file == null).length}'),
      for (final MapEntry<String, int> family in wall.families.entries) Choice(family.key, '${family.value}'),
    ]),
    (String family) => _showFamily(family.isEmpty ? null : family),
  );

  Widget _wallPane(double w, double h, NoiseWall wall, List<WallPicture> found) {
    final _AtlasState atlas = atlasUI;
    final bool wide = w >= 640;
    final double body = math.max(1, h - _editorRow * (wide ? 2 : 3));
    final bool files = found.any((WallPicture each) => each.file != null);
    Widget tools(List<Widget> tools) => Container(
      height: _editorHeader,
      color: paint.editor,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      child: Row(spacing: 3, children: tools),
    );
    final int size = atlas.size ??= w < 500 ? 1 : 2;
    void resize(int next) => setState(() => atlas.size = next);
    return stack(<Widget>[
      tools(<Widget>[
        Expanded(child: _atlasSearch()),
        action(atlas.family ?? 'All noise', () => _chooseFamily(wall)),
        if (files)
          SizedBox(
            width: 130,
            child: inspectorField('Seed', atlas.seed, (dynamic next) => setState(() => atlas.seed = (next as num).toInt()), live: true, width: 40),
          ),
      ]),
      rule(),
      tools(<Widget>[
        ...atlasColours(),
        divider(),
        for (final bool relief in const <bool>[false, true])
          tool(
            relief ? '3D' : '2D',
            () => setState(() => atlas.relief = relief),
            active: atlas.relief == relief,
          ),
        if (wide) ...<Widget>[divider(), ...costTools(wall, found)],
        const Spacer(),
        tool('Smaller pictures', size == 0 ? null : () => resize(size - 1), icon: ArcaneIcon.zoomOut),
        tool('Larger pictures', size + 1 == wallSizes.length ? null : () => resize(size + 1), icon: ArcaneIcon.zoomIn),
      ]),
      if (!wide) ...<Widget>[rule(), tools(costTools(wall, found))],
      rule(),
      if (found.isEmpty)
        SizedBox(height: body, child: inset(hint('No matches.')))
      else
        _wallRows(w, body, found, wallSizes[size]),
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
    final WallGrid grid = WallGrid(w - _pad - _scrollbar, size, relief: atlas.relief, below: atlas.costs.shown ? 36 : WallGrid.caption);
    final int chosen = found.indexWhere((WallPicture picture) => picture.key == atlas.style);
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
      key: atlas.rows.keyFor((atlas.term, atlas.family, atlas.costs.sorted)),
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
        final List<String?> costs = <String?>[for (int i = start; i < end; i++) _costOf(found[i])];
        return part(
          (found, row, grid.columns, grid.card, grid.below, look, active, files, files == null ? 0 : atlas.seed, costs.join('/')),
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
                    final String file? => (from: atlas.inputs(index, file), seed: atlas.seed),
                    _ => null,
                  },
                  costs[i - start],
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
