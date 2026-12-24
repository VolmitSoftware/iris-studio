part of 'studio.dart';

/// A view whose app data arrives when it is first shown.
class _Loaded extends StatefulWidget {
  final Future<void> Function() load;
  final Widget Function() child;
  final String status;
  final double height;
  final void Function()? reload;
  const _Loaded(this.status, this.height, this.load, this.child, {this.reload, super.key});
  @override
  State<_Loaded> createState() => _LoadedState();
}

class _LoadedState extends State<_Loaded> {
  bool _ready = false;
  String? _problem;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      await widget.load();
      if (mounted) setState(() => _ready = true);
    } catch (error) {
      if (mounted) setState(() => _problem = '$error');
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
        ], gap: 9);
}

extension _Loading on _Studio {
  /// Cached pictures show the old block images, or a noise field that was flat.
  void assetsChanged() {
    if (!mounted) return;
    final bool images = !identical(_drawnAtlas, widget.atlas);
    final bool fields = _drawnNoise != noiseAtlas.revision;
    _drawnAtlas = widget.atlas;
    _drawnNoise = noiseAtlas.revision;
    setState(() {
      if (images) {
        thumbnails.clear();
        objectUI._icons.clear();
        jigUI
          ..previews.clear()
          ..templates.clear();
        designer.icons.clear();
        wizardUI.visual = null;
      }
      if (!fields || history == null) return;
      mapCache.clear();
      for (final LiveRegion? region in <LiveRegion?>[live, explorer]) {
        region?.follow(pack, seed, cx, cz, link: previewLink, force: true);
      }
    });
    if (fields && history != null && draft == null && tab == 'Maps' && _tiles.containsKey(view)) {
      renderMap(force: true);
    }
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
