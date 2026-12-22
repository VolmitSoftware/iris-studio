part of 'studio.dart';

typedef _StillPicture = ({String name, void Function() wake, void Function() failed});

/// The region view of a template. It rests on a picture with the controls of
/// the region, and goes on with the region once someone uses it.
class _GalleryState extends _TerrainState {
  static final Pixels _empty = Pixels(1, 1);
  void Function()? _next;
  bool _focused = false;
  @override
  bool hadFocus = false;
  bool get _resting => widget.still != null;

  void _wake([void Function()? next]) {
    if (next != null) _next = next;
    widget.still!.wake();
  }

  @override
  void didUpdateWidget(_TerrainView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_resting) gpu.close();
    if (_resting || oldWidget.still == null) return;
    hadFocus = _focused;
    final void Function()? next = _next;
    if (next == null) return;
    _next = null;
    scheduleMicrotask(() {
      if (mounted) next();
    });
  }

  @override
  void sketch() {
    if (!_resting) return super.sketch();
    base = frame = _empty;
  }

  @override
  void draw(bool dragging) {
    if (!_resting) return super.draw(dragging);
    base = frame = _empty;
  }

  @override
  void refreshFrame() {
    super.refreshFrame();
    if (_resting) _wake();
  }

  @override
  Future<void> _finish() async {
    if (_resting) return;
    if (frame == _empty) sketch();
    await super._finish();
  }

  @override
  void _move({bool labels = false, int rest = 110}) {
    super._move(labels: labels, rest: rest);
    if (_resting) _wake();
  }

  @override
  void enterWalk([double? u, double? v]) {
    if (_resting) {
      _wake(() => enterWalk(u, v));
    } else {
      super.enterWalk(u, v);
    }
  }

  @override
  Future<void> saveVisible() async {
    if (_resting) {
      _wake(saveVisible);
    } else {
      await super.saveVisible();
    }
  }

  @override
  Widget scene(TerrainFrame Function() terrain) {
    final _StillPicture? still = widget.still;
    if (still == null) return super.scene(terrain);
    final TerrainFrame rest = terrain();
    return LayoutBuilder(
      builder: (_, BoxConstraints size) => Still(
        still.name,
        rest.label,
        width: size.maxWidth,
        height: rest.height,
        press: (double u, double v) => placing ? enterWalk(u, v) : _wake(),
        focus: (bool focused) => _focused = focused,
        failed: still.failed,
      ).widget(),
    );
  }
}
