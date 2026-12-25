part of 'studio.dart';

extension _NoiseAtlasPicture on _Studio {
  Widget atlasPicture(double w, double h, List<WallPicture> found, WallPicture picture, {required bool alone}) {
    final Widget header = _pictureHeader(found, picture, alone: alone);
    final double body = math.max(1, h - _editorRow);
    if (previewDetached) return stack(<Widget>[header, rule(), _poppedOut(previewKey, body)], gap: 0);
    final _NoiseState ui = noiseUI;
    atlasUI.load(ui, picture, index, inspector, noiseAtlas);
    return _NoiseCanvas(this, ui, stack(<Widget>[
      header,
      rule(),
      Container(
        color: paint.panel,
        height: body,
        child: scroll(
          stack(<Widget>[
            inset(_pictureTools(picture, alone: alone), x: 8, y: 4),
            ..._pictureBody(w, body),
            Container(
              key: ValueKey<String>(picture.key),
              padding: const EdgeInsets.fromLTRB(10, 4, 10, 12),
              child: _pictureFields(w - 20),
            ),
          ], gap: 0),
          body,
          id: 'noise-picture',
          name: picture.name,
        ),
      ),
    ], gap: 0));
  }

  Widget _pictureHeader(List<WallPicture> found, WallPicture picture, {required bool alone}) {
    final int at = found.indexOf(picture);
    void step(int next) => choosePicture(found[next]);
    return viewHeader(
      <Widget>[
        if (alone) tool('Back', closeNoise, icon: ArcaneIcon.arrowLeft),
        if (picture.file case final String file?) fileIcon(file),
        Expanded(
          child: Tooltip(
            message: <String>[picture.name, picture.family, if (picture.detail.isNotEmpty) picture.detail].join(' · '),
            child: label(picture.name, bold: true),
          ),
        ),
        tool('Previous noise', at > 0 ? () => step(at - 1) : null, icon: ArcaneIcon.chevronLeft),
        tool('Next noise', at >= 0 && at + 1 < found.length ? () => step(at + 1) : null, icon: ArcaneIcon.chevronRight),
        if (atlasUI.trial case final StyleTrial trial?)
          action('New terrain shape', () => _newFromStyle(PackKind.terrain, trial.style, trial.generator)),
      ],
      window: picture.file,
      close: alone ? null : tool('Close', closeNoise, icon: ArcaneIcon.x),
    );
  }

  /// A view never changes the pack, so the new file is made in Pack.
  void _newFromStyle(PackKind kind, String style, Json document) {
    switchSide(Side.pack);
    openKind(kind);
    newResource(kind: kind, initial: document, name: words(style.toLowerCase()));
  }

  void _designWithStyle(StyleTrial trial) {
    final (Design design, int noise) = Design.empty.add(
      Sources.noise,
      name: styleName(trial.style),
      data: <String, dynamic>{
        'styleValue': <String, dynamic>{...trial.settings, 'seed': 1},
      },
    );
    _newFromStyle(PackKind.noise, trial.style, design.connect(noise, Design.output, 0).write());
  }

  Future<void> _copyName(WallPicture picture) async {
    final Result<void> copied = await context.services.call(Operation.copy, picture.name);
    if (mounted) setState(() => message = copied.ok ? 'Copied ${picture.name}' : 'Could not copy ${picture.name}');
  }

  Widget _pictureTools(WallPicture picture, {required bool alone}) {
    final _NoiseState ui = noiseUI;
    final Pixels? image = ui.image;
    final bool file = picture.file != null;
    return previewToolbar(<Widget>[
      if (file && canSampleTools && (!host.hasEngine || ui.sampleError != null))
        action('Sample with Iris', generating ? null : () => sampleNoise(ui), primary: true),
      if (alone) ...atlasColours(),
      for (final bool relief in const <bool>[false, true])
        tool(relief ? '3D' : '2D', () => setState(() => ui.relief = relief), active: ui.relief == relief),
      tool('Fit range', () => setState(() => ui.fit = !ui.fit), active: ui.fit, icon: ArcaneIcon.scan),
      if (!ui.relief) measureNoise(ui),
      tool('Reset view', () => setState(ui.reset), icon: ArcaneIcon.rotateCcw),
      if (!ui.provisional && image != null)
        tool(
          'Save noise image',
          () => run(() async {
            await host.save('${loadKey(picture.key).split("/").last.toLowerCase()}-noise.png', image.png());
          }),
          icon: ArcaneIcon.download,
        ),
      tool('Copy name', () => unawaited(_copyName(picture)), icon: ArcaneIcon.copy),
      if (atlasUI.trial case final StyleTrial trial?)
        tool('New noise design', () => _designWithStyle(trial))
      else
        ?needsIris(),
    ]);
  }

  List<Widget> _pictureBody(double w, double h) {
    final _NoiseState ui = noiseUI;
    final NoiseGrid? data = ui.grid;
    final NoiseStats? stats = ui.stats;
    final bool sampling = host.hasEngine && !ui.exact && ui.sampleError == null;
    final double height = math.min(w, math.max(210, h * .55));
    return <Widget>[
      if (viewError.isNotEmpty) inset(hint(viewError)),
      if (ui.sampleError case final String error?) inset(hint('Iris · $error')),
      if (ui.error.isNotEmpty && ui.sampleError == null)
        inset(hint(ui.error))
      else if (ui.image == null)
        _RegionLoader(sampling ? 'Sampling with Iris…' : 'Sampling…', height, failed: false),
      if (ui.image != null && data != null && stats != null) ...<Widget>[
        noiseViewport(ui, height, detached: true),
        inset(
          stack(<Widget>[
            ...noiseReading(ui, stats, sampling),
            if (ui.note.isNotEmpty) label(ui.note, mono: true, size: 12, wrap: true),
          ], gap: 4),
          x: 10,
          y: 5,
        ),
      ],
    ];
  }

  Widget _pictureFields(double w) {
    final _NoiseState ui = noiseUI;
    final StyleTrial? trial = atlasUI.trial;
    Widget number(String name, num value, void Function(num) write, {num? min, num? max, bool decimal = false}) =>
        inspectorField(name, value, (dynamic next) => setState(() => write(next as num)),
            min: min, max: max, decimal: decimal, live: true, width: 72);
    final List<Widget> fields = <Widget>[
      if (trial == null)
        number('Seed', atlasUI.seed, (num next) => atlasUI.seed = next.toInt())
      else
        number('Seed', trial.seed, (num next) => trial.seed = next.toInt()),
      number('Span', double.parse(ui.span.toStringAsPrecision(6)), (num next) => ui.span = next.toDouble(),
          min: 4, max: 65536, decimal: true),
      number('X', ui.x, (num next) => ui.x = next.toInt(), min: -30000000, max: 30000000),
      number('Z', ui.z, (num next) => ui.z = next.toInt(), min: -30000000, max: 30000000),
      if (ui.relief)
        number('3D height', ui.elevation, (num next) => ui.elevation = next.toDouble(),
            min: .01, max: 1.08, decimal: true),
    ];
    final int columns = w < 320 ? 1 : 2;
    return stack(<Widget>[
      if (trial != null) ...<Widget>[
        _trialRow('Zoom', 'zoom', trial.zoom, IrisGeneratorStyle.zoomRange, (num next) => trial.zoom = next.toDouble()),
        _trialRow('Octaves', 'octaves', trial.octaves, IrisGeneratorStyle.octavesRange,
            (num next) => trial.octaves = next.toInt(), whole: true),
        _trialRow('Exponent', 'exponent', trial.exponent, IrisGeneratorStyle.exponentRange,
            (num next) => trial.exponent = next.toDouble()),
      ],
      for (int i = 0; i < fields.length; i += columns)
        Row(spacing: 12, children: <Widget>[
          for (int j = i; j < i + columns; j++)
            Expanded(child: j < fields.length ? fields[j] : const SizedBox.shrink()),
        ]),
    ], gap: 6);
  }

  /// A browser cannot tell 1.0 from 1, so [whole] says which values the setting takes.
  Widget _trialRow(String name, String key, num value, ({num min, num max}) range, void Function(num) write,
      {bool whole = false}) {
    final Json schema = <String, dynamic>{
      'type': whole ? 'integer' : 'number',
      'minimum': range.min,
      if (range.max.isFinite) 'maximum': range.max,
    };
    final SettingScale scale = SettingScale.forField(
        'generators', const <dynamic>['style'], key, schema, const <String, dynamic>{}, advanced: false)!;
    return Row(spacing: 12, children: <Widget>[
      Expanded(
        child: Row(spacing: 6, children: <Widget>[
          SizedBox(width: 72, child: label(name, size: 12, muted: true)),
          Expanded(
            child: Slider(
              label: name,
              min: scale.low.toDouble(),
              max: scale.high.toDouble(),
              value: value.clamp(scale.low, scale.high).toDouble(),
              onChanged: (double next) => setState(() => write(scale.fromSlider(next))),
            ),
          ),
        ]),
      ),
      SizedBox(
        width: 84,
        child: _Scalar(
          name: name,
          value: value,
          schema: schema,
          write: (dynamic next) => setState(() => write(next as num)),
          live: true,
        ),
      ),
    ]);
  }
}
