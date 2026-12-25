part of 'studio.dart';

/// A room of rock in one cave biome, with the pool and the crevasse it can hold.
class _CaveRoom extends StatefulWidget {
  final _Studio app;
  final Pack source;
  final CaveHome home;
  final int seed;
  final double height;
  final String name, camera;
  const _CaveRoom(
    this.app,
    this.source,
    this.home,
    this.seed,
    this.height,
    this.name, {
    required this.camera,
    super.key,
  });

  @override
  State<_CaveRoom> createState() => _CaveRoomState();
}

class _CaveRoomState extends State<_CaveRoom> {
  final LatestSketch<CaveScene> _dressing = LatestSketch<CaveScene>();
  CaveScene? _scene;
  String _problem = '';

  /// What Iris found, where [_problem] is about a file of the pack.
  NoiseProblem? _found;

  // Each room is as high as the cavern of its biome, so the cut of one hides another.
  String get _camera => '${widget.camera}/${widget.home.biome}';

  @override
  void initState() {
    super.initState();
    _dress();
  }

  @override
  void didUpdateWidget(_CaveRoom oldWidget) {
    super.didUpdateWidget(oldWidget);
    final bool same = widget.home == oldWidget.home && widget.seed == oldWidget.seed;
    final bool drawn = identical(widget.source, oldWidget.source) || !_dressing.busy && (_dressing.inputs?.matches(widget.source) ?? false);
    if (!same || !drawn) _dress();
  }

  @override
  void dispose() {
    _dressing.close();
    super.dispose();
  }

  void _dress() {
    final (Pack pack, int seed, CaveHome home) = (widget.source, widget.seed, widget.home);
    _dressing.ask(() => widget.app.sketches.dress(pack, seed, null, home: home), (CaveScene next) {
      setState(() {
        _scene = next;
        _problem = '';
        _found = null;
      });
      widget.app.heard(_camera, pack);
    }, (Object error) {
      setState(() {
        _scene = null;
        _problem = problemText(error);
        _found = error is NoiseProblem ? error : null;
      });
      widget.app.heard(_camera, pack, _problem, _found);
    });
  }

  @override
  Widget build(BuildContext context) {
    final _Studio app = widget.app;
    final CaveScene? scene = _scene;
    if (scene == null) {
      return _problem.isEmpty ? _RegionLoader('Sampling…', widget.height) : inset(app.problemLine(_problem, _found));
    }
    return _TerrainView(
      area: scene.volume,
      initial: scene.volume.floor + scene.roof,
      savedCamera: app.resourceCameras[_camera],
      saveCamera: (SliceCamera camera) => app.resourceCameras[_camera] = camera,
      atlas: app.widget.atlas,
      height: widget.height,
      caption: widget.name,
      example: false,
      minimal: true,
      sketch: true,
      save: app.saveAs('${loadKey(widget.home.biome).split('/').last}-room'),
    );
  }
}
