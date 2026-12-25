part of 'studio.dart';

class _NoiseState {
  /// The samples along each side of a quick picture, and of a finished one.
  static const int quick = 96, fine = 512;
  String file = '', section = 'Layer', note = '', error = '', cacheKey = '';

  /// What Iris found, where [error] is about a file of the pack.
  NoiseProblem? problem;
  bool solo = false, relief = false, fit = false;
  int x = 0, z = 0, turn = 0, seed = 1337;
  double span = 512, elevation = 1;
  Pack? source;
  NoiseInputs? inputs;
  bool connecting = false, measuring = false;
  MapBounds? selection;
  (int, int)? point;
  NoiseStats? stats;

  /// The document of [file] while no pack has it.
  Json? trial;
  bool holds(Pack pack) => trial != null || inputs?.matches(pack, file) == true;

  /// Whether only a world has the values. It reads the file, so it knows neither a trial nor a single layer.
  bool get needsWorld => inputs?.needsWorld == true && trial == null && !solo;
  Object? _extent, _statsKey;

  /// The size sampled for the current settings. Until then [grid] and [shown]
  /// belong to the settings before them.
  int detail = 0;
  NoiseRequest? shown;
  bool get provisional => error.isEmpty && detail < fine;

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

  void fail(Object problem) {
    grid = null;
    error = problemText(problem);
    this.problem = problem is NoiseProblem ? problem : null;
  }

  void load(String path, ResourceIndex index) {
    final pack = index.pack;
    selectFile(path);
    final changed = source == null || inputs?.matches(pack, path) != true || error.isNotEmpty && source != pack;
    if (changed) inputs = NoiseInputs(index, path);
    source = pack;
    if (changed || key != cacheKey) {
      connecting = false;
      cacheKey = key;
      error = note = '';
      problem = null;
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
      // when a quick picture is replaced by a fine one.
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
    final NoiseRequest request = ui.request(_NoiseState.quick);
    final String key = ui.cacheKey;
    final NoiseInputs? inputs = ui.inputs;
    if (asked == (ui, inputs, key)) return;
    asked = (ui, inputs, key);
    final List<int>? solo = ui.solo ? List<int>.of(ui.node) : null;
    final int seed = ui.seed;
    bool wanted() => mounted && app.mounted && widget.ui == ui && ui.file == request.path && ui.detail == 0;
    bool current() => ui.cacheKey == key && ui.inputs == inputs;
    _quick.ask(() => app.sketches.noise(source, seed, request, solo: solo, override: trial), (NoiseGrid grid) {
      if (wanted()) _set(() => ui.receive(grid, request, current() ? _NoiseState.quick : 0));
    }, (Object error) {
      if (wanted() && current()) _set(() => ui.fail(error));
    });
  }

  void _set(void Function() change) {
    widget.redraw == null ? widget.app.setState(change) : widget.redraw!(change);
    final _NoiseState ui = widget.ui;
    if (ui.trial == null) widget.app.heard('Noise ${ui.file}', ui.source!, ui.error, ui.problem);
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
      if (mounted && app.mounted && widget.ui == ui) _set(() => ui.fail(error));
    });
  }

  void refine() {
    final app = widget.app, ui = widget.ui;
    final key = (ui, ui.inputs, ui.cacheKey, ui.grid);
    if (refining == key || ui.detail == 0 || !ui.provisional) return;
    refining = key;
    _job?.cancel();
    final request = ui.request(_NoiseState.fine);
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
        if (active()) _set(() => ui.receive(grid, request, _NoiseState.fine));
      } on SketchCancelled {
        return;
      } catch (error) {
        if (active()) _set(() => ui.fail(error));
      }
    });
  }

  void follow() {
    final app = widget.app, ui = widget.ui;
    if (ui.detail == 0) _job?.cancel();
    if (ui.needsWorld && app.host.hasEngine) {
      if (live == null) {
        if (app.host.createNoiseWorker() case final NoiseWorker worker?) live = LiveNoise(worker, refresh);
      }
      if (ui.provisional) live?.follow(ui.source!, ui.seed, ui.request(_NoiseState.fine), inputs: ui.inputs);
    } else {
      live?.dispose();
      live = null;
      sketch();
      refine();
    }
    shade();
  }

  void refresh() {
    final app = widget.app, ui = widget.ui;
    if (!mounted || !app.mounted || app.history == null || !ui.holds(app.pack) || !ui.needsWorld || ui.key != ui.cacheKey) {
      return;
    }
    _set(() {
      if (live!.grid case final NoiseGrid grid?) {
        ui.receive(grid, ui.request(grid.size), grid.size);
      } else if (live!.error case final String error?) {
        ui.fail(FormatException(error));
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
