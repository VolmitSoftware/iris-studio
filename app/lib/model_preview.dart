part of 'studio.dart';

/// A camera belongs to the author's view. Rebuilding the sample after edits
/// keeps its orientation and clipping planes, including across docking.
class _ModelPreview {
  SliceCamera? camera;

  Widget show(
    _Studio app,
    Model model,
    String name,
    double height, {
    required String file,
    int? initial,
    bool sketch = false,
  }) {
    if (model.voxels.isEmpty) {
      return SizedBox(
        height: height,
        child: Center(child: hint('No visible blocks in this sample.')),
      );
    }
    return app.scene(
      _TerrainView(
        key: ValueKey(this),
        model: model,
        atlas: app.widget.atlas,
        height: height,
        initial: initial,
        caption: name,
        minimal: true,
        example: false,
        savedCamera: camera,
        saveCamera: (value) => camera = value,
        sketch: sketch,
        save: app.saveAs(file),
      ),
      height,
    );
  }
}

/// A detached tool follows one file and its chosen layer or assembly step.
/// Its source resolver takes the current pack even when the editor has moved
/// to another file. It must never capture the active editor's mutable state.
class _ModelMonitor extends _ModelPreview {
  final String file;
  _ModelMonitor(this.file);

  String name = '', kind = '';
  Model? model;
  Pack? source;
  int? seed, cut;
  Future<Model> Function(Pack, int)? resolve;
  String? error;

  /// What Iris found, where [error] is about a file of the pack.
  NoiseProblem? found;

  /// Whether Studio drew the blocks, so Iris can place others.
  bool sketch = false;

  void bind(
    Pack pack,
    int worldSeed,
    String title,
    Model sample,
    Future<Model> Function(Pack, int) load, {
    required String kind,
    required bool sketch,
    int? initial,
  }) {
    this.kind = kind;
    this.sketch = sketch;
    source = pack;
    seed = worldSeed;
    name = title;
    resolve = load;
    model = sample;
    cut = initial;
    error = null;
  }

  /// The last model stays until the one of the edited pack is there.
  Future<void> _follow(_Studio app) async {
    final Pack now = source = app.pack;
    final int at = seed = app.seed;
    Model? next;
    String? problem;
    NoiseProblem? named;
    try {
      if (!now.files.containsKey(file)) throw const FormatException('This resource is missing from the draft.');
      next = await resolve?.call(now, at);
    } on FormatException catch (e) {
      problem = e.message;
      named = e is NoiseProblem ? e : null;
    } on SketchCancelled {
      return;
    }
    if (source != now || seed != at || !app.mounted) return;
    model = next;
    error = problem;
    found = named;
    sketch = true;
    if (now.files.containsKey(file)) app.heard('Model $kind $file', now, problem, named);
    app.refresh();
  }

  Widget preview(_Studio app, double height) {
    if (source != app.pack || seed != app.seed) unawaited(_follow(app));
    if (model == null) {
      return Center(child: error == null ? hint('Choose a model to preview.') : inset(app.problemLine(error!, found, room: height - 16)));
    }
    return show(app, model!, name, height, initial: cut, file: '${loadKey(file).split('/').last}-$kind', sketch: sketch);
  }
}

extension _ToolModels on _Studio {
  /// The window for the blocks on screen. A view and an editor of one file have one each.
  String? get modelKey {
    final bool shown = tab == 'Tool';
    if (!shown && pane != 'Design') return null;
    final String? kind = switch (fileType) {
      'structures' => 'Structure',
      'dimensions' || 'biomes' => shown || shownPart == 'Materials' ? 'Palettes' : null,
      final String type when _paletteSnippets.contains(type) => 'Palettes',
      _ => null,
    };
    return kind == null ? null : '${shown ? '' : 'Design/'}$kind/$path';
  }

  _ModelMonitor get toolModel {
    final name = modelKey;
    if (name != null && modelWindows.containsKey(name)) {
      return modelWindows[name]!;
    }
    if (currentModel?.file != path ||
        modelWindows.containsValue(currentModel)) {
      currentModel = _ModelMonitor(path);
    }
    return currentModel!;
  }

  Widget detachedModel(String key, double height) {
    final monitor = modelWindows[key]!;
    return stack([
      Container(
        height: 34,
        color: paint.panel,
        padding: const EdgeInsets.symmetric(horizontal: 6),
        child: Row(
          children: [
            Expanded(
              child: label(
                '${nameOf(monitor.file).full}   /   ${monitor.name}',
                bold: true,
                size: 12,
              ),
            ),
            tool('Dock Preview', () => dock(key), icon: ArcaneIcon.panelRight),
          ],
        ),
      ),
      if (height > 80) monitor.preview(this, height - 35),
    ], gap: 0);
  }
}
