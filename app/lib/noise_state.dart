part of 'studio.dart';

class _NoiseState {
  String file = '', section = 'Layer', note = '', error = '', cacheKey = '';
  bool solo = false, exact = false, relief = false, fit = false;
  int x = 0, z = 0, turn = 0, seed = 1337;
  double span = 512, elevation = 1;
  Pack? source;
  NoiseInputs? inputs;
  bool connecting = false, measuring = false;
  MapBounds? selection;
  (int, int)? point;
  String? sampleError;
  NoiseStats? stats;

  /// The document of [file] while no pack has it.
  Json? trial;
  bool holds(Pack pack) => trial != null || inputs?.matches(pack, file) == true;
  Object? _extent, _statsKey;

  /// The size sampled for the current settings. Until then [grid] and [shown]
  /// belong to the settings before them.
  int detail = 0;
  NoiseRequest? shown;
  bool get provisional => !exact && error.isEmpty && detail < 512;
  int _revision = 0;

  List<int> node = [0];
  NoiseColours palette = NoiseColours.terrain;
  NoiseGrid? grid;
  Object? drawn;
  bool drawnRelief = false;
  Pixels? image, histogram;
  NoiseLook get look => (colours: palette, fit: fit, relief: relief, turn: turn % 4, elevation: elevation);
  void reset() {
    x = z = turn = 0;
    span = 512;
    elevation = 1;
    fit = false;
    selection = null;
    point = null;
    note = '';
  }

  String get key => '$file/$x/$z/$span/$seed/${solo ? node : "all"}';
  NoiseRequest request(int size) =>
      NoiseRequest(file, x: x, z: z, span: span, size: size);
  void receive(NoiseGrid? value, NoiseRequest request, int size) {
    grid = value;
    shown = request;
    detail = size;
  }

  void selectFile(String path) {
    if (path != file) {
      file = path;
      grid = null;
      node = [0];
      solo = false;
      section = 'Layer';
    }
  }

  void load(String path, ResourceIndex index, int revision) {
    final pack = index.pack;
    selectFile(path);
    final changed = source == null || inputs?.matches(pack, path) != true ||
        sampleError != null && source != pack || !exact && _revision != revision;
    _revision = revision;
    if (changed) inputs = NoiseInputs(index, path);
    source = pack;
    if (changed || key != cacheKey) {
      connecting = false;
      cacheKey = key;
      error = note = '';
      sampleError = null;
      exact = false;
      detail = 0;
    }
    final extent = (path, x, z, span);
    if (_extent != extent) point = null;
    if (_extent != extent || relief || !measuring) selection = null;
    _extent = extent;
    final field = grid;
    final statistics = (field, palette, selection);
    if (_statsKey != statistics) {
      // Selections and cursor coordinates stay on a fixed 512-cell grid
      // when a quick sketch is replaced by a full or paired sample.
      final box = selection;
      stats = field == null || box == null
          ? field?.stats
          : NoiseStats(
              field,
              MapBounds(
                box.x0 * field.size ~/ 512,
                box.z0 * field.size ~/ 512,
                (box.x1 * field.size / 512).ceil(),
                (box.z1 * field.size / 512).ceil(),
              ),
            );
      histogram = stats?.distribution(palette);
      _statsKey = statistics;
    }
    if (field == null) {
      image = null;
      drawn = null;
    } else if (!relief && drawn != (field, look)) {
      image = (fit ? field.fitted() : field).image(colours: palette);
      drawn = (field, look);
      drawnRelief = false;
    }
  }
}

/// The mounted canvas owns the worker. Detaching a preview removes this
/// canvas, leaving only the independent sampler in the new window.
class _NoiseCanvas extends StatefulWidget {
  final _Studio app;
  final _NoiseState ui;
  final Widget child;

  /// Draws the view again that shows [ui]. The whole app without it.
  final void Function(void Function() change)? redraw;
  const _NoiseCanvas(this.app, this.ui, this.child, {this.redraw});
  @override
  State<_NoiseCanvas> createState() => _NoiseCanvasState();
}

class _NoiseCanvasState extends State<_NoiseCanvas> {
  LiveNoise? live;
  Object? asked, refining, shading;
  SketchJob<NoiseGrid>? _job;
  final LatestSketch<NoiseGrid> _quick = LatestSketch<NoiseGrid>();
  final LatestSketch<Pixels> _relief = LatestSketch<Pixels>();

  /// A coarse field first. It keeps up with a moving slider.
  void sketch() {
    final app = widget.app, ui = widget.ui;
    if (ui.detail > 0 || !ui.provisional) return;
    final Pack source = app.pack;
    final Json? trial = ui.trial;
    final NoiseRequest request = ui.request(96);
    final String key = ui.cacheKey;
    final NoiseInputs? inputs = ui.inputs;
    if (asked == (ui, inputs, key)) return;
    asked = (ui, inputs, key);
    final List<int>? solo = ui.solo ? List<int>.of(ui.node) : null;
    final int seed = ui.seed;
    bool wanted() => mounted && app.mounted && widget.ui == ui && ui.file == request.path && ui.detail == 0;
    bool current() => ui.cacheKey == key && ui.inputs == inputs;
    _quick.ask(() => app.sketches.noise(source, seed, request, solo: solo, override: trial), (NoiseGrid grid) {
      if (wanted()) _set(() => ui.receive(grid, request, current() ? 96 : 0));
    }, (Object error) {
      if (wanted() && current()) _set(() => fail(error));
    });
  }

  void _set(void Function() change) =>
      widget.redraw == null ? widget.app.setState(change) : widget.redraw!(change);

  void fail(Object error) {
    widget.ui
      ..grid = null
      ..error = error is FormatException ? error.message : '$error';
  }

  void shade() {
    final app = widget.app, ui = widget.ui;
    final NoiseGrid? grid = ui.grid;
    final NoiseLook look = ui.look;
    final (NoiseGrid?, NoiseLook) key = (grid, look);
    if (!ui.relief || grid == null || ui.drawn == key || shading == key) return;
    shading = key;
    _relief.ask(() => app.sketches.shade(grid, look), (Pixels image) {
      if (shading == key) shading = null;
      if (!mounted || !app.mounted || widget.ui != ui || !ui.relief || ui.grid == null) return;
      _set(() {
        ui
          ..image = image
          ..drawn = key
          ..drawnRelief = true;
      });
    }, (Object error) {
      if (mounted && app.mounted && widget.ui == ui) _set(() => fail(error));
    });
  }

  void refine() {
    final app = widget.app, ui = widget.ui;
    final key = (ui, ui.inputs, ui.cacheKey, ui.grid);
    if (refining == key || ui.detail == 0 || !ui.provisional) return;
    refining = key;
    _job?.cancel();
    final request = ui.request(512);
    final solo = ui.solo ? List<int>.of(ui.node) : null;
    bool active() =>
        mounted &&
        app.mounted &&
        refining == key &&
        widget.ui == ui &&
        ui.provisional &&
        ui.key == key.$3 &&
        ui.inputs == key.$2 &&
        app.history != null &&
        ui.holds(app.pack);
    Future<void>.delayed(const Duration(milliseconds: 75), () async {
      if (!active()) return;
      try {
        final SketchJob<NoiseGrid> job =
            _job = app.sketches.noise(app.pack, ui.seed, request, solo: solo, override: ui.trial);
        final NoiseGrid grid = await job.result;
        if (active()) _set(() => ui.receive(grid, request, 512));
      } on SketchCancelled {
        return;
      } catch (error) {
        if (active()) _set(() => fail(error));
      }
    });
  }

  void follow() {
    final app = widget.app, ui = widget.ui;
    if (ui.detail == 0) _job?.cancel();
    sketch();
    shade();
    if (ui.solo || !app.host.hasEngine) {
      live?.dispose();
      live = null;
      refine();
      return;
    }
    if (ui.exact) return;
    if (ui.sampleError != null) {
      refine();
      return;
    }
    if (live == null) {
      final worker = app.host.createNoiseWorker();
      if (worker == null) {
        refine();
        return;
      }
      live = LiveNoise(worker, refresh);
    }
    refining = null;
    live!.follow(ui.source!, ui.seed, ui.request(512), inputs: ui.inputs);
  }

  void refresh() {
    final app = widget.app, ui = widget.ui;
    if (!mounted ||
        !app.mounted ||
        app.history == null ||
        !ui.holds(app.pack) ||
        ui.solo ||
        ui.key != ui.cacheKey) {
      return;
    }
    _set(() {
      ui.sampleError = live!.error;
      if (live!.grid case final grid?) {
        ui.receive(grid, ui.request(grid.size), grid.size);
        ui.exact = true;
        ui.error = '';
      }
    });
  }

  @override
  void initState() {
    super.initState();
    follow();
  }

  @override
  void didUpdateWidget(_NoiseCanvas oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.ui != widget.ui) {
      live?.dispose();
      live = null;
      asked = refining = shading = null;
    }
    follow();
  }

  @override
  void dispose() {
    live?.dispose();
    _job?.cancel();
    _quick.close();
    _relief.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
