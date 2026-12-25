part of 'studio.dart';

/// Who draws a region view: the GPU once it has the volume, software until
/// then and whenever it does not.
class _GpuView {
  /// How long a coarse or older picture waits for the GPU.
  static const Duration patience = Duration(milliseconds: 200);

  /// Called when the GPU takes over, gives up, or takes too long.
  void Function() changed;
  _GpuView(this.changed);

  /// What the canvas shows. Null while software draws it.
  LiveCamera? camera;
  RegionStage? _stage;
  RegionOrbit? _scene;
  RegionRenderer? _region;
  String? _highlight;
  Timer? _patience;
  bool _asked = false, _opening = false, _slow = false;

  /// Whether a picture from the GPU is worth waiting for.
  bool get waits => _patience?.isActive == true && (_opening || _stage?.busy == true);

  /// Whether software goes first, while the code for the GPU loads. Reading a
  /// large volume takes longer than one frame, and both need the same thread.
  bool defers(RegionOrbit scene) {
    if (!_asked) _open();
    return scene.area.width > 128 && !identical(scene.region, _region);
  }

  /// Points the GPU at [scene]. False while it cannot show it.
  bool show(RegionOrbit scene, {RegionWalk? walk, bool moving = false}) {
    _scene = scene;
    if (!_asked) _open();
    if (!identical(scene.region, _region) || scene.highlight != _highlight) {
      _region = scene.region;
      _highlight = scene.highlight;
      _patience?.cancel();
      _patience = Timer(patience, () => changed());
    }
    final RegionStage? stage = _stage;
    if (stage == null) return false;
    stage.follow(scene);
    return take(scene, walk: walk, moving: moving);
  }

  /// As [show], for a volume the stage already follows.
  bool take(RegionOrbit scene, {RegionWalk? walk, bool moving = false}) {
    final RegionStage? stage = _stage;
    if (stage == null || !stage.covers(scene, walk: walk != null)) return false;
    _patience?.cancel();
    final LiveCamera? last = camera;
    final LiveCamera next = last != null && last.stage == stage && last.orbit == scene && last.walk == walk
        ? last
        : LiveCamera(stage, scene, walk: walk);
    camera = next..moving = moving;
    return true;
  }

  void _open() {
    _asked = true;
    final Future<RegionStage?>? stage = RegionHost.current?.open(_changed);
    if (stage == null) return;
    _opening = true;
    unawaited(stage.then(_opened));
  }

  void _opened(RegionStage? stage) {
    if (!_opening) return stage?.dispose();
    _opening = false;
    _stage = stage;
    if (_scene case final RegionOrbit scene?) stage?.follow(scene);
    changed();
  }

  /// Other content may be less than what took the GPU too long. One that broke
  /// would count against the whole page again.
  void retry() {
    if (_slow) _asked = _slow = false;
  }

  void _changed() {
    if (_stage case final RegionStage stage? when !stage.alive) {
      _slow = stage.slow;
      _stage = null;
    }
    if (!_opening) changed();
  }

  /// Frees the GPU. The next [show] starts over.
  void close() {
    _patience?.cancel();
    _stage?.dispose();
    _stage = _scene = _region = camera = null;
    _asked = _opening = _slow = false;
  }
}

/// A piece of the controls that follows a drag without the rest of the view.
class _Part extends StatefulWidget {
  final _Parts group;

  /// The slider this part belongs to, or null for one that follows them all.
  final String? axis;
  final Widget Function() child;
  const _Part(this.group, this.child, {this.axis});
  @override
  State<_Part> createState() => _PartState();
}

class _PartState extends State<_Part> {
  @override
  void initState() {
    super.initState();
    widget.group._shown.add(this);
  }

  @override
  void didUpdateWidget(_Part oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.group == widget.group) return;
    oldWidget.group._shown.remove(this);
    widget.group._shown.add(this);
  }

  @override
  void dispose() {
    widget.group._shown.remove(this);
    super.dispose();
  }

  void show() => setState(() {});

  @override
  Widget build(BuildContext context) => widget.child();
}

class _Parts {
  final Set<_PartState> _shown = <_PartState>{};
  void show([String? axis]) {
    for (final _PartState part in _shown) {
      if (part.widget.axis == null || part.widget.axis == axis) part.show();
    }
  }
}
