part of 'studio.dart';

/// What the tab of the water of the dimension has in place of a file.
const String _waterTab = 'water:';

/// The Design tab: the picture of the open file, with its editor beside it where it has one.
extension _PackDesign on _Studio {
  /// The editors of the open file that share the tab.
  List<String> get designParts => switch (fileType) {
    'dimensions' when path == pack.dimension => const <String>['Geography', 'Materials'],
    'dimensions' || 'biomes' => const <String>['Geography', 'Materials', 'Water'],
    'regions' => <String>['Geography', if (!hasLand(pack, path)) 'Water'],
    _ => const <String>[],
  };

  /// The editor on screen. A file without the one chosen last shows its first.
  String get shownPart {
    if (inWater) return 'Water';
    final List<String> parts = designParts;
    return parts.contains(designPart) ? designPart : parts.firstOrNull ?? '';
  }

  /// Whether the water of the dimension is open, which has a place of its own in the tree.
  bool get inWater => tab == 'Resources' && path == pack.dimension && pane == 'Design' && waterOpen;

  /// The tab of the open page.
  String get openTab => inWater ? _waterTab : path;

  /// Whether Design edits a [type], where others have only a picture.
  static bool _edits(String type) =>
      !type.startsWith('snippet/') ||
      type == 'snippet/procedural-drawing' ||
      type.startsWith('snippet/cave-') ||
      _paletteSnippets.contains(type);

  /// The key of a new file of [type] called [name]. [taken] tells of the other files that
  /// would be made with the same key.
  String freeKey(String type, String name, bool Function(String key) taken, {String folder = ''}) {
    String wanted = name;
    for (int n = 2;; n++) {
      final String key = stemOf(freeFile(index.paths, type, wanted, folder: folder));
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
    final List<String> parts = inWater ? const <String>[] : designParts;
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

  static final RegExp _readable = RegExp(r'\.(md|txt|csv|properties|yml|yaml)$');

  /// The page of a file that Iris Studio does not draw.
  Widget _plainFile(double h) {
    final Uint8List bytes = pack.files[path]!;
    return scroll(
      inset(stack(<Widget>[
        hint(counted(bytes.length, 'byte')),
        if (_readable.hasMatch(path))
          TextArea(
            key: ValueKey<String>(path),
            name: 'Text',
            value: utf8.decode(bytes, allowMalformed: true),
            rows: math.max(6, ((h - 60) / 23).floor()),
            readOnly: true,
            resize: TextAreaResize.none,
          ),
      ])),
      h,
      id: path,
    );
  }

  Widget _editorOf(double w, double h) {
    if (path.endsWith('.iob')) return objectDesign(w, h);
    if (fileType == 'images' && path.endsWith('.png')) return _imageDesk(w, h);
    if (!path.endsWith('.json') && !path.endsWith('.png')) return _plainFile(h);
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
      _ => previewDetached ? _poppedOut(previewKey, h) : resourcePreview(h),
    };
  }
}
