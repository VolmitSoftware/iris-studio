part of 'studio.dart';

/// The Design tab of Pack: the editor of the open file with its picture beside it.
extension _PackDesign on _Studio {
  /// The editors of the open file that share the tab.
  List<String> get designParts => switch (fileType) {
    'dimensions' || 'biomes' => const <String>['Geography', 'Materials', 'Water'],
    'regions' => <String>['Geography', if (!hasLand(pack, path)) 'Water'],
    _ => const <String>[],
  };

  /// The editor on screen. A file without the one chosen last shows its first.
  String get shownPart {
    final List<String> parts = designParts;
    return parts.contains(designPart) ? designPart : parts.firstOrNull ?? '';
  }

  bool canDesign(String file) {
    final String type = Schemas.forPath(file);
    if (!file.endsWith('.json')) return file.endsWith('.iob') || type == 'images' && file.endsWith('.png');
    return widget.schemas.types.contains(type) ||
        _paletteSnippets.contains(type) ||
        type == 'snippet/procedural-drawing' ||
        type.startsWith('snippet/cave-');
  }

  /// Opens [file] on the side that shows the link.
  void follow(String file, {String section = 'Design'}) {
    if (side == Side.views) {
      showFile(file);
    } else {
      openResource(file, section: section);
    }
  }

  /// The key of a new file of [type] called [name]. [taken] tells of the other files that
  /// would be made with the same key.
  String freeKey(String type, String name, bool Function(String key) taken, {bool tree = false}) {
    String wanted = name;
    for (int n = 2;; n++) {
      final String key = stemOf(freeFile(index.paths, type, wanted, tree: tree));
      if (!taken(key)) return key;
      wanted = '$name $n';
    }
  }

  /// The [files] by name. The choice is the path and not the key, because the files can have several types.
  Choices fileChoices(Iterable<String> files, {String Function(String file)? detail}) => Choices.of(<Choice>[
    for (final Choice choice in index.choicesOf(files, detail: detail))
      Choice(choice.file!, choice.detail, choice.file, choice.name),
  ]);

  /// A line with the name of [file], which opens the list of [files].
  Widget fileRow(String name, String file, Iterable<String> files, void Function(String file) update) => choiceButton(
    name,
    file.isEmpty ? 'Choose' : nameOf(file).full,
    () => pickChoice(name, file, fileChoices(files), update),
    title: name,
    unknown: file.isNotEmpty && !pack.files.containsKey(file),
  );

  Widget design(double w, double h) {
    final List<String> parts = designParts;
    if (parts.isEmpty) return _editorOf(w, h);
    return stack(<Widget>[
      inset(
        bar(<Widget>[
          for (final String part in parts)
            tool(part, () => setState(() => designPart = part), active: part == shownPart, tab: true),
        ], gap: 4),
        x: 8,
        y: 5,
      ),
      rule(),
      _editorOf(w, h - 39),
    ], gap: 0);
  }

  Widget _imageDesk(double w, double h) => loadPart(_LaterPart.images, h, () => image_desk.drawImage(this, w, h));

  Widget _editorOf(double w, double h) {
    if (path.endsWith('.iob')) return objectDesign(w, h);
    if (path.endsWith('.png')) return _imageDesk(w, h);
    return switch (fileType) {
      'dimensions' || 'regions' || 'biomes' => switch (shownPart) {
        'Materials' => paletteDesign(w, h),
        'Water' => loadPart(_LaterPart.water, h, () => water_desk.drawWater(this, w, h)),
        _ => geographyDesign(w, h),
      },
      'blocks' => blockDesigner(w, h, pack.read(path)),
      'spawners' || 'entities' || 'loot' || 'markers' => populationDesigner(w, h, pack.read(path)),
      'structures' => structureDesign(w, h),
      'image-maps' => _imageDesk(w, h),
      'procedural' => loadPart(_LaterPart.recipes, h, () => recipe_desk.drawRecipe(this, w, h)),
      doorType => doorDesign(w, h),
      'snippet/procedural-drawing' => drawingDesigner(w, h, pack.read(path)),
      'generators' || 'expressions' => noiseDesk(w, h),
      final String type when _paletteSnippets.contains(type) => paletteDesign(w, h),
      final String type when type == 'caves' || type.startsWith('snippet/cave-') => caveDesign(w, h),
      _ => inset(hint('Open this file in Settings.')),
    };
  }
}
