part of 'studio.dart';

/// A view whose app data arrives when it is first shown.
class _Loaded extends StatefulWidget {
  final Future<void> Function() load;
  final Widget Function() child;
  final String status;
  final double height;
  final void Function()? reload;

  /// The data is there already.
  final bool ready;

  /// What shows under the status until then.
  final Widget Function()? below;
  const _Loaded(this.status, this.height, this.load, this.child, {this.reload, this.ready = false, this.below, super.key});
  @override
  State<_Loaded> createState() => _LoadedState();
}

class _LoadedState extends State<_Loaded> {
  late bool _ready = widget.ready;
  String? _problem;

  @override
  void initState() {
    super.initState();
    if (!_ready) unawaited(_load());
  }

  Future<void> _load() async {
    try {
      await widget.load();
      if (mounted) setState(() => _ready = true);
    } catch (error) {
      if (mounted) setState(() => _problem = problemText(error));
    }
  }

  @override
  Widget build(BuildContext context) => _ready
      ? widget.child()
      : stack(<Widget>[
          _RegionLoader(_problem ?? widget.status, widget.height, failed: _problem != null),
          if (_problem != null)
            if (widget.reload case final void Function() reload?)
              Center(child: action('Reload', reload)),
          ?widget.below?.call(),
        ], gap: 9);
}

/// A part of Studio that the browser fetches when somebody first opens it.
enum _LaterPart {
  noise,
  leaves,
  chests,
  doors,
  objects,
  speed,
  images,
  recipes,
  water,
  mods,
  land;

  static final Set<_LaterPart> _here = <_LaterPart>{};

  Future<void> _load() async {
    try {
      await switch (this) {
        noise => noise_desk.loadLibrary(),
        leaves => leaf_desk.loadLibrary(),
        chests => loot_desk.loadLibrary(),
        doors => door_desk.loadLibrary(),
        objects => area_desk.loadLibrary(),
        speed => speed_desk.loadLibrary(),
        images => image_desk.loadLibrary(),
        recipes => recipe_desk.loadLibrary(),
        water => water_desk.loadLibrary(),
        mods => mod_desk.loadLibrary(),
        land => land_desk.loadLibrary(),
      }.timeout(const Duration(seconds: 20));
      _here.add(this);
    } on Object catch (error) {
      throw AssetsUnavailable(name, error);
    }
  }
}

extension _Loading on _Studio {
  /// Two parts in the same place of the page load one after the other, so each one keeps its own state.
  Widget loadPart(_LaterPart part, double height, Widget Function() child, {Widget Function()? below, Key? key}) =>
      _Loaded('Loading ${part.name}…', height, part._load, child, reload: host.reload, ready: _LaterPart._here.contains(part), below: below, key: key ?? ValueKey<_LaterPart>(part));

  /// Cached pictures show the old block images.
  void assetsChanged() {
    if (!mounted) return;
    if (folderLink?._described case (_, final String? server) when server != assets.server?.digest) followFolder();
    final bool images = !identical(_drawnAtlas, widget.atlas);
    _drawnAtlas = widget.atlas;
    if (dialog != null && dialogName == 'Block textures unavailable' && !busy && assets.mediaProblem == null) closePanel();
    setState(() {
      if (!images) return;
      thumbnails.clear();
      packPictures.useNewBlocks();
      viewPictures.useNewBlocks();
      wizardUI.visual = null;
    });
  }

  /// The first frame of a scene would hold up the page around it.
  Widget scene(Widget view, double height) =>
      host.page == null ? view : _Later(() => view, height: height);

  void assetsFailed([Object? error]) {
    if (mounted) setState(() => message = AssetsUnavailable.text);
  }

  void texturesPanel() {
    String? problem;
    void load(Future<void> Function() source) => run(() async {
      final Object? view = dialog;
      problem = null;
      try {
        await source();
        if (mounted && dialog == view && assets.mediaProblem == null) closePanel();
      } on MediaProblem catch (error) {
        problem = error.message;
      }
    });
    panel('Block textures unavailable', (double w, double h) => stack(<Widget>[
      if (busy)
        _RegionLoader('Loading Minecraft Java $minecraftVersion textures', 96)
      else
        hint(problem ?? assets.mediaProblem ?? ''),
      bar(<Widget>[
        if (host.chooseTextures case final Future<StudioMedia?> Function() choose?)
          action('Choose resource pack', busy ? null : () => load(() async {
            final StudioMedia? chosen = await choose();
            if (chosen != null) assets.useMedia(chosen);
          }), primary: true),
        action('Retry', busy ? null : () => load(assets.media)),
      ]),
    ], gap: 10));
  }
}

/// Builds a part in a turn of its own, so a weak computer shows the frame
/// around it first and answers in between.
class _Later extends StatefulWidget {
  final Widget Function() part;
  final double height;
  const _Later(this.part, {this.height = 0});
  @override
  State<_Later> createState() => _LaterState();
}

class _LaterState extends State<_Later> {
  bool _open = false;

  @override
  void initState() {
    super.initState();
    unawaited(_wait());
  }

  Future<void> _wait() async {
    await nextTurn();
    if (mounted) setState(() => _open = true);
  }

  @override
  Widget build(BuildContext context) => _open ? widget.part() : SizedBox(height: widget.height);
}
