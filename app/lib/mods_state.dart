part of 'studio.dart';

/// The mods and datapacks of the open project.
class _ModState {
  final ModStore? store;
  String draft;
  _ModState([this.store, this.draft = '']);

  /// Made with the first mod, by code that a browser loads later.
  ModShelf? shelf;

  /// Whether mods from storage are still missing, and when they are not.
  bool opening = false;
  Future<void> opened = Future<void>.value();

  /// By name. A new list after every change.
  List<ProjectMod> get all => shelf?.mods ?? const <ProjectMod>[];
  ProjectMod? at(String key) => all.where((ProjectMod mod) => mod.key == key).firstOrNull;

  /// The files that are read right now.
  final Set<String> reading = <String>{};

  /// What the connected server has. Null until somebody looks at the list.
  ServerMods? server;
  ServerFiles? asked;
  String problem = '';

  /// The land of the server, as the last mod that came from there needed it.
  KeptLand? land;

  final _LandList lands = _LandList();

  /// The catalog that the plugins came from.
  LiveCatalog? catalog;

  /// Made by the pages, which a browser loads later.
  _ModPages? pages;
}

Widget drawMods(State<Studio> studio, double w, double h) => (studio as _Studio)._modList(w, h);
void updateMod(State<Studio> studio, String key) => (studio as _Studio)._updateMod(studio.mods.at(key)!);
Widget drawMod(State<Studio> studio, String key, double w, double h) => (studio as _Studio)._modPage(key, w, h);
Future<void> readMods(State<Studio> studio, List<NamedFile> files) => (studio as _Studio)._addMods(files);
void removeMod(State<Studio> studio, String key) => (studio as _Studio)._removeMod(studio.mods.at(key)!);
Future<String> openMods(State<Studio> studio, String draft) => (studio as _Studio)._openStored(draft);

/// Mods have tabs like files. What a tab calls its file starts with this.
const String _modTab = 'mod:';

extension _Mods on _Studio {
  /// Whether Studio can show [file]: a file of the pack, its water, or the page of a mod.
  bool opens(String file) => pack.files.containsKey(file) || file == _waterTab || _isMod(file);

  /// The tab of a stored mod waits until the mod is read.
  bool _isMod(String file) =>
      file.startsWith(_modTab) && (mods.opening || mods.at(file.substring(_modTab.length)) != null);

  /// The name of a tab that is a mod.
  PackName? _modName(String file) => file.startsWith(_modTab)
      ? PackName(file, PackKind.mods, mods.at(file.substring(_modTab.length))?.name ?? words(file.substring(_modTab.length)))
      : null;

  Widget modList(double w, double h) => loadPart(_LaterPart.mods, h, () => mod_desk.drawMods(this, w, h), key: const ValueKey<String>('mods'));

  Widget modPage(double w, double h) {
    final String key = path.substring(_modTab.length);
    if (mods.at(key) == null) return _RegionLoader('Loading ${nameOf(path).title}…', h);
    return loadPart(_LaterPart.mods, h, () => mod_desk.drawMod(this, key, w, h), key: ValueKey<String>(path));
  }

  /// The list of mods with those that the server offers.
  void showMods() {
    leaveScreen();
    setState(() {
      tab = 'Mods';
      mobileMenu = false;
      message = '';
    });
    if (tree.open != PackKind.mods) openKind(PackKind.mods);
  }

  void pickModFolder() => run(() async {
    final NamedFile? folder = await host.chooseDatapackFolder!();
    if (mounted && folder != null) unawaited(bringMods(<NamedFile>[folder]));
  });

  /// What can be done with a mod. The code that does it is there as soon as one is listed.
  List<ArcaneMenuItem> modMenu(String key) => mods.at(key)?.stored == null
      ? const <ArcaneMenuItem>[]
      : <ArcaneMenuItem>[
          MenuItemAction(label: 'Update from a file', onSelect: () => mod_desk.updateMod(this, key)),
          const MenuItemSeparator(),
          MenuItemAction(label: 'Remove', destructive: true, onSelect: () => mod_desk.removeMod(this, key)),
        ];

  void pickMods() => run(() async {
    final List<NamedFile> files = await host.pickAll(const <String>['jar', 'zip']);
    if (mounted && files.isNotEmpty) unawaited(bringMods(files));
  });

  /// The plugins of a server are only there while the project follows it.
  void _leaveServer() {
    mods
      ..server = null
      ..asked = null
      ..catalog = null
      ..land = null
      ..problem = ''
      ..shelf?.plugins = const <ModContent>[];
    _useMods();
  }

  /// Takes the open mod out of the project. False for a plugin.
  bool deleteMod() {
    final ProjectMod? mod = mods.at(path.substring(_modTab.length));
    if (mod?.stored == null || !_LaterPart._here.contains(_LaterPart.mods)) return false;
    mod_desk.removeMod(this, mod!.key);
    return true;
  }

  /// Jars and archives with a datapack. A build is an archive only as a Schematic, which has an ending of its own.
  static bool isModFile(String name) => RegExp(r'\.(jar|zip)$', caseSensitive: false).hasMatch(name);

  Future<void> bringMods(List<NamedFile> files) async {
    try {
      await _LaterPart.mods._load();
      await mod_desk.readMods(this, files);
    } on AssetsUnavailable catch (error) {
      assetsFailed(error);
    }
  }

  void _useMods() {
    assets.useMods(mods.shelf?.contents ?? const <ModContent>[], mods.shelf?.media ?? const <String, Uint8List>{});
    // A new session is in place only after this call.
    scheduleMicrotask(() => _followLands().ignore());
  }

  /// The land that regions of the open project take from other dimensions, for every preview.
  Future<Uint8List?> _lendLand(String file) => previewLands.file(file);

  Future<Uint8List?> _landFile(String file) async {
    await _LaterPart.land._load();
    return land_desk.readLand(this, landIn(file));
  }

  /// Other mods and another server can have other land, and no file of the pack tells the previews.
  Future<void> _followLands() async {
    final PreviewLands lands = previewLands;
    if (!lands.used || !await lands.renew()) return;
    if (!mounted || history == null || !identical(lands, previewLands)) return;
    final (History next, Map<Pack, Pack> moved) = history!.reland(pack.lands + 1);
    final String told = message;
    change(() => _moveSteps(next, moved));
    if (told.isNotEmpty) setState(() => message = told);
  }

  /// Goes on with the steps of [next], where another pack stands for each earlier version.
  void _moveSteps(History next, Map<Pack, Pack> moved) {
    journal.carry(moved);
    mods.shelf?.carry(moved);
    history!.follow(next);
  }

  /// The mods of a new project, or those that its draft had.
  void _startMods({required bool stored}) {
    mods = _ModState(draftId == 'preview-check' ? null : host.mods, draftId);
    // Threads could still have the land that the mods of the last project gave.
    if (previewLands.used) sketches.stop();
    previewLands = PreviewLands(_landFile);
    _useMods();
    if (stored) unawaited(_openMods(mods));
  }

  /// A duplicate has the mods of the project it comes from.
  Future<void> copyMods(String from) async {
    final _ModState own = mods;
    bool all = false;
    try {
      all = await own.store?.copy(from, own.draft) ?? true;
    } on Object {
      // Told below, like a full disk.
    }
    await _openMods(own);
    if (!all && mounted && identical(own, mods)) setState(() => message = _noRoom);
  }

  static const String _noRoom = 'There is no room to store the mods of this project.';

  /// Most projects have no mods, and their browser does not load the code for them.
  Future<void> _openMods(_ModState own) async {
    final Completer<void> opened = Completer<void>();
    own
      ..opening = true
      ..opened = opened.future;
    String problem = '';
    try {
      final String draft = own.draft;
      if (await own.store?.holds(draft) ?? false) {
        await _LaterPart.mods._load();
        if (mounted && identical(own, mods)) problem = await mod_desk.openMods(this, draft);
      }
    } on AssetsUnavailable catch (error) {
      problem = '$error';
    } on Object {
      problem = 'The mods of this project could not be read.';
    }
    own.opening = false;
    opened.complete();
    if (!mounted || !identical(own, mods)) return;
    if (problem.isNotEmpty) message = problem;
    _modsChanged();
  }

  /// Everything that knows the mods learns about a change, and the tabs of a mod that is gone close.
  void _modsChanged() {
    _useMods();
    setState(() {
      forgetEditors(editors.keys.where((String file) => !opens(file)).toSet());
      leaveGone();
    });
  }

  /// Leaves the page of a file or mod that is gone.
  void leaveGone() {
    if (opens(path)) return;
    if (tab == 'Resources' && path.startsWith(_modTab)) tab = 'Mods';
    path = pack.dimension;
    crumbs.clear();
  }

  /// Undo brings a removed mod back.
  void _followMods() {
    if (history != null && (mods.shelf?.follow(history!) ?? false)) _useMods();
  }

  Future<void> _moveMods(String draft) async {
    final _ModState own = mods;
    if (own.draft == draft) return;
    own.draft = draft;
    await own.opened;
    if (!(await own.shelf?.move(draft) ?? true) && mounted && identical(own, mods)) setState(() => message = _noRoom);
  }
}
