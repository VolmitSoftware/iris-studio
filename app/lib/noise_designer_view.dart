part of 'studio.dart';

/// The Design tab of an expression. It redraws alone while a slider moves.
class _DesignView extends StatefulWidget {
  final _Studio app;
  final double width, height;
  const _DesignView(this.app, this.width, this.height);
  @override
  State<_DesignView> createState() => _DesignViewState();
}

class _DesignViewState extends State<_DesignView> {
  late final _DesignState _ui = widget.app.designUI;
  void redraw() => setState(() {});

  @override
  void initState() {
    super.initState();
    _ui.view = this;
  }

  @override
  void dispose() {
    if (_ui.view == this) _ui.view = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.app._designLayout(widget.width, widget.height);
}

/// A finished mix as land.
class _MixCard extends StatelessWidget {
  final _Studio app;
  final String name;
  final double width;
  const _MixCard(this.app, this.name, this.width, {super.key});

  SketchJob<Pixels> _draw() => SketchSteps.job((SketchSteps steps) async {
    final NoiseGrid land = await steps(app.sketches.noise(app.pack, StyleTrial.world, const NoiseRequest('expressions/mix.json', span: 1024, size: 256), override: startingMixes[name]));
    return steps(app.sketches.shade(land, (colours: NoiseColours.terrain, fit: false, relief: true, turn: 0, elevation: .45)));
  });

  @override
  Widget build(BuildContext context) {
    final double height = (width - 6) * WallGrid.reliefShape;
    return SizedBox(
      width: width,
      child: _Press(
        name,
        () => app._startWith(name),
        fill: true,
        height: height + 32,
        padding: 3,
        child: stack(<Widget>[
          _Sketched(app.smallPictures.styles, 'mix $name', name, _draw, width: width - 6, height: height),
          SizedBox(height: 26, child: Center(child: label(name, size: 12))),
        ], gap: 0),
      ),
    );
  }
}

extension _NoiseDesignView on _Studio {
  static const double _controls = 326, _leastCanvas = 360;

  _DesignState get designUI => pictures.designs ??= _DesignState(this);

  Widget noiseDesign(double w, double h) => _DesignView(this, w, h);

  Widget _designLayout(double w, double h) {
    final _DesignState ui = designUI..open();
    if (ui.problem.isNotEmpty) {
      return stack(<Widget>[
        inset(hint(ui.problem)),
        rule(),
        noiseDesigner(w, h - 34, pack.read(path)),
      ], gap: 0);
    }
    ui
      ..show()
      ..sample();
    Widget canvas(Widget child) =>
        _NoiseCanvas(this, ui.shown, child, redraw: (void Function() change) => ui.view?.setState(change));
    if (w < _controls + _leastCanvas) return canvas(_designList(w, h));
    final double side = paneWidth('Noise controls', _controls, 290, w - _leastCanvas);
    return canvas(Row(crossAxisAlignment: CrossAxisAlignment.start, children: <Widget>[
      Expanded(child: _designStage(w - side, h)),
      paneDivider('Noise controls', side, h, 290, w - _leastCanvas),
      Container(
        width: side - 6,
        height: h,
        color: paint.panel,
        child: scroll(
          inset(_designControls(side - 6 - 24), x: 12, y: 8),
          h,
          id: 'noise-controls-${ui.selected}',
          name: 'Node settings',
        ),
      ),
    ]));
  }

  /// The canvas with the result below it.
  Widget _designStage(double w, double h) {
    final _DesignState ui = designUI;
    final double room = h - _editorRow;
    if (ui.design.nodes.isEmpty) {
      return stack(<Widget>[_designBar(w), rule(), scroll(_mixes(w), room, id: 'noise-mixes')], gap: 0);
    }
    const String pane = 'Noise result';
    final double most = room - 160;
    final double below = ui.large ? room : paneWidth(pane, (room * .5).clamp(240, 460), 200, most);
    return stack(<Widget>[
      _designBar(w),
      rule(),
      if (!ui.large) ...<Widget>[
        _DesignCanvas(this, ui, w, room - below),
        rowDivider(pane, below, 200, most, bottom: true),
      ],
      _designResult(w, below - (ui.large ? 0 : 6)),
    ], gap: 0);
  }

  Widget _designBar(double w) {
    final _DesignState ui = designUI;
    final bool empty = ui.design.nodes.isEmpty;
    return part((path, w, empty, ui.large, ui.arranged), () => Container(
      height: _editorHeader,
      color: paint.editor,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      child: Row(spacing: 4, children: <Widget>[
        action('Add noise', _addNoise),
        action('Add operation', _addOperation),
        const Spacer(),
        if (!empty && !ui.large) ...<Widget>[
          tool('Arrange', ui.tidy, active: ui.arranged),
          tool('Zoom out', () => ui.canvas?.zoomBy(1 / 1.25), icon: ArcaneIcon.zoomOut),
          tool('Zoom in', () => ui.canvas?.zoomBy(1.25), icon: ArcaneIcon.zoomIn),
          tool('Show all nodes', () => ui.view?.setState(() => ui.framed = true), icon: ArcaneIcon.maximize),
          divider(),
        ],
        if (!empty) action('Use as terrain shape', _useAsTerrain),
      ]),
    ));
  }

  Widget _mixes(double w) {
    final int columns = (w / 250).floor().clamp(1, 3);
    final double card = math.min(320, (w - 32 - (columns - 1) * 10) / columns);
    return inset(
      bar(<Widget>[
        for (final String name in startingMixes.keys) _MixCard(this, name, card, key: ValueKey<String>(name)),
      ], gap: 10),
      x: 16,
      y: 14,
    );
  }

  void _startWith(String mix) => designUI.apply(Design.read(startingMixes[mix]!));

  // The large picture

  Widget _designResult(double w, double h) {
    final _DesignState ui = designUI;
    final _NoiseState shown = ui.shown;
    final NoiseStats? stats = shown.stats;
    final int? solo = ui.solo;
    const double reading = 70;
    final bool wide = w > 640;
    final double header = wide ? _editorHeader : _editorHeader * 2;
    final double height = math.max(80, h - header - (_editorRow - _editorHeader) - reading);
    final String title = solo == null ? 'Result' : 'Solo · ${_nodeTitle(solo)}';
    final bool warns = stats != null && stats.clipped > 0;
    return stack(<Widget>[
      part((path, w, title, warns, ui.large, shown.look, shown.measuring, shown.provisional, shown.image == null, shown.needsIris, canSampleTools, generating), () {
        final Widget tools = tabLine(_resultTools());
        return Container(
          height: header,
          color: paint.editor,
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
          child: stack(<Widget>[
            SizedBox(
              height: _editorHeader - 10,
              child: Row(spacing: 3, children: <Widget>[
                Container(constraints: BoxConstraints(maxWidth: w * .25), child: label(title, bold: true, size: 12)),
                if (solo != null) tool('Show the result', () => _solo(solo), icon: ArcaneIcon.x),
                const SizedBox(width: 4),
                Expanded(child: wide ? tools : const SizedBox.shrink()),
                ..._rangeWarning(),
                tool(
                  ui.large ? 'Show the nodes' : 'Enlarge the result',
                  () => ui.view?.setState(() => ui.large = !ui.large),
                  icon: ArcaneIcon.maximize2,
                  active: ui.large,
                ),
              ]),
            ),
            if (!wide) SizedBox(height: _editorHeader - 10, child: tools),
          ], gap: 10),
        );
      }),
      rule(),
      _resultPicture(w, height),
      if (stats != null) SizedBox(height: reading, child: inset(stack(noiseReading(shown, stats), gap: 2), x: 10, y: 4)),
    ], gap: 0);
  }

  List<Widget> _resultTools() {
    final _NoiseState shown = designUI.shown;
    void set(void Function() write) => designUI.view?.setState(write);
    return <Widget>[
      ?sampleWithIris(shown),
      for (final NoiseColours colours in NoiseColours.values)
        tool(
          colours.palette.label,
          () => set(() => shown.palette = colours),
          active: shown.palette == colours,
        ),
      for (final bool relief in const <bool>[false, true])
        tool(relief ? '3D' : '2D', () => set(() => shown.relief = relief), active: shown.relief == relief),
      tool('Fit range', () => set(() => shown.fit = !shown.fit), active: shown.fit, icon: ArcaneIcon.scan),
      if (!shown.relief) measureNoise(shown),
      tool('Reset view', () => set(designUI.home), icon: ArcaneIcon.rotateCcw),
      if (!shown.provisional && shown.image != null)
        tool(
          'Save noise image',
          () => run(() async {
            await host.save('${loadKey(path).split("/").last}-noise.png', shown.image!.png());
          }),
          icon: ArcaneIcon.download,
        ),
    ];
  }

  List<Widget> _rangeWarning() {
    final NoiseStats? stats = designUI.shown.stats;
    if (stats == null || stats.clipped == 0 || designUI.solo != null) return const <Widget>[];
    return <Widget>[
      ArcaneIcon.triangleAlert(size: IconSize.sm),
      label('Outside 0 to 1', size: 12, color: paint.warning),
      action('Fit to 0-1', () => unawaited(designUI.fit()), primary: true),
    ];
  }

  Widget _resultPicture(double w, double h) {
    final _NoiseState shown = designUI.shown;
    final (String error, NoiseProblem? problem) = viewError.isEmpty ? (shown.error, shown.problem) : (viewError, viewProblem);
    if (error.isNotEmpty) {
      return SizedBox(height: h, child: Center(child: inset(problemLine(error, problem, room: h - 16))));
    }
    if (shown.image == null) return _RegionLoader('Sampling…', h);
    return noiseViewport(shown, h, detached: true);
  }

  // The list for narrow screens

  Widget _designList(double w, double h) {
    final _DesignState ui = designUI;
    final Design design = ui.design;
    final int? selected = ui.selected;
    final bool open = selected != null && selected != Design.output;
    final double picture = math.min(w * .7, 280);
    return scroll(
      stack(<Widget>[
        if (design.nodes.isEmpty)
          _mixes(w)
        else ...<Widget>[
          inset(bar(<Widget>[..._resultTools(), ..._rangeWarning()], gap: 3), x: 8, y: 5),
          rule(),
          _resultPicture(w, picture),
          if (ui.shown.stats case final NoiseStats stats?)
            inset(stack(noiseReading(ui.shown, stats), gap: 2), x: 10, y: 4),
        ],
        Container(
          color: paint.panel,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          child: open
              ? stack(<Widget>[
                  Row(children: <Widget>[
                    tool('All nodes', () => ui.select(null), icon: ArcaneIcon.arrowLeft),
                    label('All nodes', size: 12, muted: true),
                  ]),
                  _designControls(w - 20),
                ], gap: 6)
              : stack(<Widget>[
                  bar(<Widget>[
                    action('Add noise', _addNoise),
                    action('Add operation', _addOperation),
                    if (design.nodes.isNotEmpty) action('Use as terrain shape', _useAsTerrain),
                  ]),
                  for (final int id in _listedNodes(design)) _nodeRow('Edit', id, () => ui.select(id)),
                  _designControls(w - 20),
                ], gap: 6),
        ),
      ], gap: 0),
      h,
      id: 'noise-list-${open ? selected : ''}',
    );
  }

  /// From the result back to the noises.
  static List<int> _listedNodes(Design design) {
    final Map<int, Spot> places = arrange(design);
    final List<int> ids = design.nodes.keys.toList();
    return ids..sort((int a, int b) {
      final int column = places[b]!.x.compareTo(places[a]!.x);
      return column != 0 ? column : places[a]!.y.compareTo(places[b]!.y);
    });
  }

  /// Opens the terrain shape that has this design, or makes the first one.
  void _useAsTerrain() {
    designUI.commit();
    void open(String file) => openResource(file, section: 'Design');
    final Set<String> users = <String>{
      for (final Link link in index.usedBy[path] ?? const <Link>[])
        if (link.from.startsWith('generators/')) link.from,
    };
    if (users.length == 1) return open(users.single);
    if (users.isNotEmpty) return selectAsset('Use as terrain shape', users, '', open);
    newResource(
      kind: PackKind.terrain,
      name: nameOf(path).title,
      initial: <String, dynamic>{
        NoiseGraph.root: <dynamic>[
          <String, dynamic>{
            'style': <String, dynamic>{'expression': loadKey(path)},
          },
        ],
      },
    );
  }
}
