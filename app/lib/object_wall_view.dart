part of 'studio.dart';

/// What the wall of objects remembers.
class _WallState {
  /// The list whose objects are on the wall. A selection can have objects of several.
  PackKind kind = PackKind.objects;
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

  /// The object that was open last.
  String _open = '';

  /// The object that the wall scrolls to.
  String sought = '';
  ResourceIndex? _index;
  late ObjectWall _wall;
  Object? _searched, _ordered;
  late List<WallObject> _found, _listed;

  ObjectWall wall(ResourceIndex index) {
    if (_index != index) {
      _index = index;
      _wall = ObjectWall(index);
      if (selected.any((String key) => _wall[key] == null)) {
        selected = selected.where((String key) => _wall[key] != null).toSet();
      }
      if (!_wall.foldersOf(kind).containsKey(folder)) folder = null;
    }
    return _wall;
  }

  List<WallObject> found(ObjectWall wall) {
    final Object searched = (wall, term, kind, folder);
    if (_searched != searched) {
      _searched = searched;
      _found = wall.find(term, kind: kind, folder: folder);
    }
    return _found;
  }

  /// What was [found] of one [type], with what is used most first where [byUse] is set.
  List<WallObject> listed(List<WallObject> found, ResourceIndex index, String type, {required bool byUse}) {
    if (type.isEmpty && !byUse) return found;
    final Object ordered = (found, type, byUse);
    if (_ordered == ordered) return _listed;
    _ordered = ordered;
    _listed = <WallObject>[
      for (final WallObject object in found)
        if (type.isEmpty || Schemas.forPath(object.path) == type) object,
    ];
    if (byUse) {
      final Map<WallObject, int> place = <WallObject, int>{for (final (int i, WallObject object) in _listed.indexed) object: i};
      int uses(WallObject object) => index.usedBy[object.path]?.length ?? 0;
      _listed.sort((WallObject a, WallObject b) => switch (uses(b) - uses(a)) {
        0 => place[a]! - place[b]!,
        final int more => more,
      });
    }
    return _listed;
  }

  void show(PackKind next) {
    if (kind == next) return;
    kind = next;
    search('', null);
  }

  void search(String term, String? folder) {
    this.term = term;
    this.folder = folder;
    top = 0;
  }

  /// Notices that another object was opened than before. A search that hides it ends.
  void follow(ObjectWall wall, String key) {
    if (key == _open) return;
    _open = key;
    final WallObject? object = wall[key];
    final bool here = object?.kind == kind;
    sought = here ? key : '';
    if (object == null || !here || found(wall).contains(object)) return;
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
    final Widget card = SizedBox(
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
    return ArcaneContextMenu(
      trigger: card,
      items: <ArcaneMenuItem>[
        if (selected != true) MenuItemAction(label: 'Select', onSelect: () => app.selectObject(object)),
        ...app.fileMenu(object.path),
      ],
    );
  }
}

extension _ObjectWallView on _Studio {
  /// The thin bars of a browser are up to 12 pixels wide.
  static const double _pad = 8, _scrollbar = 12, _caption = 36;

  /// Whether the wall is on screen.
  bool get wallShown => tab == 'Objects';

  /// The object that is open, or was last, as the wall has it.
  String get _openObject => path.startsWith('procedural/') ? '$path#$modelIndex' : path;

  /// Every object of [kind] at once.
  void showObjects(PackKind kind) {
    leaveScreen();
    setState(() {
      tab = 'Objects';
      wallUI.show(kind);
      mobileMenu = false;
      message = '';
    });
  }

  void selectObject(WallObject object) => setState(() => wallUI
    ..selecting = true
    ..toggle(object.key));

  void pressObject(WallObject object) {
    if (wallUI.selecting) return setState(() => wallUI.toggle(object.key));
    openObject(object.path, object.variant);
  }

  /// Opens the object [file] with one of its variants.
  void openObject(String file, [int? variant]) {
    openResource(file, section: 'Design');
    if (variant != null) setState(() => showVariant(file, variant));
  }

  /// Shows [variant] of the procedural object [file].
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

  Widget objectWall(double w, double h) {
    final _WallState ui = wallUI;
    final ObjectWall wall = ui.wall(index);
    ui.follow(wall, _openObject);
    final bool follows = tree.open == ui.kind;
    final List<WallObject> found = ui.listed(ui.found(wall), index, follows ? tree.type : '', byUse: follows && tree.byUse);
    final int files = <String>{for (final WallObject object in found) object.path}.length;
    final int size = ui.size ??= w < 500 ? 0 : 1;
    final bool wide = w >= 860;
    final int count = wall.countOf(ui.kind);
    final bool split = !wide && count > 0;
    final double body = math.max(1, h - _editorRow * (split ? 2 : 1));
    Widget line(List<Widget> children) => Container(
      height: _editorHeader,
      color: paint.editor,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      child: Row(spacing: 4, children: children),
    );
    final List<Widget> filters = <Widget>[
      Expanded(child: _wallSearch()),
      action(wall.foldersOf(ui.kind)[ui.folder]?.title ?? 'All folders', () => _chooseFolder(wall)),
    ];
    return stack(<Widget>[
      line(<Widget>[
        if (ui.selecting) ..._selectionTools(wall, found) else ...<Widget>[
          art(ui.kind.icon),
          label(ui.kind.title, bold: true),
          label(wide && files < found.length ? '$files  ·  ${counted(found.length, 'picture')}' : '$files', size: 12, muted: true),
          if (wide && count > 0) ...filters else const Spacer(),
          if (count > 0) ..._wallTools(found, size),
        ],
      ]),
      rule(),
      if (split) ...<Widget>[line(filters), rule()],
      if (count == 0)
        emptyKind(ui.kind, body)
      else if (found.isEmpty)
        SizedBox(height: body, child: inset(hint('No matches.')))
      else
        _objectRows(w, body, found, wallSizes[size]),
    ], gap: 0);
  }

  Widget _wallSearch() => searchBox(
    'Filter ${wallUI.kind.title.toLowerCase()}',
    wallUI.term,
    (String term) => setState(() => wallUI.search(term, wallUI.folder)),
  );

  void _showFolder(String? folder) => setState(() => wallUI.search(wallUI.term, folder));

  void _chooseFolder(ObjectWall wall) => pickChoice(
    'Object folders',
    wallUI.folder ?? '',
    Choices.of(<Choice>[
      Choice('', '${wall.countOf(wallUI.kind)}', null, 'All folders'),
      for (final WallFolder folder in wall.foldersOf(wallUI.kind).values) Choice(folder.path, '${folder.count}'),
    ]),
    (String folder) => _showFolder(folder.isEmpty ? null : folder),
  );

  List<Widget> _wallTools(List<WallObject> found, int size) {
    void resize(int next) => setState(() => wallUI.size = next);
    return <Widget>[
      tool('Select', found.isEmpty ? null : () => setState(() => wallUI.selecting = true)),
      tool('Smaller pictures', size == 0 ? null : () => resize(size - 1), icon: ArcaneIcon.zoomOut),
      tool('Larger pictures', size + 1 == wallSizes.length ? null : () => resize(size + 1), icon: ArcaneIcon.zoomIn),
      ?leafTool(found),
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
      ?leafTool(<WallObject>[for (final String key in ui.selected) ?wall[key]]),
      tool('Place', some ? placeSelected : null),
      tool('Delete', some ? deleteSelected : null),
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
      key: ui.rows.keyFor((ui.term, ui.kind, ui.folder)),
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
          (found, row, grid.columns, grid.card, active, picked, pack, widget.atlas),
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
    if (wallUI.selected.length == 1) {
      final WallObject only = wall[wallUI.selected.single]!;
      final Uint8List? file = wallUI.pictures.fileOf(pack, only);
      final bool several = only.variant != null && index.variantsOf(only.path) > 1;
      return placeObject(only.path, file == null ? null : objectUI.fixed(file).model, variant: several ? only.variant : null, single: several);
    }
    final List<String> keys = wall.placementKeys(wallUI.selected);
    selectAsset(
      'Place ${counted(wallUI.selected.length, 'object')}',
      <String>[...?index.byType['biomes'], ...?index.byType['regions']],
      '',
      (String owner) {
        change(() {
          history!.edit(placeObjects(pack, owner, keys));
          wallUI.stopSelecting();
        });
        locate(owner, <dynamic>['objects', (pack.read(owner)['objects'] as List<dynamic>).length - 1]);
      },
    );
  }
}
