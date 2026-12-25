part of 'studio.dart';

/// What the wall of objects remembers. Views and Pack show the same one.
class _WallState {
  String term = '';

  /// Null shows every folder.
  String? folder;

  /// An index of [wallSizes]. Null until the wall knows how much room it has.
  int? size;
  bool selecting = false;

  /// The keys of the selected objects.
  Set<String> selected = const <String>{};
  final ObjectPictures pictures = ObjectPictures();

  final ListTop rows = ListTop();
  double top = 0;
  WallGrid? grid;

  /// The object beside the wall that was open last.
  String _open = '';

  /// The object that the wall scrolls to.
  String sought = '';
  ResourceIndex? _index;
  late ObjectWall _wall;
  Object? _searched;
  late List<WallObject> _found;

  ObjectWall wall(ResourceIndex index) {
    if (_index != index) {
      _index = index;
      _wall = ObjectWall(index);
      if (selected.any((String key) => _wall[key] == null)) {
        selected = selected.where((String key) => _wall[key] != null).toSet();
      }
      if (!_wall.folders.containsKey(folder)) folder = null;
    }
    return _wall;
  }

  List<WallObject> found(ObjectWall wall) {
    final Object searched = (wall, term, folder);
    if (_searched != searched) {
      _searched = searched;
      _found = wall.find(term, folder: folder);
    }
    return _found;
  }

  void search(String term, String? folder) {
    this.term = term;
    this.folder = folder;
    top = 0;
  }

  /// Notices that another object is open than before. A search that hides it ends.
  void follow(ObjectWall wall, String key) {
    if (key == _open) return;
    _open = key;
    final WallObject? object = wall[key];
    sought = object == null ? '' : key;
    if (object == null || found(wall).contains(object)) return;
    search('', folder != null && object.path.startsWith('$folder/') ? folder : null);
  }

  void toggle(String key) => selected = selected.contains(key)
      ? <String>{for (final String each in selected) if (each != key) each}
      : <String>{...selected, key};

  void stopSelecting() {
    selecting = false;
    selected = const <String>{};
  }
}

/// An object on the wall: its picture, its name and its size. It is drawn once it is on the screen.
class _WallObjectCard extends StatefulWidget {
  final _Studio app;
  final WallObject shows;
  final WallGrid grid;
  final bool active;

  /// Null while nothing can be selected.
  final bool? selected;
  const _WallObjectCard(this.app, this.shows, this.grid, {required this.active, required this.selected, super.key});
  @override
  State<_WallObjectCard> createState() => _WallObjectCardState();
}

class _WallObjectCardState extends State<_WallObjectCard> {
  static const int _step = 48;
  _Studio get app => widget.app;

  /// Sharp on most screens, and the same for grids of nearly the same size.
  int get _pixels => (widget.grid.picture * 1.5 / _step).ceil() * _step;

  SketchJob<Raster?> _draw() => SketchSteps.job((SketchSteps steps) async {
    if (!app.mounted) throw const SketchCancelled();
    final bool known = widget.shows.variant == null;
    final Raster? image =
        await steps(app.wallUI.pictures.draw(app.sketches, app.pack, app.widget.atlas, widget.shows, _pixels));
    if (!known && mounted) setState(() {});
    return image;
  });

  String _sizeOf(Uint8List file) {
    try {
      final (int width, int height, int depth) = objectSize(file);
      return '$width × $height × $depth';
    } on FormatException {
      return '';
    }
  }

  @override
  Widget build(BuildContext context) {
    final WallObject object = widget.shows;
    final WallGrid grid = widget.grid;
    final Atlas atlas = app.widget.atlas;
    final ObjectPictures pictures = app.wallUI.pictures;
    final Uint8List? file = pictures.fileOf(app.pack, object);
    // A variant that was not drawn yet belongs to this revision of the pack.
    final Object version = file ?? (object.key, app.pack);
    final bool? selected = widget.selected;
    return SizedBox(
      width: grid.card,
      child: _Press(
        switch (selected) {
          null => object.name,
          true => 'Deselect ${object.name}',
          false => 'Select ${object.name}',
        },
        () => app.pressObject(object),
        fill: true,
        active: selected ?? widget.active,
        height: grid.row - WallGrid.gap,
        padding: WallGrid.inset,
        child: stack(<Widget>[
          Stack(children: <Widget>[
            Container(
              width: grid.picture,
              height: grid.height,
              color: app.paint.panel,
              child: _Sketched(
                pictures.queue,
                (version, atlas, _pixels),
                version,
                _draw,
                ready: pictures.ready(file, atlas, _pixels),
                width: grid.picture,
                height: grid.height,
                missing: Center(child: label('No picture', size: 11, muted: true)),
              ),
            ),
            if (selected != null)
              Positioned(
                left: 4,
                top: 4,
                child: Container(
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(color: app.paint.editor, borderRadius: Radius.xs),
                  child: (selected ? ArcaneIcon.squareCheck : ArcaneIcon.square)(size: IconSize.sm),
                ),
              ),
          ]),
          SizedBox(
            height: grid.below,
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: <Widget>[
              label(object.name, size: 11, bold: selected ?? widget.active),
              label(file == null ? '' : _sizeOf(file), size: 11, muted: true),
            ]),
          ),
        ], gap: 0),
      ),
    );
  }
}

extension _ObjectWallView on _Studio {
  /// The thin bars of a browser are up to 12 pixels wide.
  static const double _folders = 220, _pad = 8, _scrollbar = 12, _caption = 36;

  /// Whether the wall is on screen.
  bool get wallShown => tab == 'Objects' || tab == 'Tool' && view == objectsView;

  /// Whether a view shows an object beside the wall.
  bool get objectOpen => tab == 'Tool' && view == objectsView && path.isNotEmpty;

  /// The object on screen as the wall has it.
  String get _openObject => path.startsWith('procedural/') ? '$path#$modelIndex' : path;

  void closeObject() => setState(() {
    if (generating) cancelGeneration();
    path = '';
  });

  void pressObject(WallObject object) {
    if (wallUI.selecting) return setState(() => wallUI.toggle(object.key));
    if (side == Side.pack) {
      openResource(object.path, section: 'Design');
      if (object.variant case final int variant) setState(() => showVariant(object.path, variant));
      return;
    }
    setState(() {
      if (generating) cancelGeneration();
      viewError = '';
      if (path != object.path) comparison.on = false;
      path = object.path;
      if (object.variant case final int variant) showVariant(object.path, variant);
    });
  }

  /// Shows [variant] of the recipe [file] on this side.
  void showVariant(String file, int variant) {
    final _DesignerState ui = designer;
    if (ui.resource != file) {
      ui.reset(file);
      objectUI.material = '';
      galleryPath = '';
    }
    final bool grown = galleryPath == file && variant < models.length && (ui.exact || models[variant].voxels.isNotEmpty);
    if (!grown) ui.signature = null;
    modelIndex = variant;
    ui.offset = variant ~/ 4 * 4;
  }

  /// The wall in Pack, where it can change the pack.
  void editObjects() {
    leaveScreen();
    setState(() {
      tab = 'Objects';
      mobileMenu = false;
      message = '';
    });
  }

  Widget objectWall(double w, double h) {
    final _WallState ui = wallUI;
    final ObjectWall wall = ui.wall(index);
    final bool open = objectOpen;
    ui.follow(wall, open ? _openObject : '');
    final List<WallObject> found = ui.found(wall);
    Widget split(double width, double height, {required Widget Function(double, double) before}) {
      final StudioView item = viewNamed(objectsView)!;
      if (open && width < 640) {
        return _thing(item, width, height, tool('Back to Objects', closeObject, icon: ArcaneIcon.arrowLeft));
      }
      final double side = open ? paneWidth('Object', width * .48, 340, width - 300) : 0;
      return Row(crossAxisAlignment: CrossAxisAlignment.start, children: <Widget>[
        Expanded(child: before(width - side, height)),
        if (open) ...<Widget>[
          paneDivider('Object', side, height, 340, width - 300),
          SizedBox(
            width: side - 6,
            child: _thing(item, side - 6, height, null, close: tool('Close', closeObject, icon: ArcaneIcon.x)),
          ),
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
            Expanded(child: _wallSearch()),
            action(wall.folders[ui.folder]?.title ?? 'All folders', () => _chooseFolder(wall)),
          ]),
        ),
        rule(),
        _objectPane(w, h - _editorRow, wall, found),
      ], gap: 0));
    }
    final double side = paneWidth('Object folders', _folders, 170, w - 650);
    return Row(crossAxisAlignment: CrossAxisAlignment.start, children: <Widget>[
      Container(
        width: side - 6,
        height: h,
        color: paint.panel,
        child: stack(<Widget>[
          Container(
            height: _editorHeader,
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
            child: _wallSearch(),
          ),
          rule(),
          _folderList(wall, h - _editorRow),
        ], gap: 0),
      ),
      paneDivider('Object folders', side, h, 170, w - 650, left: true),
      Expanded(child: split(w - side, h, before: (double w, double h) => _objectPane(w, h, wall, found))),
    ]);
  }

  Widget _wallSearch() => searchBox(
    'Search objects',
    wallUI.term,
    (String term) => setState(() => wallUI.search(term, wallUI.folder)),
  );

  void _showFolder(String? folder) => setState(() => wallUI.search(wallUI.term, folder));

  Widget _folderList(ObjectWall wall, double h) => part((wall, wallUI.folder, h), () => scroll(
    inset(
      stack(<Widget>[
        rowItem(
          'All',
          () => _showFolder(null),
          active: wallUI.folder == null,
          trailing: label('${wall.objects.length}', size: 11, muted: true),
        ),
        for (final WallFolder folder in wall.folders.values)
          rowItem(
            folder.path,
            () => _showFolder(folder.path),
            text: folder.title,
            indent: folder.depth * 12,
            active: wallUI.folder == folder.path,
            trailing: label('${folder.count}', size: 11, muted: true),
          ),
      ], gap: 0),
      x: 6,
      y: 4,
    ),
    h,
    id: 'object-folders',
    name: 'Object folders',
  ));

  void _chooseFolder(ObjectWall wall) => pickChoice(
    'Object folders',
    wallUI.folder ?? '',
    Choices.of(<Choice>[
      Choice('', '${wall.objects.length}', null, 'All folders'),
      for (final WallFolder folder in wall.folders.values) Choice(folder.path, '${folder.count}'),
    ]),
    (String folder) => _showFolder(folder.isEmpty ? null : folder),
  );

  Widget _objectPane(double w, double h, ObjectWall wall, List<WallObject> found) {
    final _WallState ui = wallUI;
    final int size = ui.size ??= w < 500 ? 0 : 1;
    final double body = math.max(1, h - _editorRow);
    return stack(<Widget>[
      Container(
        height: _editorHeader,
        color: paint.editor,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        child: Row(spacing: 4, children: ui.selecting ? _selectionTools(wall, found) : _wallTools(wall, found, size)),
      ),
      rule(),
      if (wall.objects.isEmpty)
        SizedBox(height: body, child: Center(child: stack(<Widget>[
          Center(child: hint('This pack has no objects.')),
          if (side == Side.pack) Center(child: action('Import objects', importObjects)),
        ])))
      else if (found.isEmpty)
        SizedBox(height: body, child: inset(hint('No matches.')))
      else
        _objectRows(w, body, found, wallSizes[size]),
    ], gap: 0);
  }

  List<Widget> _wallTools(ObjectWall wall, List<WallObject> found, int size) {
    void resize(int next) => setState(() => wallUI.size = next);
    return <Widget>[
      Flexible(child: label(wall.folders[wallUI.folder]?.title ?? objectsView, bold: true)),
      label('${found.length}', size: 12, muted: true),
      const Spacer(),
      tool('Select', found.isEmpty ? null : () => setState(() => wallUI.selecting = true)),
      tool('Smaller pictures', size == 0 ? null : () => resize(size - 1), icon: ArcaneIcon.zoomOut),
      tool('Larger pictures', size + 1 == wallSizes.length ? null : () => resize(size + 1), icon: ArcaneIcon.zoomIn),
      if (side == Side.pack) ...<Widget>[
        _Press(
          'Show in Views',
          () => showView(objectsView),
          tip: 'Show in Views (V)',
          padding: 6,
          child: ArcaneIcon.eye(size: IconSize.sm),
        ),
        ?leafTool(found),
        action('Import', importObjects),
      ] else if (!objectOpen)
        _Press('Edit in Pack', editObjects, outlined: true, tip: 'Edit in Pack (E)'),
    ];
  }

  List<Widget> _selectionTools(ObjectWall wall, List<WallObject> found) {
    final _WallState ui = wallUI;
    final bool some = ui.selected.isNotEmpty, all = found.isNotEmpty && found.every((WallObject each) => ui.selected.contains(each.key));
    return <Widget>[
      Expanded(child: label('${ui.selected.length} selected', bold: true)),
      tool(all ? 'None' : 'All', () => setState(() {
        final Iterable<String> keys = found.map((WallObject each) => each.key);
        ui.selected = all ? ui.selected.difference(keys.toSet()) : ui.selected.union(keys.toSet());
      })),
      tool('Export', some ? exportObjects : null),
      if (side == Side.pack) ...<Widget>[
        ?leafTool(<WallObject>[for (final String key in ui.selected) ?wall[key]]),
        tool('Place', some ? placeSelected : null),
        tool('Delete', some ? deleteObjects : null),
      ],
      action('Done', () => setState(ui.stopSelecting)),
    ];
  }

  Widget _objectRows(double w, double h, List<WallObject> found, double size) {
    final _WallState ui = wallUI;
    final WallGrid grid = WallGrid(w - _pad - _scrollbar, size, below: _caption);
    final int open = ui._open.isEmpty ? -1 : found.indexWhere((WallObject object) => object.key == ui._open);
    if (ui.grid case final WallGrid before? when before.columns != grid.columns || before.row != grid.row) {
      final bool visible = open >= 0 && before.reveal(open, ui.top, h) == ui.top;
      ui.top = grid.follow(before, ui.top, visible ? open : before.first(ui.top));
    }
    ui.grid = grid;
    if (ui.sought.isNotEmpty) {
      final int at = found.indexWhere((WallObject object) => object.key == ui.sought);
      if (at >= 0) ui.top = grid.reveal(at, ui.top, h);
      ui.sought = '';
    }
    return ListView.builder(
      key: ui.rows.keyFor((ui.term, ui.folder)),
      height: h,
      itemCount: grid.rows(found.length),
      itemExtent: grid.row,
      scrollTop: ui.top,
      onScroll: (double top) {
        ui.top = top;
        ui.rows.scrolled(top);
      },
      overscan: 1,
      itemBuilder: (_, int row) {
        final int start = row * grid.columns, end = math.min(start + grid.columns, found.length);
        final int active = open >= start && open < end ? open : -1;
        final String picked = !ui.selecting
            ? ''
            : <int>[for (int i = start; i < end; i++) ui.selected.contains(found[i].key) ? 1 : 0].join();
        return part(
          (found, row, grid.columns, grid.card, side, active, picked, pack, widget.atlas),
          () => Padding(
            padding: const EdgeInsets.fromLTRB(_pad, WallGrid.gap, 0, 0),
            child: Row(spacing: WallGrid.gap, children: <Widget>[
              for (int i = start; i < end; i++)
                _WallObjectCard(
                  this,
                  found[i],
                  grid,
                  active: i == active,
                  selected: picked.isEmpty ? null : picked[i - start] == '1',
                  key: ValueKey<String>(found[i].key),
                ),
            ]),
          ),
        );
      },
    );
  }

  /// Adds the selected objects to a biome or a region. One alone can be tried there first.
  void placeSelected() {
    final ObjectWall wall = wallUI.wall(index);
    final List<String> keys = wall.placementKeys(wallUI.selected);
    final WallObject? only = wallUI.selected.length == 1 ? wall[wallUI.selected.single] : null;
    selectAsset(
      'Place ${only?.name ?? counted(wallUI.selected.length, 'object')}',
      <String>[...?index.byType['biomes'], ...?index.byType['regions']],
      '',
      (String owner) {
        if (only != null) {
          final Uint8List? file = wallUI.pictures.fileOf(pack, only);
          final Model? model = file == null ? null : objectUI.fixed(file).model;
          panel('Object placement', (double w, double h) =>
              _ObjectTrial(this, owner, keys.single, model, w, h, key: ValueKey<(String, String)>((owner, keys.single))));
          return;
        }
        change(() {
          history!.edit(placeObjects(pack, owner, keys));
          wallUI.stopSelecting();
        });
        locate(owner, <dynamic>['objects', (pack.read(owner)['objects'] as List<dynamic>).length - 1]);
      },
    );
  }

  void deleteObjects() {
    final List<String> files = wallUI.wall(index).filesOf(wallUI.selected);
    final List<Link> links = outsideLinks(index, files);
    final int objects = files.where((String file) => file.startsWith('objects/')).length;
    final String what = <String>[
      if (objects > 0) counted(objects, 'object'),
      if (files.length > objects) '${counted(files.length - objects, 'recipe')} with all variants',
    ].join(' and ');
    panel('Delete objects', (double w, double h) => stack(<Widget>[
      heading(what),
      if (links.isNotEmpty) hint('This will leave ${counted(links.length, 'broken reference')}.'),
      bar(<Widget>[
        action('Delete', () {
          closePanel();
          change(() {
            history!.edit(pack.edit(<String, Uint8List?>{for (final String file in files) file: null}));
            wallUI.stopSelecting();
          });
        }),
        action('Cancel', closePanel, quiet: true),
      ]),
      if (links.isNotEmpty) ...<Widget>[
        group('Used by', flush: true),
        ListView.builder(
          height: math.max(_entryRow, math.min(links.length * _entryRow, h - 130)),
          itemCount: links.length,
          itemExtent: _entryRow,
          itemBuilder: (_, int i) => linkRow(links[i]),
        ),
      ],
    ], gap: 8), fits: true);
  }
}
