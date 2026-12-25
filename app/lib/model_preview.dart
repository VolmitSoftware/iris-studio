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
  Model Function(Pack, int)? resolve;
  String? error;

  /// Whether Studio drew the blocks, so Iris can place others.
  bool sketch = false;

  void bind(
    Pack pack,
    int worldSeed,
    String title,
    Model sample,
    Model Function(Pack, int) load, {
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

  Widget preview(_Studio app, double height) {
    if (source != app.pack || seed != app.seed) {
      source = app.pack;
      seed = app.seed;
      model = null;
      error = null;
      try {
        if (!app.pack.files.containsKey(file)) {
          throw const FormatException(
            'This resource is missing from the draft.',
          );
        }
        model = resolve?.call(app.pack, app.seed);
        sketch = kind != 'piece';
      } on FormatException catch (e) {
        error = e.message;
      }
    }
    if (model == null) {
      return Center(child: hint(error ?? 'Choose a model to preview.'));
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
      'structures' || 'jigsaw-pieces' => 'Jigsaw',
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
