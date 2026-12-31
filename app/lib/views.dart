part of 'studio.dart';

extension _Views on _Studio {
  /// Every way out of a picture or an editor. Nothing goes on drawing for a hidden view.
  void leaveScreen() {
    rememberEditor();
    if (!generating) return;
    comparison.requested = null;
    setState(cancelGeneration);
  }

  /// The map, or the region in 3D.
  void showView(String name) {
    // The view is on screen and its picture on the way.
    if (generating && tab == 'Maps' && view == name) {
      setState(() => mobileMenu = false);
      return;
    }
    leaveScreen();
    setState(() {
      mobileMenu = false;
      final bool other = view != name;
      view = name;
      if (other) _followLayer();
      tab = 'Maps';
      viewError = message = hover = '';
    });
    if (onMap) _refreshMap();
  }

  /// The region in 3D with all of it, or with only its [caves].
  void showRegion({required bool caves}) {
    if (inRegion && regionCaves == caves) return;
    leaveScreen();
    setState(() {
      regionCaves = caves;
      view = regionView;
      tab = 'Maps';
      _followLayer();
      viewError = message = '';
    });
  }

  /// Everything that opens by its name from outside: a place of the tree or a layer of the map.
  List<String> get places => <String>[
    for (final TreePlace place in treePlaces)
      if (_isOffered(place)) place.name,
    _caveWindow,
    for (final MapLayer layer in studioLayers) layerTitle(layer),
  ];

  bool showPlace(String name) {
    if (treePlaces.where((TreePlace place) => place.name == name && _isOffered(place)).firstOrNull case final TreePlace place?) {
      if (_shownPlace != name) openPlace(place);
    } else if (name == _caveWindow) {
      goTo(name);
    } else if (studioLayers.where((MapLayer layer) => layerTitle(layer) == name).firstOrNull case final MapLayer layer?) {
      showLayer(layer.id);
    } else {
      return false;
    }
    return true;
  }

  /// The same place and look on every page with a picture: what it shows on the left, then
  /// what belongs to its window.
  Widget viewHeader(List<Widget> left, {String? window, Widget? close}) => Container(
    height: _editorHeader,
    color: paint.editor,
    padding: const EdgeInsets.symmetric(horizontal: 8),
    child: Row(spacing: 6, children: <Widget>[
      ...left,
      if (window != null)
        if (windows.containsKey(window))
          tool('Dock', () => dock(window), icon: ArcaneIcon.panelRight)
        else if (!narrow)
          detachTool(_windowTitle(window), region: window),
      ?close,
    ]),
  );

  /// The header of a page that is about one place of the tree, by the name it has there.
  Widget placeHeader(String name, {List<Widget> tools = const <Widget>[]}) => viewHeader(<Widget>[
    art(placeNamed(name)!.icon),
    Expanded(child: label(name, bold: true)),
    ...tools,
  ]);

  /// A page of the tree that is no more than its content, below its header.
  Widget placePage(String name, Widget content, double h, {List<Widget> tools = const <Widget>[]}) => stack(<Widget>[
    placeHeader(name, tools: tools),
    rule(),
    scroll(inset(content, x: 16, y: 14), h - _editorRow, id: name, name: name),
  ], gap: 0);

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
      'Resources' => path,
      _ => _shownPlace,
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
