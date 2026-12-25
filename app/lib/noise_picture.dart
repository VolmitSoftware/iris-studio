part of 'studio.dart';

/// The picture of a noise with its measures, for the editor, the views and the windows.
extension _NoisePicture on _Studio {
  /// The picture of [file] on this side. A window that shows it keeps its own.
  _NoiseState noiseStateOf(String file) {
    if (noiseWindows[file] case final _NoiseState detached?) {
      noiseUI = detached;
    } else if (noiseWindows.containsValue(noiseUI)) {
      noiseUI = _NoiseState()..seed = seed;
    }
    return noiseUI;
  }

  void sampleNoise(_NoiseState ui) {
    setState(() => ui.solo = false);
    ui.load(ui.file, index, noiseAtlas.revision);
    final key = ui.key, request = ui.request(480), source = pack;
    generateView<Float32List>(
      (report) => renderTool(
        NoiseTool(ui.seed, request),
        report,
        () => host.noise(pack, ui.seed, request, report: report),
      ),
      (values) {
        if (source != pack || key != ui.key) return;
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
    final String name = nameOf(ui.file).full;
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
                  message: '$name · Seed ${ui.seed} · X ${ui.x} · Z ${ui.z} · ${ui.span.round()} blocks',
                  child: label(
                    measurement.isEmpty ? name : measurement,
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

  /// What [style] is called: the design or the image that it reads, or the pattern of Iris.
  String noiseName(Object? style) => switch (style) {
    {'expression': final String key} => nameOf('expressions/$key.json').full,
    {'imageMap': final String key} => nameOf('image-maps/$key.json').full,
    final Json own => '${own['style'] ?? IrisGeneratorStyle.style}',
    final String shared => sharedName(shared),
    _ => '${IrisNoiseGenerator.style['style']}',
  };

  String layerName(Object? layer) => layer is Json ? noiseName(layer['style']) : sharedName(layer);

  Widget measureNoise(_NoiseState ui) => tool(
    'Measure area',
    () => setState(() => ui.measuring = !ui.measuring),
    icon: ArcaneIcon.squareDashed,
    active: ui.measuring,
    tip: 'Measure a rectangle · Left-drag to select · Middle-drag to pan · Right-click to clear',
  );

  /// The chart of the values and what is known about them.
  List<Widget> noiseReading(_NoiseState ui, NoiseStats stats, bool sampling) => [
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
  ];
}
