part of 'studio.dart';

/// The walking camera owns its input and draws only while moving. Software
/// draws a stopped player with more pixels, without a permanent render loop.
class _WalkView extends StatefulWidget {
  final RegionWalk player;
  final double width, height;
  final _GpuView gpu;
  final void Function() exit;
  final Widget Function(Pixels Function() frame) download;
  final Widget? dock;
  const _WalkView(
    this.player,
    this.width,
    this.height,
    this.gpu,
    this.exit,
    this.download,
    this.dock,
  );
  @override
  State<_WalkView> createState() => _WalkState();
}

class _WalkState extends State<_WalkView> {
  late Pixels image;
  RegionWalk get player => widget.player;
  _GpuView get gpu => widget.gpu;
  late final void Function() _outside;
  LiveCamera? _live;
  final _Parts _parts = _Parts();
  Timer? ticker, settle;
  final time = Stopwatch();
  final _Glances _glances = _Glances();
  /// Milliseconds between two steps. Even one late picture makes a walk stutter.
  static const int _beat = 24;
  late final PaintPace _pace = PaintPace(_shared ? RegionCrop.most : 40000, aim: _beat.toDouble(), patience: 1);
  double get height => math.max(1, widget.height - 34);
  bool changed = false;
  int _frameId = 0;
  @override
  void initState() {
    super.initState();
    _outside = gpu.changed;
    gpu.changed = _staged;
    if (_shared) {
      image = _unpainted;
      unawaited(_glances.ask(_glance));
    } else {
      image = _render();
    }
    _finish();
  }

  @override
  void didUpdateWidget(_WalkView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.player != player ||
        oldWidget.width != widget.width ||
        oldWidget.height != widget.height) {
      // The next step of a running walk draws at the new size.
      if (ticker == null) {
        _finish();
      } else {
        changed = true;
      }
    }
  }

  @override
  void dispose() {
    ticker?.cancel();
    settle?.cancel();
    _glances.drop();
    player.keys.clear();
    gpu.changed = _outside;
    super.dispose();
  }

  (int, int) _size(bool moving) {
    final int most = _shared ? RegionCrop.most : 320000;
    final int pixels = moving ? math.min(_pace.budget, most) : most;
    final aspect = (widget.width / height).clamp(.5, 4.0);
    final width = math.max(1, math.min(widget.width, math.sqrt(pixels * aspect)).round());
    return (width, math.max(1, (width / aspect).round()));
  }

  Pixels _render() {
    final (int width, int height) = _size(true);
    final Stopwatch clock = Stopwatch()..start();
    final Pixels frame = player.render(width, height);
    _pace.took(clock.elapsedMicroseconds / 1000, frame.rgba.length);
    return frame;
  }

  Pixels _still() {
    final (int width, int height) = _size(false);
    return player.render(width, height);
  }

  bool get _shared => player.scene.region.shared;

  Future<void> _glance(bool Function() active) async {
    final (int width, int height) = _size(true);
    final Pixels? small = await player.glance(width, height, active, _pace);
    if (small == null || !active()) return;
    setState(() {
      _live = null;
      image = small;
    });
  }

  void _step() {
    _frameId++;
    if (gpu.show(player.scene, walk: player, moving: true)) return _repaint();
    if (_shared) return unawaited(_glances.ask(_glance));
    setState(() {
      _live = null;
      image = _render();
    });
  }

  void _repaint() {
    final LiveCamera? live = gpu.camera;
    if (live != _live) return setState(() => _live = live);
    live!.redraw?.call();
    _parts.show();
  }

  // A volume that made room for another view comes back with the next step.
  // Asking for it here would push out the other one.
  void _staged() {
    if (!mounted || ticker != null) return;
    final bool drawn = gpu.take(player.scene, walk: player);
    if (drawn != (_live != null)) _settle(drawn);
  }

  void _finish() => _settle(gpu.show(player.scene, walk: player));

  void _settle(bool drawn) {
    _frameId++;
    if (drawn) return _repaint();
    unawaited(_complete());
  }

  /// A step or a new size drops the unfinished frame.
  Future<void> _complete() async {
    final int id = _frameId;
    final (int width, int height) = _size(false);
    final Pixels? full = await player.finish(width, height, () => mounted && _frameId == id);
    if (full == null || !mounted || _frameId != id) return;
    _glances.drop();
    setState(() {
      _live = null;
      image = full;
    });
  }

  void wake() {
    changed = true;
    _frameId++;
    if (ticker != null) return;
    time
      ..reset()
      ..start();
    ticker = Timer.periodic(const Duration(milliseconds: _beat), (_) {
      final active = player.step(time.elapsedMicroseconds / 1e6);
      time.reset();
      if (!active && !changed) {
        ticker?.cancel();
        ticker = null;
        return;
      }
      changed = false;
      _step();
      settle?.cancel();
      settle = Timer(const Duration(milliseconds: 130), _finish);
    });
  }

  bool key(String name, bool down) {
    if (name == 'BLUR') {
      player.keys.clear();
      return false;
    }
    if (name == 'ESCAPE') {
      if (down) widget.exit();
      return true;
    }
    if (!const {
      'W',
      'A',
      'S',
      'D',
      'ARROWUP',
      'ARROWDOWN',
      'ARROWLEFT',
      'ARROWRIGHT',
      'SPACE',
      'SHIFT',
    }.contains(name)) {
      return false;
    }
    if (down) {
      if (player.keys.add(name)) {
        player.step(.016);
        wake();
      }
    } else {
      player.keys.remove(name);
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final (int across, int down) = _live == null && image != _unpainted ? (image.width, image.height) : _size(false);
    final view = TerrainFrame(
      image,
      height,
      'Walk around',
      player,
      (_) {},
      widthUnits: across,
      heightUnits: down,
      live: _live,
      walkKey: key,
      orbit: (dx, dy) {
        player.look(dx, dy);
        wake();
      },
    );
    return stack([
      SizedBox(
        height: 32,
        child: Row(
          spacing: 6,
          children: [
            tool(
              'Exit walk',
              widget.exit,
              icon: ArcaneIcon.arrowLeft,
              tip: 'Return to orbit · Esc',
            ),
            if (widget.width > 620)
              _Part(_parts, () => label(player.location, mono: true, size: 11)),
            if (widget.width > 800)
              label(
                'WASD · Drag to look · Space to jump · Shift to run',
                muted: true,
                size: 11,
              ),
            if (widget.width > 480) const Spacer(),
            label('FOV ${player.fov.round()}°', mono: true, size: 11),
            Expanded(
              child: Slider(
                label: 'Field of view',
                min: 40,
                max: 115,
                value: player.fov,
                onChanged: (v) {
                  setState(() => player.fov = v);
                  wake();
                },
              ),
            ),
            widget.download(_still),
            ?widget.dock,
          ],
        ),
      ),
      view.widget(),
    ], gap: 2);
  }
}
