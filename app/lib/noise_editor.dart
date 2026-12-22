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
  const _NoiseCanvas(this.app, this.ui, this.child);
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
    final Pack source = ui.source!;
    final NoiseRequest request = ui.request(96);
    final String key = ui.cacheKey;
    final NoiseInputs? inputs = ui.inputs;
    if (asked == (ui, inputs, key)) return;
    asked = (ui, inputs, key);
    final List<int>? solo = ui.solo ? List<int>.of(ui.node) : null;
    final int seed = ui.seed;
    bool wanted() => mounted && app.mounted && widget.ui == ui && ui.file == request.path && ui.detail == 0;
    bool current() => ui.cacheKey == key && ui.inputs == inputs;
    _quick.ask(() => app.sketches.noise(source, seed, request, solo: solo), (NoiseGrid grid) {
      if (wanted()) app.setState(() => ui.receive(grid, request, current() ? 96 : 0));
    }, (Object error) {
      if (wanted() && current()) app.setState(() => fail(error));
    });
  }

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
      app.setState(() {
        ui
          ..image = image
          ..drawn = key
          ..drawnRelief = true;
      });
    }, (Object error) {
      if (mounted && app.mounted && widget.ui == ui) app.setState(() => fail(error));
    });
  }

  void refine() {
    final app = widget.app, ui = widget.ui;
    final key = (ui, ui.inputs, ui.cacheKey, ui.grid);
    if (refining == key || ui.detail == 0 || !ui.provisional) return;
    refining = key;
    _job?.cancel();
    final source = ui.source!, request = ui.request(512);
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
        ui.inputs!.matches(app.pack, ui.file);
    Future<void>.delayed(const Duration(milliseconds: 75), () async {
      if (!active()) return;
      try {
        final SketchJob<NoiseGrid> job =
            _job = app.sketches.noise(source, ui.seed, request, solo: solo);
        final NoiseGrid grid = await job.result;
        if (active()) app.setState(() => ui.receive(grid, request, 512));
      } on SketchCancelled {
        return;
      } catch (error) {
        if (active()) app.setState(() => fail(error));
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
    live!.follow(app.pack, ui.seed, ui.request(512), inputs: ui.inputs);
  }

  void refresh() {
    final app = widget.app, ui = widget.ui;
    if (!mounted ||
        !app.mounted ||
        app.history == null ||
        ui.inputs?.matches(app.pack, ui.file) != true ||
        ui.solo ||
        ui.key != ui.cacheKey) {
      return;
    }
    app.setState(() {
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

extension _NoiseEditor on _Studio {
  void sampleNoise() {
    final ui = noiseUI;
    setState(() => ui.solo = false);
    ui.load(path, index, noiseAtlas.revision);
    final key = ui.key, request = ui.request(480), source = pack;
    generateView<Float32List>(
      (report) => renderTool(
        NoiseTool(ui.seed, request),
        report,
        () => host.noise(pack, ui.seed, request, report: report),
      ),
      (values) {
        if (source != pack || key != ui.key || path != request.path) return;
        ui.receive(NoiseGrid(values, request.size), request, request.size);
        ui.exact = true;
        ui.sampleError = null;
        ui.error = ui.note = '';
      },
    );
  }

  void chooseNoise(String selected, void Function(String) update) {
    final SettingValues values = widget.schemas.values;
    unawaited(assets.styles(values.noiseNames.toSet()).catchError(assetsFailed));
    pickChoice(
      'Noise styles',
      selected,
      values.noise,
      update,
      art: (Choice style) => picture(
        noiseAtlas.icon(style.key),
        width: 57,
        height: 57,
        alt: '',
      ),
      artHeight: 64,
    );
  }

  void buildNoise(String template) {
    final ui = noiseUI;
    mutate((d) {
      NoiseGraph(d).replace(template);
      ui.node = [0];
      ui.section = 'Layer';
      ui.solo = false;
    });
  }

  void noiseBand() {
    final key = loadKey(path);
    selectAsset('Use $key in a biome', index.byType['biomes'] ?? [], '', (
      file,
    ) {
      final doc = pack.read(file);
      final source = doc['generators'];
      if (source != null && source is! List) {
        setState(
          () => message = 'Open the biome settings to edit its generators.',
        );
        return;
      }
      final links = source is List ? source : [];
      final pos = links.indexWhere((e) => e is Map && e['generator'] == key);
      final existing = pos < 0 ? {} : links[pos] as Map;
      var low = pos < 0
          ? 4
          : existing['min'] is int
          ? existing['min'] as int
          : IrisBiomeGeneratorLink.min;
      var high = pos < 0
          ? 42
          : existing['max'] is int
          ? existing['max'] as int
          : IrisBiomeGeneratorLink.max;
      final num sea = numberOr(
        pack.read(pack.dimension)['fluidHeight'],
        IrisDimension.fluidHeight,
      );
      panel(
        'Terrain band',
        (w, h) => scroll(
          stack([
            heading(loadKey(file)),
            hint(
              'The range controls the height of $key relative to sea level. Other generator groups can add height.',
            ),
            inspectorField(
              'Minimum offset',
              low,
              (v) => setState(() => low = v),
            ),
            inspectorField(
              'Maximum offset',
              high,
              (v) => setState(() => high = v),
            ),
            hint(
              low > high
                  ? 'The minimum must be at or below the maximum.'
                  : 'Y ${sea + low} to ${sea + high} at sea level $sea',
            ),
            bar([
              action(
                pos < 0 ? 'Add terrain band' : 'Update terrain band',
                low > high
                    ? null
                    : () {
                        closePanel();
                        mutate((biome) {
                          final entries = biome.putIfAbsent(
                            'generators',
                            () => <dynamic>[],
                          ) as List;
                          final band = <String, dynamic>{
                            ...existing,
                            'generator': key,
                            'min': low,
                            'max': high,
                          };
                          if (pos < 0) {
                            entries.add(band);
                          } else {
                            entries[pos] = band;
                          }
                        }, resource: file);
                      },
                primary: true,
              ),
              tool('Open biome', () => openResource(file)),
            ]),
          ]),
          h,
        ),
      );
    });
  }

  Widget noiseViewport(_NoiseState ui, double h, {bool detached = false}) {
    final data = ui.grid!, image = ui.image!, shown = ui.shown!;
    if (ui.point case (final u, final v)) {
      final i = u * data.size ~/ 512, j = v * data.size ~/ 512;
      final sx = shown.x + (i - data.size ~/ 2) * shown.span / data.size;
      final sz = shown.z + (j - data.size ~/ 2) * shown.span / data.size;
      ui.note =
          'X ${sx.toStringAsFixed(1)}   Z ${sz.toStringAsFixed(1)}   value ${data.at(i, j).toStringAsFixed(5)}';
    }
    return LayoutBuilder(
      builder: (context, bounds) {
        final width = bounds.maxWidth;
        final height = detached
            ? h
            : math.min(width * .88, math.max(210.0, h * .55));
        if (ui.drawnRelief) {
          return TerrainFrame.still(
            image,
            height,
            'Noise terrain',
            ui.file,
            rotate: (d) => setState(() => ui.turn = (ui.turn + d) % 4),
          ).widget();
        }
        return _FieldView(
          image,
          'Noise samples',
          width,
          height,
          (x: shown.x, z: shown.z, span: shown.span),
          (area) => setState(() {
            ui.x = area.x;
            ui.z = area.z;
            ui.span = area.span;
          }),
          size: 512,
          overscan: 1.25,
          key: ValueKey(ui.file),
          selection: ui.selection,
          select: ui.measuring
              ? (box) => setState(() {
                  ui.selection = box;
                  ui.point = null;
                  ui.note = '';
                })
              : null,
          pick: (p) => setState(
            () => ui.point = (
              p.x.floor().clamp(0, 511),
              p.z.floor().clamp(0, 511),
            ),
          ),
        );
      },
    );
  }

  Widget detachedNoise(_NoiseState ui, double h) {
    ui.load(ui.file, index, noiseAtlas.revision);
    final height = math.max(1.0, h - 35);
    final error = ui.sampleError ?? ui.error;
    final pending =
        host.hasEngine && !ui.exact && !ui.solo && ui.sampleError == null;
    final status = ui.exact
        ? 'Iris'
        : pending
        ? 'Iris…'
        : ui.solo
        ? 'Solo'
        : ui.provisional
        ? 'Refining…'
        : 'Sketch';
    final waiting = pending || error.isEmpty;
    final surface = ui.image != null
        ? noiseViewport(ui, height, detached: true)
        : _RegionLoader(
            pending ? 'Sampling with Iris…' : waiting ? 'Sampling…' : error,
            height,
            failed: !waiting,
          );
    final stats = ui.stats;
    final measurement = ui.selection != null && stats != null
        ? '${stats.box.samples} selected · Mean ${stats.mean.toStringAsFixed(4)}'
        : ui.note;
    return _NoiseCanvas(
      this,
      ui,
      stack([
        Container(
          height: 34,
          color: paint.panel,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Row(
            spacing: 5,
            children: [
              Expanded(
                child: Tooltip(
                  message:
                      '${ui.file} · Seed ${ui.seed} · X ${ui.x} · Z ${ui.z} · ${ui.span.round()} blocks',
                  child: label(
                    measurement.isEmpty ? ui.file : measurement,
                    size: 12,
                    bold: true,
                  ),
                ),
              ),
              Tooltip(
                message: error.isNotEmpty && !pending
                    ? error
                    : 'Seed ${ui.seed}',
                child: label(status, muted: true, size: 11),
              ),
              tool(
                ui.relief ? '2D' : '3D',
                () => setState(() => ui.relief = !ui.relief),
              ),
              if (!ui.relief) measureNoise(ui),
              tool(
                'Reset view',
                () => setState(ui.reset),
                icon: ArcaneIcon.rotateCcw,
              ),
              if (!ui.provisional && ui.image != null)
                tool(
                  'Save noise image',
                  () => run(() async {
                    await host.save(
                      '${loadKey(ui.file).split("/").last}-noise.png',
                      ui.image!.png(),
                    );
                  }),
                  icon: ArcaneIcon.download,
                ),
              tool(
                'Dock Preview',
                () => dock(ui.file),
                icon: ArcaneIcon.panelRight,
              ),
            ],
          ),
        ),
        rule(),
        surface,
      ], gap: 0),
    );
  }

  Widget measureNoise(_NoiseState ui) => tool(
    'Measure area',
    () => setState(() => ui.measuring = !ui.measuring),
    icon: ArcaneIcon.squareDashed,
    active: ui.measuring,
    tip: 'Measure a rectangle · Left-drag to select · Middle-drag to pan · Right-click to clear',
  );

  Widget noiseCanvas(double h) {
    final ui = noiseUI, data = ui.grid, image = ui.image, stats = ui.stats;
    final automatic = host.hasEngine && !ui.solo;
    final sampling = automatic && !ui.exact && ui.sampleError == null;
    return stack([
      inset(
        previewToolbar([
          if (canSampleTools && (!host.hasEngine || ui.sampleError != null))
            action(
              'Sample with Iris',
              generating ? null : sampleNoise,
              primary: true,
            ),
          for (final p in NoiseColours.values)
            tool(
              p.palette.label,
              () => setState(() => ui.palette = p),
              active: ui.palette == p,
            ),
          for (final r in [false, true])
            tool(
              r ? '3D' : '2D',
              () => setState(() => ui.relief = r),
              active: ui.relief == r,
            ),
          tool(
            'Fit range',
            () => setState(() => ui.fit = !ui.fit),
            active: ui.fit,
            icon: ArcaneIcon.scan,
            tip: 'Stretch the sampled range for display only',
          ),
          if (!ui.relief) measureNoise(ui),
          tool(
            'Reset view',
            () => setState(ui.reset),
            icon: ArcaneIcon.rotateCcw,
          ),
          if (!ui.provisional && data != null && data.invalid == 0)
            tool('Create heightmap', imageFromNoise),
          if (!ui.provisional && image != null)
            tool(
              'Save noise image',
              () => run(() async {
                await host.save(
                  '${loadKey(path).split("/").last}-noise.png',
                  image.png(),
                );
              }),
              icon: ArcaneIcon.download,
            ),
        ]),
        x: 8,
        y: 4,
      ),
      if (viewError.isNotEmpty) inset(hint(viewError)),
      if (ui.sampleError case final error?) inset(hint('Iris · $error')),
      if (image == null && (sampling || ui.error.isEmpty))
        _RegionLoader(
          sampling ? 'Sampling with Iris…' : 'Sampling…',
          math.max(210.0, h * .55),
          failed: false,
        )
      else if (ui.error.isNotEmpty && ui.sampleError == null)
        inset(hint(ui.error)),
      if (image != null && data != null && stats != null) ...[
        noiseViewport(ui, h),
        inset(
          stack([
            if (ui.histogram != null)
              picture(
                ui.histogram!,
                alt: 'Samples from zero to one',
                height: 32,
                fillWidth: true,
              ),
            bar([
              label(
                ui.exact
                    ? 'Iris'
                    : ui.solo
                    ? 'Layer sketch'
                    : sampling
                    ? 'Sketch · Sampling with Iris…'
                    : ui.provisional
                    ? 'Refining sketch…'
                    : 'Sketch',
                bold: true,
                size: 12,
              ),
              if (ui.selection != null)
                label(
                  '${stats.box.samples} selected',
                  size: 12,
                  color: paint.link,
                ),
              if (stats.count > 0) ...[
                hint(
                  '${stats.min.toStringAsFixed(4)} – ${stats.max.toStringAsFixed(4)}',
                ),
                hint('Mean ${stats.mean.toStringAsFixed(4)}'),
              ],
              hint('${stats.clipped} clipped   ${stats.invalid} invalid'),
              hint('X ${ui.x}   Z ${ui.z}   ${ui.span.round()} blocks'),
            ], gap: 12),
            label(
              'Grid   ${data.size} × ${data.size}    Seed   ${ui.seed}    Step   ${(ui.span / data.size).toStringAsPrecision(4)} blocks',
              mono: true,
              muted: true,
              size: 11,
              wrap: true,
            ),
            if (ui.measuring && !ui.relief)
              hint(
                'Left-drag to measure · Middle-drag to pan · Right-click to clear',
              ),
            if (ui.note.isNotEmpty)
              label(ui.note, mono: true, size: 12, wrap: true),
            if (ui.fit)
              hint(
                'Display fitted to the measured range. Values and histogram use the original scale.',
              ),
            if (!ui.exact && !sampling && fileType != 'expressions')
              hint(
                ui.solo
                    ? 'Turn off Solo to see the combined field.'
                    : 'Sketch from cached style samples.',
              ),
          ], gap: 4),
          x: 10,
          y: 5,
        ),
      ],
    ], gap: 0);
  }

  Widget noiseControls(NoiseGraph graph) {
    final ui = noiseUI, doc = graph.doc;
    final indices = ui.node;
    final layer = graph.at(indices);
    final nodes = graph.nodes().toList();
    final trail = NoiseGraph.trail(indices);
    void onLayer(void Function(Json) write) =>
        mutate((d) => write(NoiseGraph(d).at(indices)));
    void field(String key, dynamic value) => onLayer((d) => d[key] = value);
    void styleEdit(void Function(Json) write) => onLayer((d) {
      final style = d.putIfAbsent(
        'style',
        () => <String, dynamic>{'style': IrisNoiseGenerator.style['style']},
      );
      if (style is! Json) {
        throw const FormatException('Open the linked style first.');
      }
      write(style);
    });
    void source(String key, String value) => styleEdit((d) {
      d
        ..remove('expression')
        ..remove('imageMap');
      d[key] = value;
    });
    void add(bool child) => chooseNoise(
      '',
      (style) => mutate((d) {
        final g = NoiseGraph(d);
        ui.node = g.add(child ? indices : [], {
          'style': {'style': style},
          'seed': 311 + nodes.length,
        });
        ui.section = 'Layer';
      }),
    );
    void move(int delta, {bool remove = false, bool copy = false}) =>
        mutate((d) {
          ui.node = NoiseGraph(d)
              .move(indices, delta, duplicate: copy, remove: remove);
        });
    final style = layer is Json ? layer['style'] : null;
    final id = style is Json
        ? style['style'] ?? IrisGeneratorStyle.style
        : IrisNoiseGenerator.style['style'];
    final parent = indices.isEmpty
        ? <int>[]
        : indices.sublist(0, indices.length - 1);
    final siblings = graph.at(parent);
    final rows = siblings is Map
        ? siblings[parent.isEmpty ? 'composite' : 'fracture']
        : null;
    final count = rows is List ? rows.length : 0;
    final _Fields interpolation = _Fields(this, doc, trail: <dynamic>['interpolator'], prefix: 'Interpolator');
    final Object? interp = interpolation.object;
    return stack([
      bar([
        for (final option in ['Layer', 'Output', 'View'])
          tool(
            option,
            () => setState(() {
              ui.section = option;
              ui.connecting = false;
            }),
            tab: true,
            active: ui.section == option,
          ),
      ], gap: 2),
      if (ui.section == 'View')
        previewGridFields()
      else if (ui.section == 'Output') ...[
        heading('Composite output'),
        enumRow(
          'combine',
          flagOr(doc['multiplicitive'], IrisGenerator.multiplicitive)
              ? 'Multiply'
              : 'Average',
          ['Average', 'Multiply'],
          (v) => mutate((d) => d['multiplicitive'] = v == 'Multiply'),
        ),
        for (final (String key, num fallback) in const [
          ('seed', IrisGenerator.seed),
          ('zoom', IrisGenerator.zoom),
          ('opacity', IrisGenerator.opacity),
          ('exponent', IrisGenerator.exponent),
          ('surfaceDetail', IrisGenerator.surfaceDetail),
          ('offsetX', IrisGenerator.offsetX),
          ('offsetZ', IrisGenerator.offsetZ),
        ])
          _Fields(
            this,
            doc,
            prefix: 'Generator',
          ).number(key, fallback, width: 137),
        group('Interpolation'),
        if (interp is String)
          rowItem(interp, () => openResource('$interp.json'))
        else ...[
          interpolation.options(
            'function',
            '${IrisGenerator.interpolator['function']}',
            title: 'Interpolation',
          ),
          interpolation.number(
            'horizontalScale',
            IrisGenerator.interpolator['horizontalScale'] as num,
            title: 'Horizontal scale',
            width: 137,
          ),
        ],
        group('Cliffs and cells'),
        for (final (String key, double fallback) in const [
          ('cliffHeightMin', IrisGenerator.cliffHeightMin),
          ('cliffHeightMax', IrisGenerator.cliffHeightMax),
          ('cellFractureHeight', IrisGenerator.cellFractureHeight),
          ('cellFractureZoom', IrisGenerator.cellFractureZoom),
          ('cellFractureShuffle', IrisGenerator.cellFractureShuffle),
          ('cellPercentSize', IrisGenerator.cellPercentSize),
        ])
          _Fields(this, doc).number(key, fallback, width: 137),
        if (doc['cliffHeightGenerator'] case final String snippet)
          rowItem(
            'Open cliff generator',
            () => openResource('$snippet.json'),
            text: snippet,
          )
        else if (doc['cliffHeightGenerator'] case final Json cliff) ...[
          rowItem(
            'Cliff generator settings',
            () => jump(['cliffHeightGenerator']),
            text: 'Cliff height · ${NoiseGraph.label(cliff)}',
            trailing: ArcaneIcon.pencil(size: IconSize.sm),
          ),
          _Fields(
            this,
            doc,
            trail: ['cliffHeightGenerator'],
            prefix: 'Cliff',
          ).number('zoom', IrisNoiseGenerator.zoom, title: 'Cliff zoom', width: 137),
          tool(
            'Reset cliff source',
            () => mutate((d) => d.remove('cliffHeightGenerator')),
          ),
        ] else
          rowItem(
            'Choose cliff source',
            () => chooseNoise(
              '${IrisNoiseGenerator.style['style']}',
              (name) => mutate((d) {
                d['cliffHeightGenerator'] = {
                  'seed': 0,
                  'style': {'style': name},
                };
              }),
            ),
            leading: ArcaneIcon.plus(size: IconSize.sm),
            tip: 'Vary the step size between cliffHeightMin and cliffHeightMax',
          ),
      ] else ...[
        bar([
          action('Add layer', () => add(false)),
          if (indices.isNotEmpty && layer is Json)
            action('Add fracture', () => add(true)),
        ]),
        if (nodes.isEmpty)
          hint('Choose a layer or start with a noise template.'),
        noiseTree(graph, nodes),
        if (indices.isNotEmpty && layer != null) ...[
          bar([
            tool(
              'Move noise up',
              indices.last == 0 ? null : () => move(-1),
              icon: ArcaneIcon.arrowUp,
            ),
            tool(
              'Move noise down',
              indices.last + 1 >= count ? null : () => move(1),
              icon: ArcaneIcon.arrowDown,
            ),
            tool(
              'Duplicate noise',
              () => move(1, copy: true),
              icon: ArcaneIcon.copy,
            ),
            tool(
              'Remove noise',
              () => move(0, remove: true),
              icon: ArcaneIcon.x,
            ),
            tool(
              'Solo',
              () => setState(() => ui.solo = !ui.solo),
              active: ui.solo,
            ),
            tool('Settings for layer', () => jump(trail)),
          ], gap: 1),
          rule(),
          label(
            settingPointer(trail),
            mono: true,
            size: 12,
            muted: true,
            selectable: true,
            wrap: true,
          ),
          if (layer is! Json)
            rowItem(
              'Open noise snippet',
              () => openResource('$layer.json'),
              text: '$layer',
            )
          else ...[
            if (style is String)
              rowItem(
                'Open style snippet',
                () => openResource('$style.json'),
                text: style,
              )
            else ...[
              rowItem(
                'Choose noise style',
                () => chooseNoise('$id', (s) => source('style', s)),
                text: NoiseGraph.label(layer),
                height: 55,
                leading: !noiseAtlas.knows('$id')
                    ? null
                    : picture(
                        noiseAtlas.icon('$id'),
                        alt: 'Style preview',
                        width: 46,
                        height: 46,
                      ),
                trailing: ArcaneIcon.chevronDown(size: IconSize.xs),
              ),
              bar([
                for (final pair in [
                  ('expressions', 'expression', 'Expression'),
                  ('image-maps', 'imageMap', 'Image map'),
                ])
                  tool(
                    pair.$3,
                    () => pickChoice(
                      pair.$3,
                      style is Json ? '${style[pair.$2] ?? ''}' : '',
                      widget.schemas.values.resource(pair.$1, index),
                      (s) => source(pair.$2, s),
                      other: createResource(
                        type: pair.$1,
                        linked: (next, key) {
                          final root = next.read(path);
                          final data = NoiseGraph(root)
                              .at(indices)
                              .putIfAbsent('style', () => <String, dynamic>{});
                          data
                            ..remove('expression')
                            ..remove('imageMap');
                          data[pair.$2] = key;
                          change(() => history!.edit(next.write(path, root)));
                        },
                      ),
                    ),
                    active: style is Json && style.containsKey(pair.$2),
                  ),
              ]),
              if (style is Json) ...[
                if (style['expression'] is String)
                  tool(
                    'Edit expression',
                    () => openResource(
                      'expressions/${style["expression"]}.json',
                      section: 'Design',
                    ),
                  ),
                if (style['imageMap'] is String)
                  tool(
                    'Edit image map',
                    () => openResource(
                      'image-maps/${style["imageMap"]}.json',
                      section: 'Design',
                    ),
                  ),
              ],
              inspectorField(
                'Style zoom',
                objectOrEmpty(style)['zoom'] ?? plain(IrisGeneratorStyle.zoom),
                (v) => styleEdit((d) => d['zoom'] = v),
                decimal: true,
                min: IrisGeneratorStyle.zoomRange.min,
              ),
              inspectorField(
                'Style exponent',
                objectOrEmpty(style)['exponent'] ??
                    plain(IrisGeneratorStyle.exponent),
                (v) => styleEdit((d) => d['exponent'] = v),
                decimal: true,
                min: IrisGeneratorStyle.exponentRange.min,
                max: IrisGeneratorStyle.exponentRange.max,
              ),
              inspectorField(
                'Cell frequency',
                objectOrEmpty(style)['cellularFrequency'] ??
                    plain(IrisGeneratorStyle.cellularFrequency),
                (v) => styleEdit((d) => d['cellularFrequency'] = v),
                decimal: true,
                min: IrisGeneratorStyle.cellularFrequencyRange.min,
              ),
              if (style is Json &&
                  style['cellularFrequency'] is num &&
                  style['cellularFrequency'] > 0)
                inspectorField(
                  'Cell zoom',
                  style['cellularZoom'] ?? plain(IrisGeneratorStyle.cellularZoom),
                  (v) => styleEdit((d) => d['cellularZoom'] = v),
                  decimal: true,
                  min: .00001,
                ),
              if (style is Json && style['seed'] is int)
                Row(
                  children: [
                    Expanded(
                      child: inspectorField(
                        'Style seed',
                        style['seed'],
                        (v) => styleEdit((d) => d['seed'] = v),
                      ),
                    ),
                    tool(
                      'Inherit seed',
                      () => styleEdit((d) => d.remove('seed')),
                      icon: ArcaneIcon.x,
                    ),
                  ],
                )
              else
                rowItem(
                  'Set style seed',
                  () => styleEdit((d) => d['seed'] = layer['seed'] ?? IrisNoiseGenerator.seed),
                  leading: ArcaneIcon.plus(size: IconSize.sm),
                  tip: 'Use the same seed on multiple styles to align their patterns',
                ),
              noiseStyleChain(graph, trail),
            ],
            group(
              '${indices.length > 1 ? "Fracture" : "Layer"} ${indices.last + 1}',
            ),
            _switch(
              label: 'Enabled',
              value: flagOr(layer['enabled'], IrisNoiseGenerator.enabled),
              onChanged: (v) => field('enabled', v),
            ),
            for (final (String key, num fallback) in const [
              ('seed', IrisNoiseGenerator.seed),
              ('zoom', IrisNoiseGenerator.zoom),
              ('opacity', IrisNoiseGenerator.opacity),
              ('octaves', IrisNoiseGenerator.octaves),
              ('exponent', IrisNoiseGenerator.exponent),
              ('offsetX', IrisNoiseGenerator.offsetX),
              ('offsetZ', IrisNoiseGenerator.offsetZ),
              ('offsetY', IrisNoiseGenerator.offsetY),
            ])
              _Fields(
                this,
                doc,
                trail: trail,
                prefix: 'Layer',
              ).number(key, fallback),
            for (final (String key, bool fallback) in const [
              ('negative', IrisNoiseGenerator.negative),
              ('parametric', IrisNoiseGenerator.parametric),
              ('bezier', IrisNoiseGenerator.bezier),
              ('sinCentered', IrisNoiseGenerator.sinCentered),
            ])
              _switch(
                label: words(key),
                value: flagOr(layer[key], fallback),
                onChanged: (v) => field(key, v),
              ),
          ],
        ],
      ],
    ], gap: 6);
  }

  Widget previewGridFields() {
    final ui = noiseUI;
    return stack([
      group('Preview'),
      inspectorField(
        'Preview seed',
        ui.seed,
        (v) => setState(() => ui.seed = v),
      ),
      inspectorField(
        'Center X',
        ui.x,
        (v) => setState(() => ui.x = v),
        min: -30000000,
        max: 30000000,
      ),
      inspectorField(
        'Center Z',
        ui.z,
        (v) => setState(() => ui.z = v),
        min: -30000000,
        max: 30000000,
      ),
      inspectorField(
        'Span in blocks',
        ui.span,
        (v) => setState(() => ui.span = v),
        decimal: true,
        min: 4,
        max: 65536,
      ),
      inspectorField(
        '3D height',
        ui.elevation,
        (v) => setState(() => ui.elevation = v),
        decimal: true,
        min: .01,
        max: 1.08,
      ),
      hint(
        'Scroll to zoom. Pan with the arrow keys or left drag. Right drag rotates the relief. Click a point in 2D to inspect its value.',
      ),
    ], gap: 6);
  }

  Widget expressionInspector(Json doc) {
    void variable() {
      var name = '';
      panel('Add variable', (w, h) {
        final valid =
            RegExp(r'^[a-zA-Z][a-zA-Z0-9_]*$').hasMatch(name) &&
            !['x', 'y', 'z', 'pi', 'euler'].contains(name) &&
            !(doc['variables'] is List &&
                (doc['variables'] as List).any(
                  (v) => v is Map && v['name'] == name,
                ));
        return stack([
          TextInput(
            label: 'Variable name',
            value: name,
            onChanged: (v) => setState(() => name = v),
          ),
          if (!valid) hint('Use a unique name starting with a letter.'),
          bar([
            action(
              'Add constant',
              !valid
                  ? null
                  : () {
                      closePanel();
                      mutate(
                        (d) => d
                            .putIfAbsent('variables', () => <dynamic>[])
                            .add({'name': name, 'staticValue': 1}),
                      );
                    },
              primary: true,
            ),
          ]),
        ]);
      });
    }

    void remove(String field, int i) => mutate((d) {
      final list = d[field] as List;
      list.removeAt(i);
      if (list.isEmpty) d.remove(field);
    });
    return stack([
      heading('Expression'),
      hint(
        'In 2D, x and y correspond to world X and Z. A formula can return values outside 0 to 1.',
      ),
      group('Formula templates'),
      bar([
        for (final t in expressionTemplates.entries)
          tool(
            t.key,
            () => mutate((d) => d['expression'] = t.value),
            active: doc['expression'] == t.value,
          ),
      ]),
      for (final field in ['variables', 'functions']) ...[
        Row(
          children: [
            Expanded(child: group(words(field))),
            tool(
              'Add $field',
              field == 'variables'
                  ? variable
                  : () => chooseNoise(
                      '',
                      (style) => mutate((d) {
                        final list =
                            d.putIfAbsent(field, () => <dynamic>[]) as List;
                        var n = 1;
                        while (list.any(
                          (e) => e is Map && e['name'] == 'sample$n',
                        )) {
                          n++;
                        }
                        list.add({
                          'name': 'sample$n',
                          'styleValue': {'style': style},
                          'args': 2,
                        });
                      }),
                    ),
              icon: ArcaneIcon.plus,
            ),
          ],
        ),
        if (doc[field] is List)
          for (final (i, v) in (doc[field] as List).indexed) ...[
            Row(
              children: [
                Expanded(
                  child: rowItem(
                    'Open $field $i',
                    () => jump([field, i]),
                    text: v is Json ? '${v["name"]}' : '$v',
                  ),
                ),
                tool(
                  'Remove $field $i',
                  () => remove(field, i),
                  icon: ArcaneIcon.x,
                ),
              ],
            ),
            if (v is Json && v.containsKey('staticValue'))
              inspectorField(
                'Constant ${v["name"]}',
                v['staticValue'],
                (n) => mutate((d) => d[field][i]['staticValue'] = n),
                title: 'Value',
                decimal: true,
              ),
          ],
      ],
      rule(),
      previewGridFields(),
    ], gap: 7);
  }

  Widget noiseDesigner(double w, double h, Json doc) {
    if (noiseWindows[path] case final detached?) {
      noiseUI = detached;
    } else if (noiseWindows.containsValue(noiseUI)) {
      noiseUI = _NoiseState()..seed = seed;
    }
    final ui = noiseUI;
    final formula = fileType == 'expressions';
    final graph = NoiseGraph(doc);
    ui.selectFile(path);
    if (!formula && (ui.node.isEmpty || graph.at(ui.node) == null)) {
      ui.node = graph.nodes().firstOrNull ?? [];
      ui.solo = false;
    }
    ui.load(path, index, noiseAtlas.revision);
    final targets = index.usedBy[path] ?? [];
    final actions = stack([
      if (formula) ...[
        inspectorField(
          'Formula',
          doc['expression'] ?? '',
          (value) => mutate((d) => d['expression'] = value),
          inline: false,
        ),
        label(
          '${doc["expression"] ?? ""}',
          mono: true,
          wrap: true,
          muted: true,
          size: 12,
        ),
      ] else ...[
        bar([
          heading(
            flagOr(doc['multiplicitive'], IrisGenerator.multiplicitive)
                ? 'Multiply layers'
                : 'Weighted average',
          ),
          action('Use in biome', noiseBand),
          tool(
            'New expression',
            () => newResource(
              type: 'expressions',
              initial: {'expression': expressionTemplates['Rings']},
            ),
          ),
        ]),
        group('Replace layers'),
        bar([
          for (final name in noiseTemplates.keys)
            action(name, () => buildNoise(name)),
        ]),
      ],
      if (targets.isNotEmpty) ...[
        group('Used by ${targets.length}'),
        for (final link in targets.take(12))
          rowItem(
            link.from,
            () => openResource(
              link.from,
              trail: link.trail.take(link.trail.length - 1).toList(),
            ),
            leading: fileIcon(link.from),
          ),
      ],
    ], gap: 5);
    final inspector = formula ? expressionInspector(doc) : noiseControls(graph);
    return splitView(
      w,
      h,
      previewDetached
          ? const SizedBox.shrink()
          : stack([
              _NoiseCanvas(this, ui, noiseCanvas(h)),
              inset(actions),
            ], gap: 0),
      previewDetached ? stack([actions, rule(), inspector]) : inspector,
      width: 344,
      id: 'noise-$path',
    );
  }
}
