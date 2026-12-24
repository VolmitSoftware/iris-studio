part of 'studio.dart';

/// An object or a recipe as blocks. Changes come in from the editors.
extension _ObjectPicture on _Studio {
  Widget objectPicture(double w, double h) {
    if (comparison.on) return objectCompare(w, h);
    final String? problem = readObject();
    if (problem != null) return inset(hint(problem));
    return splitView(
      w,
      h,
      objectScene(h, tools: <Widget>[compareSwitch(), saveObject()]),
      stack(<Widget>[...objectFacts(), rule(), materialCounts(models.first)], gap: 7),
    );
  }

  /// Takes the open object as the model. Returns what keeps it from being drawn.
  String? readObject() {
    try {
      showFixedModel(path);
      return null;
    } on FormatException catch (error) {
      return error.message;
    }
  }

  Widget objectScene(double h, {List<Widget> tools = const <Widget>[]}) {
    final List<Widget> controls = <Widget>[
      if (canSampleTools) action('Render model', generating ? null : generateModels, primary: true),
      ...tools,
    ];
    return inset(
      stack(<Widget>[
        if (controls.isNotEmpty) previewToolbar(controls),
        objectViewport(
          models.first,
          math.max(174, h - (controls.isEmpty ? 24 : 66)),
          'Object preview',
          path,
          highlight: objectUI.material.isEmpty ? null : objectUI.material,
        ),
        if (viewError.isNotEmpty) hint(viewError),
      ], gap: 6),
    );
  }

  List<Widget> objectFacts() {
    final FixedObject fixed = objectUI.fixed(pack.files[path]!);
    return <Widget>[
      heading(nameOf(path).title),
      label('${fixed.width} × ${fixed.height} × ${fixed.depth} blocks', muted: true),
      hint('${counted(models.first.voxels.length, 'visible block')} · ${counted(fixed.tiles, 'tile record')}'),
    ];
  }

  Widget saveObject() => tool(
    'Save file',
    () => run(() async {
      await host.save(path.split('/').last, pack.files[path]!);
    }),
  );

  Widget recipePicture(double w, double h) {
    if (comparison.on) return objectCompare(w, h);
    final (Recipe recipe, RecipePart? selected) = openRecipe();
    final ({int width, int height, int depth})? size = models.isEmpty || models[modelIndex].voxels.isEmpty ? null : models[modelIndex].size;
    return splitView(
      w,
      h,
      recipeScene(recipe, selected, h, tools: <Widget>[compareSwitch()]),
      stack(<Widget>[
        heading(nameOf(path).title),
        if (size != null) label('${size.width} × ${size.height} × ${size.depth} blocks', muted: true),
        inspectorField(
          'Preview seed',
          designer.previewSeed ?? recipe.seed,
          (dynamic seed) => setState(() => designer.previewSeed = seed as int),
        ),
        rule(),
        if (models.isNotEmpty) materialCounts(models[modelIndex]),
      ], gap: 7),
      id: 'recipe-$path',
    );
  }

  /// The open recipe with the part chosen in it, and its models.
  (Recipe, RecipePart?) openRecipe() {
    final Json doc = pack.read(path);
    final _DesignerState ui = designer;
    if (ui.resource != path) {
      ui.reset(path);
      modelIndex = 0;
      objectUI.material = '';
      galleryPath = '';
    }
    final Recipe recipe = Recipe(doc);
    final RecipePart? selected =
        recipe.nodes.where((RecipePart part) => part.key == ui.node).firstOrNull ?? recipe.nodes.firstOrNull;
    ui.node = selected?.key ?? '';
    try {
      prepareRecipe(recipe, selected);
    } catch (error) {
      recipe.issues.add('Could not sketch this recipe. $error');
    }
    return (recipe, selected);
  }

  void prepareRecipe(Recipe recipe, RecipePart? selected) {
    final ui = designer;
    final base = ui.previewSeed ?? recipe.seed;
    final source = ui.isolated ? selected?.key : null;
    final signature = '$path:$base:$source:${ui.decay}';
    if (galleryPath == path && ui.signature == signature && models.isNotEmpty) {
      return;
    }
    final count = recipe.variants;
    galleryPath = path;
    ui.signature = signature;
    ui.exact = ui.clipped = false;
    ui.icons.clear();
    modelIndex = modelIndex.clamp(0, count - 1);
    ui.offset = (modelIndex ~/ 4) * 4;
    models = List.generate(count, (_) => Model());
    if (recipe.issues.isNotEmpty) return;
    final growth = Growth(pack, recipe, base, modelIndex, decay: ui.decay);
    models[modelIndex] = growth.model(source);
    ui.clipped = growth.clipped;
  }

  Model variation(Recipe recipe, List<Model> grown, int number) {
    final ui = designer;
    if (ui.exact || grown[number].voxels.isNotEmpty) return grown[number];
    final base = ui.previewSeed ?? recipe.seed;
    final growth = Growth(pack, recipe, base, number, decay: ui.decay);
    return grown[number] = growth.model(ui.isolated ? ui.node : null);
  }

  Widget variations(Recipe recipe) {
    final ui = designer;
    final start = ui.offset;
    final end = math.min(start + 4, models.length);
    final List<Model> grown = models;
    final thumbnails = <Widget>[];
    for (int i = start; i < end; i++) {
      final (List<Model>, int) key = (grown, i);
      thumbnails.add(
        _thumbnail(
          'Variant $i',
          '#$i',
          _Drawn(
            (key, widget.atlas),
            ui.icons[key],
            () => ui.icons[key] = variation(recipe, grown, i)
                .render(widget.atlas, pixels: 144),
            alt: 'Variation $i',
            height: 78,
            keep: true,
          ),
          () => setState(() {
            variation(recipe, grown, i);
            modelIndex = i;
          }),
          active: modelIndex == i,
        ),
      );
    }
    return stack([
      Row(
        children: [
          Expanded(
            child: label(
              '${ui.exact ? "Iris" : "Sketch"} · ${counted(models.length, 'variant')}',
              size: 12,
              bold: true,
            ),
          ),
          tool(
            'Previous variants',
            start == 0 ? null : () => setState(() => ui.offset = start - 4),
            icon: ArcaneIcon.chevronLeft,
          ),
          tool(
            'Next variants',
            end == models.length ? null : () => setState(() => ui.offset = end),
            icon: ArcaneIcon.chevronRight,
          ),
        ],
      ),
      Row(spacing: 3, children: thumbnails),
    ], gap: 2);
  }

  /// How worn the preview is. Without a [choice] the file says it, as [usual].
  Widget decaySlider(double usual, double? choice, void Function(double?) choose) {
    final double shown = (choice ?? usual).clamp(0, 1).toDouble();
    return Row(
      spacing: 10,
      children: <Widget>[
        label('Decay', size: 12, muted: choice == null),
        Expanded(
          child: Slider(
            label: 'Decay',
            value: shown,
            min: 0,
            max: 1,
            onChanged: (double next) => setState(() => choose((next * 100).round() / 100)),
          ),
        ),
        SizedBox(width: 34, child: label('${(shown * 100).round()}%', size: 12, mono: true, muted: choice == null)),
        tool(
          'Reset decay',
          choice == null ? null : () => setState(() => choose(null)),
          icon: ArcaneIcon.x,
          padding: 4,
        ),
      ],
    );
  }

  Widget recipeScene(Recipe recipe, RecipePart? selected, double h, {List<Widget> tools = const <Widget>[]}) {
    final ui = designer;
    final ready = recipe.issues.isEmpty && models.isNotEmpty;
    return inset(
      stack([
        previewToolbar([
          if (canSampleTools)
            action(
              'Generate variants',
              generating || !ready
                  ? null
                  : () {
                      if (ui.isolated) {
                        setState(() => ui.isolated = false);
                      }
                      generateModels(previewSeed: ui.previewSeed, decay: ui.decay);
                    },
              primary: true,
            ),
          ...tools,
          ?usedBy(index.structuresWith(path)),
        ]),
        if (viewError.isNotEmpty) hint(viewError),
        for (final error in recipe.issues.take(8)) hint(error),
        if (ready) ...[
          objectViewport(
            models[modelIndex],
            math.max(205, h - 318),
            'Procedural preview',
            path,
            variant: modelIndex,
            highlight: objectUI.material.isEmpty ? null : objectUI.material,
          ),
          Row(
            children: [
              Expanded(
                child: label(
                  '${counted(models[modelIndex].voxels.length, 'block')} · #$modelIndex',
                  size: 12,
                  muted: true,
                ),
              ),
              if (selected != null)
                Expanded(
                  child: label(selected.key, mono: true, size: 11, muted: true),
                ),
            ],
          ),
          decaySlider(
            recipeValue(
              objectOrEmpty(recipe.doc['wear'])['decay'], 0,
              fallback: ProceduralWear.decay, params: recipe.usualParams,
            ),
            ui.decay,
            (double? next) => ui.decay = next,
          ),
          variations(recipe),
          if (ui.clipped) hint('Only part of this large recipe is drawn.'),
        ],
      ], gap: 6),
      x: 10,
      y: 8,
    );
  }
}
