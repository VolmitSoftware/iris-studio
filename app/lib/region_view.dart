part of 'studio.dart';

/// The settled cube from Iris Studio's LoadingAnimation, in the active accent.
class _RegionLoader extends StatelessWidget {
  final String status;
  final double height;
  final bool failed;
  const _RegionLoader(this.status, this.height, {this.failed = false});
  static final _icons = <int, Pixels>{};
  static Pixels cube(int color) => _icons.putIfAbsent(color, () {
    final image = Pixels(112, 128);
    for (int j = 0; j < 128; j++) {
      for (int i = 0; i < 112; i++) {
        final x = (i + .5 - 56) / 55.4256, y = (j + .5 - 64) / 32;
        if (x.abs() > 1 || y.abs() > 2 - x.abs()) continue;
        final light = y <= -x.abs()
            ? 1.0
            : x > 0
            ? .78
            : .6;
        int channel(int shift) => (((color >> shift) & 255) * light).round();
        image.rgba[j * 112 + i] = Pixels.channels(channel(16), channel(8), channel(0));
      }
    }
    return image;
  });
  @override
  Widget build(BuildContext context) => SizedBox(
    height: height,
    child: Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.center,
        spacing: 10,
        children: [
          if (height >= 64)
            if (failed)
              Icon.catalogue(ArcaneIcon.octagonAlert, size: IconSize.sm, tint: StudioColors(context.isDark).problem)
            else
              picture(
                cube(StudioColors(context.isDark).palette.accent),
                width: 28,
                height: 32,
                alt: 'Loading',
              ),
          Tooltip(
            message: status,
            child: label(status, muted: !failed, size: 12, color: failed ? StudioColors(context.isDark).problem : null, lines: failed && height >= 120 ? 4 : 1),
          ),
        ],
      ),
    ),
  );
}

extension _Regions on _Studio {
  Widget _cavityLegend(RegionVolume area, {bool fluidsOnly = false}) => !area.hasOpenings
    ? hint(fluidsOnly
        ? 'No enclosed water or lava in the loaded terrain.'
        : 'No enclosed air or fluid in the loaded terrain.')
    : bar([
        for (final cell in [if (!fluidsOnly) CaveCell.open, CaveCell.water, CaveCell.lava])
          Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 5,
            children: [swatch(cell.rgb), label(cell.title, size: 11)],
          ),
      ]);

  Widget regionExplorer(double width, double height, {bool caves = false}) {
    final session = explorer ??= LiveRegion(host, refresh, sketches);
    session.follow(pack, seed, cx, cz, link: previewLink);
    heardRegion(regionView, session);
    final input = session.input!;
    final RegionGrid grid = regionGrid;
    final int x = grid.at(input.x * 16), z = grid.at(input.z * 16);
    final area = caves ? session.cavities : session.area;
    final name = caves ? _caveWindow : _worldWindow;
    final extraRows = width < 420
        ? 2
        : width < 820
        ? 1
        : 0;
    final String? error = session.error;
    final double room = height - 138 - extraRows * 36 - (caves ? 26 : 0);
    final double trouble = error == null || area == null ? 0 : problemHeight(error, session.problem, room) + 8;
    final viewportHeight = math.max(100.0, room - trouble);
    void move(int rx, int rz) => setState(() {
      cx = grid.chunk(rx.clamp(-58594, 58593));
      cz = grid.chunk(rz.clamp(-58594, 58593));
      numbers.remove('Region X');
      numbers.remove('Region Z');
    });
    Widget coordinate(
      String name,
      int value,
      void Function(int) write, {
      bool world = false,
    }) => Container(
      width: world ? 184 : 120,
      padding: const EdgeInsets.only(right: 8),
      child: inspectorField(
        name,
        value,
        (v) => write(v as int),
        title: world ? 'Seed' : name.split(' ').last,
        width: world ? 34 : 14,
        min: world ? null : -58594,
        max: world ? null : 58593,
      ),
    );
    return inset(
      stack([
        bar([
          Padding(
            padding: const EdgeInsets.only(right: 10),
            child: label('Region', bold: true),
          ),
          coordinate('Region X', x, (v) => move(v, z)),
          coordinate('Region Z', z, (v) => move(x, v)),
          coordinate(
            'World seed',
            seed,
            (v) => setState(() {
              seed = v;
              numbers.remove('World seed');
            }),
            world: true,
          ),
          tool('West region', () => move(x - 1, z), icon: ArcaneIcon.arrowLeft),
          tool('North region', () => move(x, z - 1), icon: ArcaneIcon.arrowUp),
          tool(
            'South region',
            () => move(x, z + 1),
            icon: ArcaneIcon.arrowDown,
          ),
          tool(
            'East region',
            () => move(x + 1, z),
            icon: ArcaneIcon.arrowRight,
          ),
          tool('Rivers in this region', showRivers,
              icon: ArcaneIcon.waves),
          tool(
            'Refresh region',
            () => setState(
              () => session.follow(
                pack,
                seed,
                cx,
                cz,
                link: previewLink,
                force: true,
              ),
            ),
            icon: ArcaneIcon.refreshCw,
          ),
          if (width >= 520)
            tool(
              'Live region',
              toggleLive,
              active: live != null,
              icon: ArcaneIcon.panelRight,
              tip: live == null
                  ? 'Keep a live region beside the editor'
                  : 'Close live region',
            ),
        ], gap: 4),
        rule(),
        if (error != null)
          problemLine(error, session.problem, room: area == null ? viewportHeight : trouble - 8),
        if (area != null)
          _TerrainView(
            key: ValueKey((name, caves)),
            area: area,
            live: session,
            atlas: widget.atlas,
            height: viewportHeight,
            caption: '',
            example: false,
            pick: pickSpot,
            save: saveAs('r.${area.regionX}.${area.regionZ}${caves ? "-caves" : ""}'),
          )
        else if (error == null)
          _RegionLoader(session.status, viewportHeight + 40),
        if (caves && area != null) _cavityLegend(area),
        Tooltip(
          message: session.status,
          child: label(
            '${grid.name(x, z)}   ·   512 × 512 blocks${area == null ? "" : "   ·   ${session.status}"}',
            size: 12,
            muted: true,
          ),
        ),
      ], gap: 8),
    );
  }

  void generateArea() {
    final int x = regionGrid.start(cx), z = regionGrid.start(cz), worldSeed = seed;
    final Pack source = pack;
    void receive(RegionStep step) {
      generatedArea = (step, worldSeed);
      regionMode = true;
    }

    generateView<RegionStep>((Report report) async {
      report('Loading terrain');
      final int id = _requestId;
      final PreviewLink? link = previewLink;
      final RegionIntake chunks = RegionIntake.open(x, z, null);
      try {
        return await joinRegion(
          chunks,
          (RegionTake take) => link == null
              ? host.generateRegion(source, worldSeed, x, z, take)
              : link.liveRegion(source, worldSeed, x, z, take),
          active: () => mounted && _requestId == id && history?.current == source,
          show: (RegionStep step) {
            report(step.progress, (step.land + step.complete) / (2 * RegionStream.chunks));
            setState(() => receive(step));
          },
        );
      } finally {
        chunks.close();
      }
    }, receive);
  }

  Widget regionalView(
    RegionVolume area,
    double height,
    int worldSeed,
    String name, {
    int? level,
    bool example = false,
    _StillPicture? still,
    Key? key,
  }) => _TerrainView(
    key: key,
    still: still,
    area: area,
    atlas: widget.atlas,
    height: height,
    initial: level,
    example: example,
    caption:
        'Seed $worldSeed   /   Region ${area.regionX}, ${area.regionZ}   /   512 × 512 blocks',
    save: saveAs('$name-r.${area.regionX}.${area.regionZ}'),
  );

  Widget chunkView(
    Chunk scene,
    double height,
    String name, {
    int? level,
    bool example = false,
  }) => _TerrainView(
    chunk: scene,
    atlas: widget.atlas,
    height: height,
    initial: level,
    example: example,
    caption: example
        ? 'Seed ${scene.seed}   /   Chunk ${scene.x}, ${scene.z}'
        : '',
    save: saveAs('$name-${scene.x}-${scene.z}'),
  );
}

/// Everything a frame depends on besides its size.
typedef _Aim = ({
  RegionRenderer region,
  SliceBox? bounds,
  SliceBox? pivot,
  OrbitAnchor? anchor,
  double yaw,
  double pitch,
  bool perspective,
  String? highlight,
});

/// How every 3D view shows its blocks, since a person chooses it once for all of them.
abstract final class _Projection {
  static bool perspective = false;

  /// Remembers a choice for the next start.
  static void Function(bool perspective)? keep;
  static final Set<_TerrainState> _views = <_TerrainState>{};

  static void show(bool value) {
    if (perspective == value) return;
    perspective = value;
    for (final _TerrainState view in _views) {
      unawaited(view._project());
    }
  }

  static void toggle() {
    show(!perspective);
    keep?.call(perspective);
  }
}

/// The renderer and last full frame of a volume, object or chunk.
class _Kept {
  final Atlas atlas;
  final RegionRenderer region;
  _Aim? view;
  Pixels? frame;

  /// What the GPU shows or showed last. Its picture is only fit to bridge the
  /// time until the next frame.
  LiveCamera? live;
  _Kept(this.atlas, this.region);
}

RegionOrbit _frozen(RegionOrbit scene) => RegionOrbit(scene.region)
  ..yaw = scene.yaw
  ..pitch = scene.pitch
  ..perspective = scene.perspective
  ..bounds = scene.bounds
  ..pivot = scene.pivot
  ..anchor = scene.anchor
  ..highlight = scene.highlight;

/// Gets the line of sight of a click, and what a cut leaves of the blocks.
typedef _Aiming = void Function(Sight sight, SliceBox? cut);

class _TerrainView extends StatefulWidget {
  final _StillPicture? still;
  final Widget? dock;
  final Model? model;
  final bool minimal;
  final String? highlight;
  final LiveRegion? live;
  final bool sideView;
  final SliceCamera? savedCamera;
  final void Function(SliceCamera)? saveCamera;
  final RegionVolume? area;
  final Chunk? chunk;
  final Atlas atlas;
  final double height;
  final String caption;
  final int? initial;
  final bool example;
  final _SaveView save;

  /// Blocks that Studio made up without Iris. A [live] region knows this itself.
  final bool sketch;

  /// Set in a panel that opens to save a picture.
  final void Function()? close;

  /// Gets the block under a click.
  final void Function(int x, int z)? pick;
  final _Aiming? aim;

  /// The [model] without what a tool drew into it, for downloads of a part.
  final Model? plain;

  const _TerrainView({
    super.key,
    this.still,
    this.model,
    this.minimal = false,
    this.highlight,
    this.live,
    this.sideView = false,
    this.savedCamera,
    this.saveCamera,
    this.dock,
    this.area,
    this.chunk,
    required this.atlas,
    required this.height,
    required this.caption,
    this.initial,
    required this.example,
    required this.save,
    this.sketch = false,
    this.close,
    this.pick,
    this.aim,
    this.plain,
  }) : assert(model != null || (area == null) != (chunk == null));
  @override
  State<_TerrainView> createState() => still == null ? _TerrainState() : _GalleryState();
}

class _TerrainState extends State<_TerrainView> {
  RegionOrbit? orbit;
  RegionWalk? walking;
  bool placing = false;
  String? walkError;
  void enterWalk([double? u, double? v]) {
    final scene = orbit!;
    if (!scene.region.solid) {
      unawaited(scene.region.solidify().then((_) {
        if (mounted && identical(orbit, scene) && walking == null) enterWalk(u, v);
      }));
      return;
    }
    final prior = scene.anchor;
    OrbitAnchor? hit;
    if (u != null && v != null) {
      scene.grab(u * scene.width, v * scene.height, math.max(1.0, zoom));
      hit = scene.anchor;
      scene.anchor = prior;
      if (identical(hit, prior)) {
        setState(() => walkError = 'Click a visible block');
        return;
      }
    }
    final player = RegionWalk(scene);
    if (!player.spawn(hit: hit)) {
      setState(() => walkError = 'No floor here · Pick another block');
      return;
    }
    stop();
    setState(() {
      walking = player;
      placing = false;
      walkError = null;
    });
  }

  void exitWalk() {
    walking = null;
    _whole();
    _lens?.fit();
    fit++;
    refreshFrame();
  }

  RegionRenderer? region, _held;
  late Pixels frame, base;

  /// The size of the frame in [base]. Null for a section or no picture at all.
  (int, int)? _baseSize;
  final _Glances _glances = _Glances();
  PaintPace? _pace;
  List<(double, double)>? _turns;
  Timer? pending, settle, focusTimer;
  TerrainPatch? patch;
  _Aim? _patchView;
  int focusId = 0, _frameId = 0;
  // A stale base still shows the camera from before the patch over it.
  bool _baseStale = false, _finishing = false, _again = false, _relabel = false;
  final _Parts _parts = _Parts();
  bool _wasClipped = false;
  late final _GpuView gpu = _GpuView(_staged);
  LiveCamera? _shown;
  final Map<Ruler, Pixels> _rulers = <Ruler, Pixels>{};

  // Entries go when their volume does, so a preview mounted again with the
  // same camera starts from the frame it ended with.
  static final Expando<_Kept> _frames = Expando<_Kept>();
  _Kept get _kept {
    final Object source = widget.model ?? widget.area ?? widget.chunk!;
    final _Kept? known = _frames[source];
    if (known != null && identical(known.atlas, widget.atlas)) return known;
    final Model? model = widget.model;
    final RegionVolume area = model != null
        ? RegionVolume.model(model)
        : widget.area ?? RegionVolume.chunk(widget.chunk!);
    return _frames[source] = _Kept(widget.atlas, area.renderer(widget.atlas));
  }

  TerrainLens? _lens;

  _Aim _aimed(RegionOrbit scene) => (
    region: scene.region,
    bounds: scene.bounds,
    pivot: scene.pivot,
    anchor: scene.anchor,
    yaw: scene.yaw,
    pitch: scene.pitch,
    perspective: scene.perspective,
    highlight: scene.highlight,
  );

  ({double w, double h, double dx, double dy, double ratio})? camera;
  int? plane;
  late SliceBox limits = region?.area.limits ?? widget.chunk!.limits;
  late SliceBox bounds = limits.withCut('Y', widget.initial);
  final _bottomHandles = <String>{};
  bool get lower => !section && _bottomHandles.contains(axis);
  set lower(bool value) {
    if (value) {
      _bottomHandles.add(axis);
    } else {
      _bottomHandles.remove(axis);
    }
  }

  int fit = 0;
  double zoom = 1;

  /// The host goes back to the whole frame.
  void _whole() {
    zoom = 1;
    if (camera case (w: final double w, h: final double h, dx: _, dy: _, ratio: final double ratio)) {
      camera = (w: w, h: h, dx: 0, dy: 0, ratio: ratio);
    }
  }

  String? input;
  String axis = 'Y';
  bool section = false;
  bool get caves => widget.area?.diagnosticColors != null;
  int get floor => limits.along(axis).$1;
  int get top => limits.along(axis).$2;
  SliceRange get range => bounds.along(axis);
  int get level => section
      ? plane!
      : lower
      ? range.$1
      : range.$2;
  double pointerOffset = 0;
  (String, SliceRange, double)? shifting;
  bool get clipped => bounds != limits;

  void chooseAxis(String direction) {
    if (axis == direction) return;
    axis = direction;
    input = null;
    if (section) {
      plane = sectionStart;
      refreshFrame();
    } else {
      remember();
      setState(() {});
    }
  }

  void surface() {
    if (section) {
      plane = sectionStart;
    } else {
      _bottomHandles.clear();
      bounds = limits;
      orbit?.anchor = null;
      orbit?.pivot = null;
    }
    lower = false;
    input = null;
    refreshFrame();
  }

  void fitSelection() {
    orbit?.anchor = null;
    orbit?.pivot = clipped ? bounds : null;
    _whole();
    fit++;
    refreshFrame();
  }

  void remember() {
    final live = widget.live;
    if (region == null || live == null && widget.saveCamera == null) return;
    final saved = SliceCamera(
      yaw: orbit?.yaw ?? 0.0,
      pitch: orbit?.pitch ?? 0.0,
      bounds: bounds,
      limits: limits,
      pivot: orbit?.pivot,
      anchor: orbit?.anchor,
      axis: axis,
      section: section,
      level: plane,
      x: region!.area.x,
      z: region!.area.z,
    );
    widget.saveCamera?.call(saved);
    if (live == null) return;
    if (widget.sideView) {
      live.sideCamera = saved;
    } else if (caves) {
      live.caveSlice = saved;
    } else {
      live.terrainSlice = saved;
    }
  }

  @override
  void initState() {
    super.initState();
    _Projection._views.add(this);
    reset();
  }

  /// Takes the chosen projection. What is in the middle of a close view stays there.
  Future<void> _project() async {
    final RegionOrbit scene = orbit!..hold();
    final ({double w, double h, double dx, double dy, double ratio})? view = camera;
    final bool flat = section || walking != null;
    final RegionCrop? shown = view == null || zoom <= 1 || flat
        ? null
        : RegionCrop.visible(scene.lens(), view.w, view.h, zoom, view.dx, view.dy, 1, pad: false, least: 0);
    if (shown != null) {
      final double u = shown.left + shown.width / 2, v = shown.top + shown.height / 2;
      scene.region.shared ? await scene.grabShared(u, v, zoom) : scene.grab(u, v, zoom);
      if (!mounted || !identical(orbit, scene)) return;
    }
    scene.perspective = _Projection.perspective;
    flat ? setState(() {}) : refreshFrame();
  }

  @override
  void didUpdateWidget(_TerrainView oldWidget) {
    super.didUpdateWidget(oldWidget);
    final bool same = widget.area == oldWidget.area &&
        widget.model == oldWidget.model &&
        widget.chunk == oldWidget.chunk;
    if (!same || widget.atlas != oldWidget.atlas) {
      reset(
        cut: widget.initial != oldWidget.initial && bounds == limits.withCut('Y', oldWidget.initial) ? widget.initial : null,
        hold:
            same ||
            oldWidget.still != null ||
            widget.model != null ||
            caves ||
            widget.live != null && widget.live == oldWidget.live,
      );
    } else if (widget.initial != oldWidget.initial && widget.initial != null) {
      if (!section) bounds = bounds.withCut('Y', widget.initial);
      _renew();
    } else if (widget.highlight != oldWidget.highlight) {
      orbit?.highlight = widget.highlight;
      _renew();
    }
  }

  /// New content under the same camera. The last picture stays until it is drawn.
  void _renew() {
    if (walking != null) return;
    if (section) {
      stop();
      draw(false);
    } else {
      _halt();
      unawaited(_finish());
    }
  }

  /// Other threads keep the volume while a view shows it.
  void _hold(RegionRenderer? next) {
    if (identical(next, _held)) return;
    next?.hold();
    _held?.release();
    _held = next;
  }

  /// The view of new content. A [cut] replaces the one that is held.
  void reset({bool hold = false, int? cut}) {
    final bool first = region == null;
    _halt();
    final _Kept kept = _kept;
    final RegionVolume area = kept.region.area;
    if (hold &&
        region != null &&
        (region!.area.x != area.x || region!.area.z != area.z)) {
      hold = false;
    }
    if (!hold) {
      patch = null;
      walking = null;
      placing = false;
      walkError = null;
    }
    region = kept.region;
    _hold(region);
    final LiveRegion? live = widget.live;
    // Unfinished land grows under a moving camera. Everything else starts sharp.
    if (!hold || live == null) {
      _pace = null;
      gpu.retry();
    }
    _lens = live?.lenses.putIfAbsent(
      widget.sideView ? 'side' : caves ? 'caves' : 'land',
      TerrainLens.new,
    );
    final next = area.limits;
    final saved =
        widget.savedCamera ??
        (widget.sideView
            ? widget.live?.sideCamera
            : caves
            ? widget.live?.caveSlice
            : widget.live?.terrainSlice);
    SliceBox? pivot;
    if (hold) {
      bounds = cut == null ? bounds.adapt(limits, next) : next.withCut('Y', cut);
      final SliceBox? shown = widget.live == null ? orbit?.pivot : orbit?.framed;
      pivot = shown?.adapt(limits, next);
    } else {
      zoom = 1;
      camera = null;
      axis = 'Y';
      _bottomHandles.clear();
      section = false;
      plane = null;
      bounds = next.withCut('Y', widget.initial);
      if (saved != null && saved.x == area.x && saved.z == area.z) {
        axis = saved.axis;
        section = saved.section;
        plane = saved.level;
        bounds = saved.bounds.adapt(saved.limits, next);
        pivot = saved.pivot?.adapt(saved.limits, next);
      } else {
        _lens?.fit();
        // The first look at a cut model is at what is left of it.
        if (widget.model != null && bounds != next) pivot = bounds;
      }
    }
    limits = next;
    if (section) plane = (plane ?? sectionStart).clamp(floor, top);
    input = null;
    final scene = RegionOrbit(region!)
      ..perspective = _Projection.perspective
      ..highlight = widget.highlight
      ..pivot = pivot;
    if (hold && orbit != null) {
      // The frame of other content can have another size around the same middle.
      if (orbit!.anchor case final OrbitAnchor hit?) {
        scene.anchor = (
          x: hit.x,
          y: hit.y,
          z: hit.z,
          u: hit.u + (scene.width - orbit!.width) / 2,
          v: hit.v + (scene.height - orbit!.height) / 2,
        );
      }
      scene.yaw = orbit!.yaw;
      scene.pitch = orbit!.pitch;
    } else if (saved != null) {
      if (saved.x == area.x && saved.z == area.z) scene.anchor = saved.anchor;
      scene.yaw = saved.yaw;
      scene.pitch = saved.pitch;
    }
    orbit = scene;
    scene.bounds = bounds;
    // A camera that nobody moved makes room for higher land.
    if (hold && widget.live != null && zoom == 1 && scene.anchor == null && scene.cropped) scene.pivot = null;
    if (walking case final previous?) {
      walking = RegionWalk(scene)..resume(previous);
    }
    if (walking != null) return;
    _aim();
    if (section) {
      draw(false);
      return;
    }
    final _Aim view = _aimed(scene);
    if (kept.frame case final Pixels known? when kept.view == view) {
      _present(view, known);
    } else if (_shownBy(kept.live, view) case final Pixels last?) {
      _coarse(last);
    } else if (first) {
      sketch();
    }
    unawaited(_finish());
  }

  void stopFocus() {
    focusTimer?.cancel();
    focusId++;
  }

  /// Pictures from this thread hold up input, so they start small.
  PaintPace get pace => _pace ??= PaintPace(region!.shared ? RegionCrop.most : 220000);

  /// What the view shows, as sharp as its screen. Null when the whole frame has it
  /// and is sharp enough.
  RegionCrop? _sharp({required bool pad}) {
    final ({double w, double h, double dx, double dy, double ratio})? view = camera;
    return view == null
        ? null
        : RegionCrop.visible(orbit!.lens(), view.w, view.h, zoom, view.dx, view.dy, view.ratio, pad: pad);
  }

  bool _framed(RegionCrop part) => part.framed(orbit!.width, orbit!.height);

  /// Whether the view shows land outside of the frame.
  bool get _beyond => switch (_sharp(pad: false)) { final RegionCrop seen => !_framed(seen), null => false };

  /// What the view shows, as sharp as a moving picture can be. Null for the whole frame.
  RegionCrop? get _quick {
    final RegionCrop? seen = _sharp(pad: false), part = seen?.within(pace.budget);
    return part != null && part.scale < 1 && _framed(seen!) ? null : part;
  }

  /// Whether the picture has what the view shows at the current zoom and pan,
  /// as sharp as a moving one can be.
  bool get _covered {
    final RegionCrop? seen = _quick;
    return seen == null ? !_baseStale : patch?.bounds.contains(seen) == true;
  }

  /// What a moving picture of [view] shows. A pan needs the border around it.
  RegionCrop? _moving(_Aim view) {
    final RegionCrop? wide = view == _patchView || view == _kept.view ? _sharp(pad: true) : null;
    return wide != null && wide.pixels <= pace.budget ? wide : _quick;
  }

  void viewport(
    double w,
    double h,
    double scale,
    double dx,
    double dy,
    double ratio,
  ) {
    if (!mounted) return;
    zoom = scale;
    camera = (w: w, h: h, dx: dx, dy: dy, ratio: ratio);
    if (gpu.camera != null) return;
    // A pan paints right away where that does not hold up input.
    final bool behind = (region!.shared || _baseStale || !gpu.waits && _beyond) && !_covered;
    if (behind && walking == null && !section && frame != _unpainted) {
      _move();
    } else {
      focus();
    }
  }

  void focus() {
    focusTimer?.cancel();
    final request = ++focusId;
    if (section ||
        camera == null ||
        orbit == null ||
        walking != null ||
        settle?.isActive == true ||
        pending != null ||
        _finishing) {
      return;
    }
    final RegionCrop? visible = _sharp(pad: false);
    if (visible == null || patch?.bounds.contains(visible) == true) return;
    final RegionCrop crop = _sharp(pad: true)!;
    focusTimer = Timer(const Duration(milliseconds: 105), () async {
      bool active() => mounted && focusId == request;
      final RegionOrbit scene = orbit!;
      final Pixels? pixels = await scene.refine(null, crop, active);
      if (!active() || pixels == null) return;
      _patchView = _aimed(scene);
      patch = _part(crop, pixels);
      display?.show();
    });
  }

  /// Drops every queued and unfinished frame.
  void _halt() {
    stopFocus();
    pending?.cancel();
    pending = null;
    settle?.cancel();
    _frameId++;
    _again = false;
    _glances.drop();
  }

  void stop() {
    _halt();
    patch = null;
  }

  @override
  void dispose() {
    _Projection._views.remove(this);
    stop();
    gpu.close();
    _hold(null);
    super.dispose();
  }

  int get sectionStart =>
      axis == 'Y' ? region!.area.busiestLayer : (floor + top) ~/ 2;

  void showSection(bool flat) {
    if (section == flat) return;
    section = flat;
    _whole();
    lower = false;
    if (section) plane = sectionStart;
    refreshFrame();
  }

  /// Points the camera at the current bounds.
  RegionOrbit _aim() {
    final RegionOrbit scene = orbit!..cut(bounds);
    if (widget.chunk case final sample?
        when scene.pivot == null ||
            !clipped ||
            bounds.x == limits.x && bounds.z == limits.z) {
      final peak =
          List.generate(
            256,
            (i) => sample.surface(i, bounds.y.$2),
          ).reduce(math.max) +
          sample.minY;
      scene.pivot = limits.withRange('Y', (peak - 23, peak + 3));
    }
    return scene;
  }

  /// The first picture of a volume. Other threads have the full one at once.
  void sketch() => _coarse(region!.shared ? _unpainted : orbit!.render(shrink: region!.area.width > 128 ? 3 : 1));

  Future<void> _glance(bool Function() active) async {
    final RegionOrbit scene = _aim();
    final _Aim view = _aimed(scene);
    final RegionCrop? crop = _moving(view);
    final Pixels? image = await scene.glance(crop, active, pace);
    if (image == null || !active()) return;
    _lay(view, crop, image);
    _repaint();
  }

  TerrainPatch _part(RegionCrop crop, Pixels image) =>
      (width: orbit!.width, height: orbit!.height, bounds: crop, pixels: image);

  void _lay(_Aim view, RegionCrop? crop, Pixels image) => crop == null ? _coarse(image) : _close(view, _part(crop, image));

  void draw(bool dragging) {
    remember();
    if (section) {
      _coarse(region!.section(axis, level, bounds: bounds));
      return;
    }
    final RegionOrbit scene = _aim();
    if (gpu.show(scene, moving: dragging)) return _live(dragging);
    if (dragging && region!.shared) return unawaited(_glances.ask(_glance));
    final _Kept kept = _kept;
    final _Aim view = _aimed(scene);
    if (dragging) {
      final RegionCrop? crop = _moving(view);
      return _lay(view, crop, scene.move(crop, pace));
    }
    _present(view, kept.view == view ? kept.frame! : scene.render());
    focus();
  }

  /// A moving camera close by only draws what the view shows.
  void _close(_Aim view, TerrainPatch near) {
    gpu.camera = null;
    patch = near;
    _patchView = view;
    _baseStale = true;
    // A base of another size would stick out from under the patch.
    if (_baseSize == (near.width, near.height)) return;
    base = frame = Pixels(near.width, near.height);
    _baseSize = (near.width, near.height);
  }

  void _coarse(Pixels image) {
    gpu.camera = null;
    patch = null;
    _baseStale = false;
    base = frame = image;
    _baseSize = section || image == _unpainted ? null : (orbit!.width, orbit!.height);
  }

  void _present(_Aim view, Pixels full) {
    _glances.drop();
    gpu.camera = null;
    _kept
      ..view = view
      ..frame = full;
    base = frame = full;
    _baseSize = (orbit!.width, orbit!.height);
    _baseStale = false;
    if (_patchView != view) patch = null;
  }

  /// The GPU has the picture. Unfinished software frames are not needed.
  void _live(bool moving) {
    stopFocus();
    _frameId++;
    _again = false;
    patch = null;
    _patchView = null;
    _kept.live = gpu.camera;
  }

  /// The picture of [live], when it shows [view].
  Pixels? _shownBy(LiveCamera? live, _Aim view) =>
      live != null && live.walk == null && _aimed(live.orbit) == view ? live.picture?.call() : null;

  /// The settled software frame of the camera of now, whenever it is drawn.
  Pixels Function() _still(RegionOrbit scene) {
    final _Kept kept = _kept;
    final _Aim view = _aimed(scene);
    final RegionOrbit snapshot = _frozen(scene);
    late final Pixels image = kept.view == view ? kept.frame ?? snapshot.render() : snapshot.render();
    return () => image;
  }

  /// What a saved file shows, on every computer the same.
  Pixels settled() => section ? region!.section(axis, level, bounds: bounds) : _still(_aim())();

  /// The GPU view got ready, gave up or kept the view waiting too long.
  void _staged() {
    if (!mounted || section || pending != null) return;
    final RegionOrbit scene = _aim();
    final bool moving = settle?.isActive == true;
    if (gpu.take(scene, moving: moving)) {
      _live(moving);
      _repaint();
    } else if (!gpu.waits && !moving) {
      unawaited(_complete());
    }
  }

  /// The canvas follows a live camera by itself.
  void _repaint() {
    final LiveCamera? live = gpu.camera;
    if (live == null || live != _shown) {
      _shown = live;
      display?.show();
    } else {
      live.redraw?.call();
    }
  }

  Future<void> _finish() async {
    remember();
    if (gpu.defers(_aim()) || frame == _unpainted) {
      await _complete();
      if (!mounted || section || walking != null || pending != null || settle?.isActive == true) return;
    }
    if (gpu.show(_aim())) {
      _live(false);
      _repaint();
    } else if (!gpu.waits) {
      await _complete();
    }
  }

  /// Draws the full frame in turns that leave room for input. A camera move
  /// drops it. New terrain waits for it, so a growing region shows progress.
  Future<void> _complete() async {
    if (_finishing) {
      _again = true;
      return;
    }
    _finishing = true;
    try {
      do {
        _again = false;
        final int id = _frameId;
        bool active() => mounted && _frameId == id;
        final RegionOrbit scene = _aim();
        final _Kept kept = _kept;
        final _Aim view = _aimed(scene);
        final bool known = kept.view == view;
        final Pixels? full = known ? kept.frame : await scene.finish(active);
        final RegionCrop? crop = full == null || !active() ? null : _missing(view);
        final Pixels? sharp = crop == null ? null : await scene.refine(null, crop, active);
        if (!mounted) return;
        if (full == null || !active()) continue;
        if (crop != null && sharp != null) {
          patch = _part(crop, sharp);
          _patchView = view;
        }
        if (!known || _baseStale || gpu.camera != null || frame != full || sharp != null) {
          _present(view, full);
          _repaint();
        }
      } while (_again);
    } finally {
      _finishing = false;
    }
    focus();
  }

  /// What a settled picture of [view] still needs next to the whole frame. Threads that
  /// are too slow draw the sharp one later, and only land outside of the frame waits for a rough one.
  RegionCrop? _missing(_Aim view) {
    bool has(RegionCrop part) => _patchView == view && patch?.bounds.contains(part) == true;
    final RegionCrop? seen = _sharp(pad: false);
    if (seen == null || has(seen)) return null;
    final RegionCrop wide = _sharp(pad: true)!;
    if (region!.shared && wide.pixels <= pace.budget) return wide;
    final RegionCrop rough = seen.within(pace.budget);
    return _framed(seen) || has(rough) ? null : rough;
  }

  /// The last picture stays until the camera of now has its full frame. A
  /// section, or a base from before the last move, gives way to a small frame.
  void refreshFrame() {
    final RegionOrbit scene = _aim();
    final _Aim view = _aimed(scene);
    final bool ready = section || _kept.view == view && _missing(view) == null || gpu.show(scene);
    final TerrainPatch? near = region!.shared ? null : patch;
    final bool stale = !ready &&
        (_baseStale || frame.width == region!.area.width || near != null && !near.bounds.framed(near.width, near.height));
    _halt();
    // From other threads a frame takes a moment to replace this one.
    if (!region!.shared) patch = null;
    setState(() {
      if (ready || stale) draw(stale);
    });
    if (ready || stale) _repaint();
    if (!ready) unawaited(_finish());
  }

  /// Queues one moving frame for any number of pointer events. The full one
  /// follows when they stop. [labels] also redraws the sliders and readouts.
  void _move({bool labels = false, int rest = 110}) {
    stopFocus();
    _frameId++;
    _again = false;
    _relabel |= labels;
    settle?.cancel();
    void step() {
      pending = null;
      draw(true);
      if (_relabel) clipped == _wasClipped ? _parts.show(axis) : setState(() {});
      if (!_glances.busy) _repaint();
      settle = Timer(Duration(milliseconds: rest), _settle);
    }

    if (gpu.camera != null) return step();
    pending ??= Timer(const Duration(milliseconds: 12), step);
  }

  void _grab(double u, double v, double density) {
    final RegionOrbit scene = orbit!;
    // From afar a turn goes around the middle of the land.
    if (zoom <= 1) {
      scene.hold();
      return _regrab();
    }
    if (scene.region.shared) return unawaited(_grabShared(scene, u, v, density));
    scene.grab(u, v, density);
    _regrab();
  }

  Future<void> _pickBlock(double u, double v) async {
    final RegionOrbit scene = orbit!;
    final double x = u * scene.width, y = v * scene.height, density = math.max(1.0, zoom);
    scene.region.shared ? await scene.grabShared(x, y, density) : scene.grab(x, y, density);
    if (!mounted || !identical(orbit, scene)) return;
    final RegionVolume area = scene.area;
    if (scene.anchor case final OrbitAnchor hit?) {
      widget.pick?.call(area.startX + hit.x.floor(), area.startZ + hit.z.floor());
    }
  }

  /// Puts the land back in the middle.
  void _center() {
    if (orbit?.anchor == null) return;
    orbit!.anchor = null;
    refreshFrame();
  }

  void _aimAt(double u, double v) {
    final RegionOrbit scene = orbit!;
    widget.aim!(scene.sight(u * scene.width, v * scene.height), clipped ? bounds : null);
  }

  /// Turns wait for the block under the pointer, which they go around.
  Future<void> _grabShared(RegionOrbit scene, double u, double v, double density) async {
    final List<(double, double)> turns = _turns ??= <(double, double)>[];
    try {
      await scene.grabShared(u, v, density);
    } finally {
      _turns = null;
    }
    if (!mounted || !identical(orbit, scene)) return;
    for (final (double dx, double dy) in turns) {
      scene.turn(dx, dy, zoom: zoom);
    }
    turns.isEmpty ? _regrab() : _move();
    turns.clear();
  }

  void _regrab() {
    if (!_finishing) return;
    _frameId++;
    _again = true;
  }

  void _settle() {
    if (section) return refreshFrame();
    if (_relabel) {
      _relabel = false;
      setState(() {});
    }
    unawaited(_finish());
  }

  Future<void> saveVisible() async {
    final view = camera, scene = orbit, save = widget.save;
    void send(Pixels pixels) => save('.png', (_) async => pixels.png());
    if (!section && scene != null && view != null) {
      final RegionCrop? crop = RegionCrop.visible(scene.lens(), view.w, view.h, zoom, view.dx, view.dy, view.ratio,
          pad: false, least: zoom > 1 ? 0 : double.infinity);
      if (crop != null) {
        // Freeze this camera so a drag during export cannot change a strip
        // halfway through rendering. The region and texture cache stay shared.
        final pixels = await _frozen(_aim()).refine(null, crop, () => mounted);
        if (!mounted) return;
        if (pixels != null) {
          send(pixels);
          return;
        }
      }
    }
    send(settled());
  }

  /// The blocks of a download, without what a tool drew into them.
  (RegionVolume, SliceBox) _saved() {
    final RegionVolume shown = region!.area;
    if (widget.plain == null || identical(widget.plain, widget.model)) return (shown.plain, bounds);
    final RegionVolume area = RegionVolume.model(widget.plain!);
    return (area, bounds.adapt(limits, area.limits));
  }

  /// What the cut shows, or the object file itself where nothing is cut off.
  void saveBlocks(BlockFormat format) {
    final (RegionVolume area, SliceBox box) = _saved();
    final Uint8List? file = clipped ? null : widget.model?.file;
    widget.save(
      '${widget.sketch || widget.live?.exact == false ? '-sketch' : ''}${format == BlockFormat.object ? '.iob' : '.schem'}',
      (_Studio app) async => switch (file) {
        null => await app.host.writeBlocks(area, box, format),
        final Uint8List object => format == BlockFormat.object ? object : await app.sketches.schematic(object).result,
      },
    );
  }

  String _blockSize() {
    final Uint8List? file = clipped ? null : widget.model?.file;
    final (int width, int height, int depth) = file == null
        ? (bounds.x.length, bounds.y.length, bounds.z.length)
        : objectSize(file);
    return '$width × $height × $depth blocks';
  }

  /// Pictures of openings and other diagnostic colours have no blocks to save.
  Widget download(void Function() picture, {double height = 28, double padding = 6}) {
    final bool ready = widget.live?.ready != false;
    if (caves || !ready) {
      return tool(caves ? 'Save picture' : 'Download', ready ? picture : null, icon: ArcaneIcon.download, height: height, padding: padding);
    }
    return _Download(height: height, padding: padding, picture: picture, blocks: saveBlocks, size: _blockSize);
  }

  void scrub(double y, {bool typed = false}) {
    if (!typed) input = null;
    final value = y.round().clamp(
      section || lower ? floor : range.$1,
      section || !lower ? top : range.$2,
    );
    if (level == value) return;
    if (section) {
      plane = value;
    } else {
      bounds = bounds.withRange(
        axis,
        lower ? (value, range.$2) : (range.$1, value),
      );
    }
    _move(labels: true, rest: 95);
  }

  _FrameHostState? display;

  /// The picture in this place had the keyboard when the region replaced it.
  bool get hadFocus => false;

  Widget scene(TerrainFrame Function() terrain) => _FrameHost(this, terrain);

  @override
  Widget build(BuildContext context) {
    if (walking case final player?) {
      return LayoutBuilder(
        builder: (_, size) => _WalkView(
          player,
          size.maxWidth,
          widget.height,
          gpu,
          exitWalk,
          (Pixels Function() frame) => download(() {
            final Pixels image = frame();
            widget.save('.png', (_) async => image.png());
          }),
          widget.dock,
        ),
      );
    }
    _wasClipped = clipped;
    final example = widget.example;
    final large = widget.chunk == null;
    final bars = widget.height >= 96;
    final canvasHeight = widget.height - (bars ? 28 : 0);
    final paint = StudioColors(context.isDark);
    TerrainFrame terrain() => TerrainFrame(
      frame,
      canvasHeight,
      widget.model != null || widget.minimal
          ? widget.caption
          : caves
          ? 'Cave region at $axis $level'
          : large
          ? 'Region at $axis $level'
          : 'Chunk at $axis $level',
      (
        widget.live ?? (caves ? widget.caption : widget.area ?? widget.chunk),
        fit,
        section ? axis : null,
      ),
      (scale) {
        if (zoom == scale) return;
        zoom = scale;
      },
      widthUnits: section ? base.width : orbit?.width ?? base.width,
      heightUnits: section ? base.height : orbit?.height ?? base.height,
      model: orbit != null,
      focus: hadFocus,
      orbit: orbit == null || section
          ? null
          : (dx, dy) {
              if (_turns case final List<(double, double)> early?) return early.add((dx, dy));
              orbit!.turn(dx, dy, zoom: zoom);
              _move();
            },
      viewport: !section ? viewport : null,
      grab: section || orbit == null ? null : _grab,
      center: section || orbit == null ? null : _center,
      pick: placing
          ? (u, v) => enterWalk(u, v)
          : widget.pick == null && widget.aim == null || section || orbit == null
          ? null
          : widget.aim == null ? (u, v) => unawaited(_pickBlock(u, v)) : _aimAt,
      patch: patch,
      live: gpu.camera,
      lens: _lens,
    );
    Widget side(String a) => _Part(_parts, axis: a, () => SizedBox(
      width: barWidth(a),
      height: canvasHeight,
      child: stack([
        SizedBox(
          height: 20,
          child: Center(
            child: label(
              a,
              mono: true,
              size: 11,
              bold: true,
              color: bounds.along(a) != limits.along(a)
                  ? paint.link
                  : paint.muted,
            ),
          ),
        ),
        axisBar(a, barWidth(a), canvasHeight - 20, paint),
      ], gap: 0),
    ));
    final canvas = stack([
      Row(
        spacing: 3,
        children: [
          if (bars && !section) side('Z'),
          Expanded(
            child: Stack(
              children: [
                scene(terrain),
                if (placing || walkError != null)
                  Positioned(
                    top: 6,
                    left: 6,
                    right: 6,
                    child: Center(
                      child: Container(
                        color: paint.inset,
                        child: inset(
                          label(
                            walkError ?? 'Click a starting block',
                            size: 11,
                          ),
                          x: 8,
                          y: 4,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          if (bars) side(section ? axis : 'Y'),
        ],
      ),
      if (bars)
        SizedBox(
          height: 26,
          child: Row(
            spacing: 2,
            children: [
              if (section) ...[
                for (final a in directions)
                  tool(
                    a,
                    () => chooseAxis(a),
                    active: axis == a,
                    height: 24,
                    padding: 6,
                    tip: 'Section across $a',
                  ),
                const Spacer(),
              ] else ...[
                SizedBox(
                  width: barWidth('Z'),
                  child: _Part(_parts, axis: 'X', () => Center(
                    child: label(
                      'X',
                      size: 11,
                      mono: true,
                      bold: true,
                      color: bounds.x != limits.x ? paint.link : paint.muted,
                    ),
                  )),
                ),
                Expanded(
                  child: LayoutBuilder(
                    builder: (_, size) => size.maxWidth < 54
                        ? const SizedBox.shrink()
                        : _Part(_parts, axis: 'X', () => axisBar('X', size.maxWidth, 24, paint)),
                  ),
                ),
                if (orbit != null && !caves && widget.model == null &&
                    widget.live?.ready != false) ...[
                  tool(
                    'Walk around',
                    () => enterWalk(),
                    height: 24,
                    padding: 4,
                    icon: ArcaneIcon.footprints,
                    tip: 'Walk from the center · WASD to move · Drag to look',
                  ),
                  tool(
                    'Pick starting block',
                    () => setState(() {
                      placing = !placing;
                      walkError = null;
                    }),
                    active: placing,
                    height: 24,
                    padding: 4,
                    icon: ArcaneIcon.mousePointer,
                    tip: 'Click a block to start walking there',
                  ),
                ],
                if (orbit != null) ...[
                  tool(
                    'Frame selection',
                    fitSelection,
                    icon: ArcaneIcon.focus,
                    height: 24,
                    padding: 4,
                    tip:
                        'Center and fit ${bounds.x.length} × ${bounds.y.length} × ${bounds.z.length} blocks',
                  ),
                  tool(
                    'Perspective',
                    _Projection.toggle,
                    active: _Projection.perspective,
                    icon: ArcaneIcon.cuboid,
                    height: 24,
                    padding: 4,
                    tip: _Projection.perspective ? 'Isometric' : 'Perspective',
                  ),
                ],
              ],
              if (widget.minimal && caves)
                tool(
                  section ? '3D' : 'Section',
                  () => showSection(!section),
                  icon: section ? ArcaneIcon.box : ArcaneIcon.scan,
                  tip: section ? 'Return to 3D' : 'Inspect a one-block section',
                  height: 24,
                  padding: 4,
                ),
              tool(
                caves ? 'All' : 'Surface',
                surface,
                icon: ArcaneIcon.rotateCcw,
                height: 24,
                padding: 4,
                tip: section ? 'Reset section' : 'Clear all three cuts',
              ),
              if (widget.model != null && !widget.minimal) ...[
                tool(
                  'Fit object',
                  () {
                    orbit!.reset();
                    fitSelection();
                  },
                  icon: ArcaneIcon.maximize,
                  height: 24,
                  padding: 4,
                ),
              ],
              if (widget.minimal || widget.model != null) download(saveVisible, height: 24, padding: 4),
            ],
          ),
        ),
    ], gap: 2);
    if (widget.minimal || widget.model != null) return canvas;
    final detached = widget.dock != null;
    final controls = Row(
      spacing: 6,
      children: [
        if (detached)
          Expanded(
            child: Tooltip(
              message: widget.caption,
              child: label(widget.caption, bold: true, size: 12),
            ),
          ),
        tool(
          'Fit view',
          () {
            _whole();
            stopFocus();
            if (orbit != null) {
              orbit!.reset();
              orbit!.pivot = clipped ? bounds : null;
              refreshFrame();
            }
            setState(() => fit++);
          },
          icon: ArcaneIcon.maximize,
          tip:
              'Fit view · Scroll to zoom · Left drag to pan${section ? "" : " · Right drag to rotate"}',
        ),
        if (caves) ...[
          for (final flat in [false, true])
            tool(
              flat ? 'Section' : '3D',
              () => showSection(flat),
              active: section == flat,
              padding: 5,
            ),
        ],
        if (!detached)
          Expanded(
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              spacing: 6,
              children: [
                if (!caves)
                  _Part(_parts, () => label('$axis $level', mono: true, size: 11)),
                if (!section && clipped)
                  Flexible(
                    child: _Part(_parts, () => label(
                      '${bounds.x.length} × ${bounds.y.length} × ${bounds.z.length}',
                      mono: true,
                      size: 11,
                      muted: true,
                    )),
                  ),
              ],
            ),
          ),
        download(saveVisible),
        ?widget.dock,
      ],
    );
    if (detached) {
      return stack([
        Container(
          height: 34,
          color: StudioColors(context.isDark).panel,
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: controls,
        ),
        Container(height: 1, color: StudioColors(context.isDark).divider),
        canvas,
      ], gap: 0);
    }
    return stack([
      canvas,
      SizedBox(height: 32, child: controls),
      if (widget.close case final void Function() close)
        bar([
          action('Save region PNG', widget.live?.ready == false ? null : saveVisible, primary: true),
          action('Cancel', close),
        ]),
      if (!example && widget.live == null)
        SizedBox(width: 174, child: _Part(_parts, _levelInput)),
      if (widget.caption.isNotEmpty)
        _Part(_parts, () => hint(
          '${widget.caption}${widget.initial != null && level == widget.initial ? "   /   Roof cut away" : ""}',
        )),
    ], gap: 8);
  }

  Widget _levelInput() {
    final int? typed = int.tryParse(input ?? '');
    return TextInput(
      label: 'Slice at $axis',
      value: input ?? '$level',
      error: input != null && (typed == null || typed < floor || typed > top)
          ? 'Enter $floor to $top'
          : null,
      onChanged: (String text) {
        final int? n = int.tryParse(text);
        setState(() => input = text);
        if (n != null && n >= floor && n <= top) scrub(n.toDouble(), typed: true);
      },
    );
  }

  static const directions = ['X', 'Y', 'Z'];
  double barWidth(String a) {
    final (min, max) = limits.along(a);
    return math.max(31, 8 + math.max('$min'.length, '$max'.length) * 6.4);
  }

  Widget axisBar(String a, double width, double rail, StudioColors paint) {
    final (min, max) = limits.along(a);
    final (low, high) = section ? (level, level) : bounds.along(a);
    final bottom = !section && _bottomHandles.contains(a);
    final horizontal = a == 'X' && !section;
    final extent = horizontal ? width : rail;
    final margin = horizontal
        ? math.min(width * .24, barWidth(a) / 2 + 2)
        : 12.0;
    final Ruler ruler = Ruler(
      horizontal: horizontal,
      extent: extent,
      margin: margin,
      min: min,
      max: max,
      color: paint.border.value,
    );
    if (_rulers.length > 8 && !_rulers.containsKey(ruler)) _rulers.clear();
    final Widget ticks = picture(
      _rulers.putIfAbsent(ruler, ruler.paint),
      alt: '',
      width: (horizontal ? ruler.length : Ruler.thickness).toDouble(),
      height: (horizontal ? Ruler.thickness : ruler.length).toDouble(),
    );
    final double spacing = ruler.spacing;
    double at(int layer) => margin + (max - layer) * spacing;
    final upper = at(high), under = at(low);
    // Leave a visible blue grip even when both handles point at one block.
    final gap = horizontal ? math.min(extent / 2, margin * 2 + 6) : 23.0;
    final close = !section && under - upper < gap;
    final above = close
        ? ((upper + under - gap) / 2).clamp(gap / 2, extent - gap * 1.5)
        : upper;
    final below = close ? above + gap : under;
    void activate(bool end) {
      if (axis == a && lower == end) return;
      setState(() {
        axis = a;
        lower = end;
        input = null;
      });
    }

    void select(int layer) {
      activate(_bottomHandles.contains(a));
      scrub(layer.toDouble());
    }

    void move(double x, double dy) => select(
      (max - ((horizontal ? width - x : dy) - pointerOffset - margin) / spacing)
          .round()
          .clamp(min, max),
    );
    void start(double x, double y) {
      final dy = horizontal ? width - x : y;
      final onHandle =
          (dy - above).abs() <= gap / 2 || (dy - below).abs() <= gap / 2;
      final end =
          !section &&
          (onHandle ? (dy - below).abs() < (dy - above).abs() : bottom);
      activate(end);
      pointerOffset = onHandle ? dy - (end ? under : upper) : 0;
      if (!onHandle) move(x, y);
    }

    void shift(double x, double y, bool begin) {
      final position = horizontal ? width - x : y;
      if (begin) {
        shifting = null;
        if (position < above - gap / 2 || position > below + gap / 2) return;
        activate(bottom);
        shifting = (a, (low, high), position);
        return;
      }
      final drag = shifting;
      if (drag == null || drag.$1 != a) return;
      final original = drag.$2;
      final delta = ((drag.$3 - position) / spacing).round().clamp(
        min - original.$1,
        max - original.$2,
      );
      final next = original.shift(delta);
      if (bounds.along(a) == next) return;
      input = null;
      bounds = bounds.withRange(a, next);
      _move(labels: true, rest: 95);
    }

    final name = caves
        ? 'Cave region slice'
        : widget.model != null
        ? 'Object layer'
        : widget.example
        ? 'Sample slice'
        : widget.chunk != null
        ? 'Chunk slice'
        : 'Region slice';
    final middle = (width / 2).floorToDouble();
    return Tooltip(
      message: section
          ? '$a section $level'
          : '$a · $low to $high · ${high == low ? "1 block" : "${high - low + 1} blocks"} · Middle-drag to move both ends · Space switches ends · ${horizontal ? "← →" : "↑ ↓"} move one · Shift moves eight',
      child: SizedBox(
        width: width,
        height: rail,
        child: Stack(
          children: [
            if (horizontal) ...[
              Positioned(right: 0, top: 6, child: ticks),
              Positioned(
                right: above,
                top: 10,
                width: math.max(1, below - above),
                height: 4,
                child: Container(color: paint.link),
              ),
              for (final end in [false, true])
                Positioned(
                  right: (end ? below : above) - margin + 1,
                  top: 3,
                  width: margin * 2 - 2,
                  height: 18,
                  child: Container(
                    decoration: BoxDecoration(
                      color: axis == a && bottom == end
                          ? paint.selected
                          : paint.inset,
                      borderRadius: Radius.xs,
                    ),
                    child: Center(
                      child: label(
                        '${end ? low : high}',
                        mono: true,
                        size: 10,
                        color: bottom == end ? paint.link : null,
                      ),
                    ),
                  ),
                ),
            ] else ...[
              Positioned(left: middle - 6, top: 0, child: ticks),
              Positioned(
                left: middle - 2,
                top: above,
                height: math.max(1, below - above),
                width: 4,
                child: Container(color: paint.link),
              ),
              for (final end in [false, if (!section) true]) ...[
                Positioned(
                  left: 0,
                  right: 0,
                  top: (end ? below : above) - 8,
                  height: 16,
                  child: Container(
                    decoration: BoxDecoration(
                      color: axis == a && bottom == end
                          ? paint.selected
                          : paint.inset,
                      borderRadius: Radius.xs,
                    ),
                    child: Center(
                      child: label('${end ? low : high}', mono: true, size: 10),
                    ),
                  ),
                ),
                Positioned(
                  left: 3,
                  right: 3,
                  top: close
                      ? (end ? below + 7 : above - 8)
                      : (end ? under + 7 : upper - 8),
                  height: 1,
                  child: Container(
                    color: bottom == end ? paint.link : paint.muted,
                  ),
                ),
              ],
            ],
            Positioned.fill(
              child: Surface(
                null,
                width,
                rail,
                a == 'Y' || section ? name : '$a range',
                horizontalLayers: horizontal,
                shiftRange: section ? null : shift,
                layers: (
                  min: min,
                  max: max,
                  value: bottom ? low : high,
                  set: select,
                  description: section
                      ? '$a section $level'
                      : '$a ${bottom ? "minimum" : "maximum"} ${bottom ? low : high}, range $low to $high',
                  swap: section ? null : () => activate(!bottom),
                ),
                pick: start,
                dragStart: start,
                dragUpdate: move,
              ).widget(),
            ),
          ],
        ),
      ),
    );
  }
}

/// Each wizard or hydrology preview owns one Iris session. The surface plan
/// feeds generation, which in turn records underground pools for Rivers.
class _DraftTerrain {
  final bool retain;
  _DraftTerrain({this.retain = false});
  LiveRegion? region;
  Object? _owner;
  void Function()? _listener;
  Timer? _cleanup;

  LiveRegion attach(_Studio app, Object owner, [void Function()? notify]) {
    _cleanup?.cancel();
    _owner = owner;
    _listener = notify;
    return region ??= LiveRegion(
      app.host.createBiomeWorker(), () => _listener?.call(), app.sketches,
    );
  }

  void detach(Object owner) {
    if (!identical(owner, _owner)) return;
    _owner = null;
    _listener = null;
    if (retain && region?.ready == true) return;
    // A pane can attach in a new window after its original view unmounts.
    _cleanup = Timer(const Duration(milliseconds: 250), release);
  }

  void release() {
    _cleanup?.cancel();
    _owner = null;
    _listener = null;
    region?.dispose();
    region = null;
  }
}

class _DraftWorld extends StatefulWidget {
  final _Studio app;
  final String caption;
  final Pack pack;
  final int seed, rx, rz;
  final int? cut;
  final double height;
  final _WaterState? water;
  final bool cavities;
  final bool detached;
  const _DraftWorld(
    this.app,
    this.pack,
    this.seed,
    this.rx,
    this.rz,
    this.cut, {
    this.water,
    this.cavities = false,
    this.caption = 'Review region',
    this.height = 355,
    this.detached = false,
    super.key,
  });
  @override
  State<_DraftWorld> createState() => _DraftWorldState();
}

class _DraftWorldState extends State<_DraftWorld> {
  late final LiveRegion region;
  late final session = widget.water?.terrain ?? widget.app.wizardUI.terrain;

  void refresh() {
    if (mounted) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    region = session.attach(widget.app, this, refresh);
  }

  @override
  void dispose() {
    session.detach(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final app = widget.app;
    final RegionGrid grid = RegionGrid.of(widget.pack);
    void follow({bool force = false}) => region.follow(
      widget.pack,
      widget.seed,
      grid.chunk(widget.rx),
      grid.chunk(widget.rz),
      force: force,
    );
    follow();
    final water = widget.water;
    if (water != null) app.heardRegion('Water ${water.file}', region);
    final fluidsOnly = widget.cavities && water?.fluidsOnly == true;
    final area = fluidsOnly
        ? region.caveFluids
        : widget.cavities ? region.cavities : region.area;
    final cameraKey = widget.cavities ? 'Region caves' : '3D';
    final name = water == null ? widget.caption
        : widget.cavities ? 'Hydrology caves' : 'Hydrology terrain';
    final location = 'Region ${widget.rx}, ${widget.rz}   ·   512 × 512 blocks   ·   Seed ${widget.seed}';
    final String? error = region.error;
    final double trouble = error == null || area == null ? 0 : app.problemHeight(error, region.problem, widget.height) + 12;
    return stack([
      if (error != null) app.problemLine(error, region.problem, room: area == null ? widget.height : trouble - 12),
      if (area == null && region.error == null) _RegionLoader(region.status, widget.height),
      if (area != null) ...[
        _TerrainView(
          key: ValueKey(widget.cavities),
          area: area,
          live: region,
          atlas: app.widget.atlas,
          height: widget.height - trouble,
          caption: name,
          savedCamera: water?.cameras[cameraKey],
          saveCamera: water == null ? null : (value) => water.cameras[cameraKey] = value,
          example: false,
          minimal: true,
          initial: widget.cut,
          save: app.saveAs(water?.fileName ?? 'review'),
        ),
        if (widget.cavities && !widget.detached)
          app._cavityLegend(area, fluidsOnly: fluidsOnly),
        if (!widget.detached) hint(region.status),
      ],
      if (region.error != null)
        action('Retry region', () => setState(() => follow(force: true))),
      if (!widget.detached) hint(location),
    ], gap: 6);
  }
}

/// Repaints the canvas alone while the camera moves.
class _FrameHost extends StatefulWidget {
  final _TerrainState view;
  final TerrainFrame Function() frame;
  const _FrameHost(this.view, this.frame);
  @override
  State<_FrameHost> createState() => _FrameHostState();
}

class _FrameHostState extends State<_FrameHost> {
  void show() => setState(() {});

  @override
  void dispose() {
    if (widget.view.display == this) widget.view.display = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    widget.view.display = this;
    return widget.frame().widget();
  }
}
