part of 'studio.dart';

/// The Design tab of a generator.
extension _NoiseEditor on _Studio {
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
    final String key = loadKey(path);
    selectAsset('Use ${nameOf(path).title} in a biome', index.byType['biomes'] ?? const <String>[], '', (
      String file,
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
            heading(nameOf(file).full),
            inspectorField(
              'Minimum offset',
              low,
              (v) => setState(() => low = v),
              live: true,
            ),
            inspectorField(
              'Maximum offset',
              high,
              (v) => setState(() => high = v),
              live: true,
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
              generating ? null : () => sampleNoise(ui),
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
            ...noiseReading(ui, stats, sampling),
            label(
              'Grid   ${data.size} × ${data.size}    Seed   ${ui.seed}    Step   ${(ui.span / data.size).toStringAsPrecision(4)} blocks',
              mono: true,
              muted: true,
              size: 11,
              wrap: true,
            ),
            if (ui.note.isNotEmpty)
              label(ui.note, mono: true, size: 12, wrap: true),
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
          rowItem('Open interpolation', () => openResource('$interp.json'), text: sharedName(interp))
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
            text: sharedName(snippet),
          )
        else if (doc['cliffHeightGenerator'] case final Json cliff) ...[
          rowItem(
            'Cliff generator settings',
            () => jump(['cliffHeightGenerator']),
            text: 'Cliff height · ${layerName(cliff)}',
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
          if (layer is! Json)
            rowItem(
              'Open noise snippet',
              () => openResource('$layer.json'),
              text: sharedName(layer),
            )
          else ...[
            if (style is String)
              rowItem(
                'Open style snippet',
                () => openResource('$style.json'),
                text: sharedName(style),
              )
            else ...[
              rowItem(
                'Choose noise style',
                () => chooseNoise('$id', (s) => source('style', s)),
                text: layerName(layer),
                height: 55,
                leading: style is Json && (style['expression'] ?? style['imageMap']) != null || !noiseAtlas.knows('$id')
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
                for (final (String, String, String) pair in const <(String, String, String)>[
                  ('expressions', 'expression', 'Noise design'),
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
                    'Edit noise design',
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
              if (style is! Json || (style['expression'] ?? style['imageMap']) == null)
                inspectorField(
                  'Style octaves',
                  objectOrEmpty(style)['octaves'] ?? IrisGeneratorStyle.octaves,
                  (v) => styleEdit((d) => d['octaves'] = v),
                  min: IrisGeneratorStyle.octavesRange.min,
                  max: IrisGeneratorStyle.octavesRange.max,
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

  Widget noiseDesigner(double w, double h, Json doc) {
    final _NoiseState ui = noiseStateOf(path);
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
          tool('New noise design', () => newResource(kind: PackKind.noise)),
        ]),
        group('Replace layers'),
        bar([
          for (final name in noiseTemplates.keys)
            action(name, () => buildNoise(name)),
        ]),
      ],
      if (targets.isNotEmpty) ...[
        group('Used by ${targets.length}'),
        for (final Link link in targets.take(12)) linkRow(link),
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
