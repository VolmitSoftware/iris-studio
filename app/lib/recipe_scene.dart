part of 'studio.dart';

/// The open procedural object as blocks, with its variants under it.
extension _RecipeScene on _Studio {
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
    ui.fields.follow(pack);
    final Recipe recipe = Recipe(doc);
    final RecipePart? selected =
        recipe.nodes.where((RecipePart part) => part.key == ui.node).firstOrNull ?? recipe.nodes.firstOrNull;
    ui.node = selected?.key ?? '';
    try {
      prepareRecipe(recipe, selected);
    } catch (error) {
      recipe.issues.add('Could not sketch this object. ${problemText(error)}');
    }
    return (recipe, selected);
  }

  void prepareRecipe(Recipe recipe, RecipePart? selected) {
    final ui = designer;
    final base = ui.previewSeed ?? recipe.seed;
    final source = ui.isolated ? selected?.key : null;
    if (ui.painting != null &&
        (!ui.graph ||
            ui.stage != 'warp${ui.painting}' ||
            ui.painting! >= recipe.warps.length ||
            recipe.warps[ui.painting!]['mask'] == null)) {
      ui.painting = null;
    }
    final signature = '$path:$base:$source:${ui.decay}:${ui.through}:${ui.painting}:${ui.picked}';
    if (galleryPath == path && ui.signature == signature && models.isNotEmpty && (ui.exact || ui.sketchIndex == modelIndex)) {
      return;
    }
    final count = recipe.variants;
    galleryPath = path;
    ui.signature = signature;
    ui.exact = ui.clipped = false;
    ui.icons.clear();
    ui.values.clear();
    modelIndex = modelIndex.clamp(0, count - 1);
    ui.offset = (modelIndex ~/ 4) * 4;
    models = List.generate(count, (_) => Model());
    ui.sketch = null;
    if (recipe.issues.isNotEmpty) return;
    final growth = ui.sketch = Growth(
      pack,
      recipe,
      base,
      modelIndex,
      decay: ui.decay,
      through: ui.painting ?? ui.through,
      showSelection: ui.painting != null,
      inspect: ui.picked,
      warpField: ui.fields.reader(this, ui),
    );
    ui.sketchIndex = modelIndex;
    ui.values[modelIndex] = growth.params;
    models[modelIndex] = growth.model(source);
    ui.clipped = growth.clipped;
  }

  Model variation(Recipe recipe, List<Model> grown, int number) {
    final ui = designer;
    if (ui.exact || grown[number].voxels.isNotEmpty) return grown[number];
    final base = ui.previewSeed ?? recipe.seed;
    final growth = Growth(pack, recipe, base, number, decay: ui.decay, through: ui.through, warpField: ui.fields.reader(this, ui));
    ui.values[number] = growth.params;
    return grown[number] = growth.model(ui.isolated ? ui.node : null);
  }

  /// Shows one variant, or draws it first.
  void _pickVariant(Recipe recipe, int number) => setState(() {
    variation(recipe, models, number);
    modelIndex = number;
  });

  /// The variants under the picture, four at a time or in the rows of the gallery.
  Widget variantStrip(Recipe recipe) {
    final _DesignerState ui = designer;
    final int page = ui.gallery ? 12 : 4, total = models.length;
    final int start = ui.offset ~/ page * page, end = math.min(start + page, total);
    final List<Model> grown = models;
    Widget thumbnail(int i) {
      final (List<Model>, int) key = (grown, i);
      return _thumbnail(
        'Variant $i',
        '#$i',
        _Drawn(
          (key, widget.atlas),
          ui.icons[key],
          () => ui.icons[key] = variation(recipe, grown, i).render(widget.atlas, pixels: 144),
          alt: 'Variation $i',
          height: 78,
          keep: true,
        ),
        () => _pickVariant(recipe, i),
        active: modelIndex == i,
      );
    }

    return stack(<Widget>[
      Row(children: <Widget>[
        Expanded(child: label('${ui.exact ? 'Iris' : 'Sketch'} · ${counted(total, 'variant')}', size: 12, bold: true)),
        if (total > 4)
          tool('Variant gallery', () => setState(() => ui.gallery = !ui.gallery), icon: ArcaneIcon.layoutGrid, active: ui.gallery),
        if (total > page) ...<Widget>[
          tool('Previous variants', start == 0 ? null : () => setState(() => ui.offset = start - page), icon: ArcaneIcon.chevronLeft),
          tool('Next variants', end == total ? null : () => setState(() => ui.offset = end), icon: ArcaneIcon.chevronRight),
        ],
      ]),
      for (int row = start; row < end; row += 4)
        Row(spacing: 3, children: <Widget>[
          for (int i = row; i < row + 4; i++)
            i < end ? thumbnail(i) : const Expanded(child: SizedBox.shrink()),
        ]),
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

  /// The picture of [recipe] with its controls. [tools] belong to the list or the graph beside it.
  Widget recipeScene(Recipe recipe, double height, {List<Widget> tools = const <Widget>[]}) {
    final _DesignerState ui = designer;
    final bool ready = recipe.issues.isEmpty && models.isNotEmpty;
    final Model? model = ready ? models[modelIndex] : null;
    final ({int width, int height, int depth})? size = model == null || model.voxels.isEmpty ? null : model.size;
    return stack(<Widget>[
      previewToolbar(<Widget>[
        if (canSampleTools)
          action(
            'Generate variants',
            generating || !ready || ui.through != null || ui.painting != null
                ? null
                : () {
                    if (ui.isolated) setState(() => ui.isolated = false);
                    generateModels(previewSeed: ui.previewSeed, decay: ui.decay);
                  },
            primary: true,
          ),
        ...objectTools(),
        ...tools,
      ]),
      if (viewError.isNotEmpty) problemLine(viewError, viewProblem),
      if (!ui.exact && ui.fields.pending) hint('Sampling warp noise…'),
      if (ui.fields.error case final String error when !ui.exact) hint('Approximate warp. $error'),
      for (final String issue in recipe.issues.take(8)) label(issue, size: 12, wrap: true, color: paint.problem),
      if (model != null) ...<Widget>[
        _RecipeViewport(this, recipe, height, key: ValueKey<String>(path)),
        label(
          <String>[
            if (size != null) '${size.width} × ${size.height} × ${size.depth}',
            counted(model.voxels.length, 'block'),
            '#$modelIndex',
          ].join(' · '),
          size: 12,
          muted: true,
        ),
        decaySlider(
          recipeValue(objectOrEmpty(recipe.doc['wear'])['decay'], 0, fallback: ProceduralWear.decay, params: recipe.usualParams),
          ui.decay,
          (double? next) => ui.decay = next,
        ),
        variantStrip(recipe),
        if (ui.clipped) hint('Only part of this large object is drawn.'),
      ],
    ], gap: 6);
  }
}
