part of 'studio.dart';

extension _Views on _Studio {
  void switchSide(Side next) {
    if (next == side) return;
    final bool menu = narrow && mobileMenu;
    switch (next) {
      case Side.views:
        showView(view);
      case Side.pack:
        leaveScreen();
        setState(() {
          tab = packTab;
          viewError = message = '';
        });
        rememberEditor();
      case Side.iris:
        showIris(irisPage);
    }
    if (menu) setState(() => mobileMenu = true);
  }

  /// Every way out of a picture or an editor. Nothing goes on drawing for a hidden view.
  void leaveScreen() {
    rememberEditor();
    if (side == Side.pack) packTab = tab;
    if (!generating) return;
    comparison.requested = null;
    setState(cancelGeneration);
  }

  Widget sidebar(double w, double h) {
    Widget mode(Side which) {
      final bool selected = side == which;
      return Expanded(
        child: _Press(
          which.title,
          () => switchSide(which),
          height: _editorHeader,
          fill: true,
          tab: true,
          active: selected,
          padding: 0,
          child: Center(child: label(which.title, bold: selected, muted: !selected)),
        ),
      );
    }

    final double body = h - _editorRow;
    return stack(<Widget>[
      part(side, () => Container(
        color: paint.editor,
        child: Row(children: <Widget>[
          for (final Side which in Side.values) ...<Widget>[
            if (which.index > 0) Container(width: 1, height: _editorHeader, color: paint.border),
            mode(which),
          ],
        ]),
      )),
      rule(),
      switch (side) {
        Side.views => viewSide(body),
        Side.pack => packSide(w, body),
        Side.iris => irisSide(body),
      },
    ], gap: 0);
  }

  Widget viewSide(double h) => part((view, h), () => scroll(
    inset(
      stack(<Widget>[
        for (final (int i, StudioView item) in studioViews.indexed) ...<Widget>[
          if (i == 0 || studioViews[i - 1].group != item.group) group(item.group),
          rowItem(
            item.name,
            () => showView(item.name),
            leading: art(item.icon),
            trailing: keycap(item.key),
            active: item.name == view,
          ),
        ],
      ], gap: 0),
      x: 6,
      y: 4,
    ),
    h,
    id: 'views',
    name: 'Studio views',
  ));

  void showView(String name) {
    final StudioView next = viewNamed(name)!;
    // The view is on screen and its picture on the way.
    if (generating && side == Side.views && view == name) {
      setState(() => mobileMenu = false);
      return;
    }
    leaveScreen();
    setState(() {
      mobileMenu = false;
      final bool other = view != name;
      view = name;
      if (other) _followLayer();
      tab = next.types.isEmpty ? 'Maps' : 'Tool';
      viewError = message = hover = '';
      if (next.types.isNotEmpty && !next.shows(path)) path = _firstThing(next) ?? '';
    });
    if (onMap) _refreshMap();
  }

  /// Shows [file] on screen where that is possible, else in the view of its type.
  void showFile(String file) {
    if (!pack.files.containsKey(file)) return;
    final StudioView shown = viewNamed(view)!;
    final bool here = shown.types.isEmpty ? picked == file : shown.shows(file);
    final StudioView? next = here ? shown : viewOf(file);
    if (next == null) return;
    leaveScreen();
    if (next.types.isEmpty) {
      if (!here) {
        spot = null;
        if (file.startsWith('regions/')) {
          layer = 'REGION';
          regionPreview = loadKey(file);
          highlighted = null;
        }
      }
      showView(next.name);
      setState(() => picked = file);
      return;
    }
    setState(() {
      view = next.name;
      tab = 'Tool';
      if (next.name == cavesView) regionCaves = false;
      if (path != file) pictures.clearModels();
      path = file;
      mobileMenu = false;
      viewError = message = '';
    });
    closePanel();
  }

  /// Everything that opens by its name from outside: a view, a layer of the map or a page of Iris.
  List<String> get places => <String>[
    for (final StudioView view in studioViews) view.name,
    for (final MapLayer layer in studioLayers) layerTitle(layer),
    for (final IrisPage page in irisPages) page.name,
  ];

  bool showPlace(String name) {
    if (viewNamed(name) != null) {
      showView(name);
    } else if (studioLayers.where((MapLayer layer) => layerTitle(layer) == name).firstOrNull case final MapLayer layer?) {
      showLayer(layer.id);
    } else if (irisPages.any((IrisPage page) => page.name == name)) {
      showIris(name);
    } else {
      return false;
    }
    return true;
  }

  Widget viewContent(double w, double h) {
    if (view == mapView) return worldMap(w, h);
    if (view == regionView) return worldRegion(w, h);
    if (view == noiseView) return noiseDesk(w, h);
    if (view == objectsView) return objectWall(w, h);
    return thingView(w, h);
  }

  void cancelGeneration() {
    _requestId++;
    _mapJob?.cancel();
    _firstMapJob?.cancel();
    tick?.cancel();
    tick = null;
    wheelTimer?.cancel();
    watch.stop();
    previewLink?.cancel();
    host.cancelPreview();
    fraction = null;
    activity = '';
  }
  Future<void> generateView<T>(
    Future<T> Function(Report) task,
    void Function(T) receive,
  ) async {
    if (generating) cancelGeneration();
    final id = ++_requestId;
    final source = pack;
    final String asked = switch (tab) {
      'Maps' => view,
      'Tool' => '$view $path',
      'Resources' => path,
      _ => tab,
    };
    bool valid() => mounted && _requestId == id && history?.current == source;
    void report(String text, [double? value]) {
      if (!valid()) return;
      activity = text;
      fraction = value;
    }

    (String, int, int) progress() =>
        (activity, watch.elapsed.inSeconds, ((fraction ?? 0) * 100).round());
    late (String, int, int) shown;
    setState(() {
      viewError = '';
      viewProblem = null;
      watch
        ..reset()
        ..start();
      activity = 'Preparing preview';
      shown = progress();
      tick = Timer.periodic(const Duration(milliseconds: 350), (_) {
        final (String, int, int) now = progress();
        if (now == shown && !pendingWaterMap) return;
        shown = now;
        refresh();
      });
    });
    try {
      final value = await task(report);
      if (valid()) {
        heard(asked, source);
        receive(value);
      }
    } on PreviewCancelled {
      if (valid()) activity = '';
    } catch (error) {
      if (valid()) {
        viewError = problemText(error);
        viewProblem = error is NoiseProblem ? error : null;
        heard(asked, source, viewError, viewProblem);
      }
    } finally {
      if (valid()) {
        setState(() {
          watch.stop();
          tick?.cancel();
          tick = null;
          fraction = null;
          activity = '';
        });
      }
    }
  }

  bool get canSampleTools =>
      host.hasEngine || previewLink?.supportsTools == true;

  Future<T> renderTool<T>(
    PreviewTool<T> tool,
    Report report,
    Future<T> Function() local,
  ) {
    if (host.hasEngine) return local();
    report('Sampling with Iris on desktop');
    return previewLink!.sample(pack, tool);
  }

  /// The controls of a picture above it.
  Widget previewToolbar(List<Widget> controls) => controls.isEmpty
      ? const SizedBox.shrink()
      : stack(<Widget>[bar(controls, gap: 3), rule()], gap: 5);
}
