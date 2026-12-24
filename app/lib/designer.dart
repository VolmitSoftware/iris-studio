part of 'studio.dart';

class _DesignerState {
  String resource = '', node = '', section = 'Parts';
  final collapsed = <String>{}, locked = <String>{};
  bool isolated = false, exact = false, clipped = false;
  int? previewSeed;
  double? decay;
  int offset = 0;
  String? signature;
  final Map<(List<Model>, int), Pixels> icons = <(List<Model>, int), Pixels>{};
  final saved = <String, Json>{};
  void reset(String file) {
    node = '';
    resource = file;
    section = 'Parts';
    collapsed.clear();
    locked.clear();
    isolated = exact = clipped = false;
    previewSeed = decay = null;
    offset = 0;
    signature = null;
    icons.clear();
  }
}

extension _Designer on _Studio {
  void createRecipe() {
    pickChoice(
      'Object templates',
      '',
      Choices.of([
        for (final name in recipeTemplates)
          Choice(name, counted(recipeTemplate(name)['variants'], 'variation')),
      ]),
      (name) => newResource(type: 'procedural', initial: recipeTemplate(name)),
    );
  }

  void recipeEdit(void Function(Recipe) fn) {
    mutate((root) => fn(Recipe(root)));
  }

  /// What the schema says about a shape.
  String _aboutPart(String kind) => kind == partGroup
      ? ''
      : widget.schemas.resolve(widget.schemas.at('procedural', null, <dynamic>['parts', 0, kind])).doc;

  /// Where a new part can go in [parent], the usual place first.
  List<PartSlot> _slots(RecipePart? parent) => switch (parent?.kind) {
    partFile => const <PartSlot>[],
    'choose' => const <PartSlot>[PartSlot.option, PartSlot.child],
    _ when parent != null && parent.holdsCopy && !parent.needsCopy && parent.shape['part'] == null =>
      const <PartSlot>[PartSlot.copy, PartSlot.child],
    _ => const <PartSlot>[PartSlot.child],
  };

  void insertPart(RecipePart? parent) {
    final Map<String, Json> saved = designer.saved;
    final List<PartSlot> slots = _slots(parent);
    final String? snippets = widget.schemas
        .forms(widget.schemas.at('procedural', null, <dynamic>['parts', 0]))
        .where((Setting form) => form.snippet)
        .firstOrNull
        ?.resource;
    PartSlot slot = slots.first;
    void add(Object data) => recipeEdit((Recipe recipe) {
      designer.node = recipe.append(parent == null ? null : recipe.byKey(parent.key), data, slot: slot);
      designer.collapsed.remove(parent?.key);
    });
    panel(
      'Add part',
      (w, h) => scroll(
        stack([
          if (parent != null)
            Row(
              children: <Widget>[
                Expanded(child: label(parent.title, size: 12, muted: true)),
                if (slots.length > 1)
                  for (final PartSlot place in slots)
                    tool(switch (place) {
                      PartSlot.child => 'Child',
                      PartSlot.option => 'Option',
                      PartSlot.copy => 'Limb tips',
                    }, () => setPanel(() => slot = place), active: slot == place),
              ],
            ),
          for (final String kind in <String>[...shapesByName.keys, partGroup])
            rowItem(
              'Add $kind',
              () {
                closePanel();
                if (kind != 'object') return add(Recipe.newPart(kind));
                pickChoice(
                  'Choose object',
                  '',
                  widget.schemas.values.resource('objects', index),
                  (String key) => add(<String, dynamic>{
                    'object': <String, dynamic>{'place': <dynamic>[key]},
                  }),
                );
              },
              text: partName(kind),
              leading: partIcon(kind)(size: IconSize.sm),
              tip: _aboutPart(kind),
            ),
          if (index.byType[snippets]?.isNotEmpty ?? false)
            rowItem(
              'Add snippet',
              () {
                closePanel();
                pickChoice('Choose snippet', '', widget.schemas.values.resource(snippets!, index, lists: slot == PartSlot.child), add);
              },
              text: 'Snippet',
              leading: partIcon(partFile)(size: IconSize.sm),
            ),
          if (saved.isNotEmpty) ...[
            group('Saved parts'),
            for (final name in saved.keys)
              Row(
                children: [
                  Expanded(
                    child: rowItem(
                      'Insert $name',
                      () => graftRecipe(parent, saved[name]!),
                      text: name,
                      leading: art('objects'),
                    ),
                  ),
                  tool(
                    'Forget $name',
                    () => run(() async {
                      saved.remove(name);
                      await host.write('part-library', jsonEncode(saved));
                    }),
                    icon: ArcaneIcon.x,
                  ),
                ],
              ),
          ],
          if (index.byType['procedural']?.isNotEmpty == true) ...[
            group('Combine recipes'),
            bar([
              action('Insert another recipe', () {
                selectAsset(
                  'Choose a recipe',
                  index.byType['procedural']!,
                  '',
                  (file) {
                    try {
                      graftRecipe(parent, pack.read(file));
                    } catch (error) {
                      setState(() => message = error.toString());
                    }
                  },
                );
              }),
            ]),
          ],
        ], gap: 6),
        h,
      ),
    );
  }

  void graftRecipe(RecipePart? parent, Json template) {
    closePanel();
    recipeEdit((recipe) {
      final target = parent == null ? null : recipe.byKey(parent.key);
      designer.node = recipe.graft(target, template);
      designer.collapsed.remove(parent?.key);
    });
  }

  void savePart(Recipe recipe, RecipePart selected) {
    String text = '';
    panel('Save part', (double w, double h) {
      final String name = text.trim();
      return scroll(
        stack([
          TextInput(
            label: 'Part name',
            value: text,
            onChanged: (String v) => setState(() => text = v),
          ),
          if (designer.saved.containsKey(name)) hint('Choose a new name.'),
          bar([
            action(
              'Save to library',
              busy || name.isEmpty || designer.saved.containsKey(name)
                  ? null
                  : () => run(() async {
                      final entry = recipe.template(selected);
                      await host.write(
                        'part-library',
                        jsonEncode({...designer.saved, name: entry}),
                      );
                      designer.saved[name] = entry;
                      closePanel();
                    }),
              primary: true,
            ),
          ]),
        ]),
        h,
      );
    });
  }

  void movePart(Recipe recipe, RecipePart selected) {
    final Map<String, (RecipePart?, PartSlot)> places = <String, (RecipePart?, PartSlot)>{
      if (selected.parent != null) 'Root': (null, PartSlot.child),
      for (final RecipePart node in recipe.nodes)
        if (!selected.contains(node))
          for (final PartSlot slot in _slots(node))
            if (selected.parent != node || (slot == PartSlot.option) != (selected.option != null))
              switch (slot) {
                PartSlot.child => node.key,
                PartSlot.option => '${node.key} option',
                PartSlot.copy => '${node.key} limb tips',
              }: (node, slot),
    };
    pickChoice(
      'Move part',
      '',
      Choices.of(<Choice>[
        for (final MapEntry<String, (RecipePart?, PartSlot)> place in places.entries)
          Choice(place.key, place.value.$1?.title ?? ''),
      ]),
      (String place) => recipeEdit((Recipe current) {
        final (RecipePart? node, PartSlot slot) = places[place]!;
        designer.node = current.move(
          current.byKey(selected.key),
          node == null ? null : current.byKey(node.key),
          slot: slot,
        );
        designer.collapsed.clear();
      }),
    );
  }

  Widget recipeHierarchy(Recipe recipe, RecipePart? selected, double? height) {
    final nodes = <RecipePart>[];
    RecipePart? hidden;
    for (final node in recipe.nodes) {
      if (hidden?.contains(node) == true) continue;
      hidden = designer.collapsed.contains(node.key) ? node : null;
      nodes.add(node);
    }
    Widget part(int index) {
      final node = nodes[index];
      final folded = designer.collapsed.contains(node.key);
      final bool hasChildren = recipe.nodes.any((RecipePart other) => other.parent == node);
      return Container(
        height: 28,
        color: node == selected
            ? paint.selected
            : paint.propertyBackground(node.depth, index.isOdd),
        padding: EdgeInsets.only(
          left: 4 + math.min(72, node.depth * 14).toDouble(),
        ),
        child: Row(
          children: [
            SizedBox(
              width: 24,
              child: hasChildren
                  ? tool(
                      'Toggle ${node.key}',
                      () => setState(() {
                        if (!designer.collapsed.remove(node.key)) {
                          designer.collapsed.add(node.key);
                        }
                      }),
                      icon: folded
                          ? ArcaneIcon.chevronRight
                          : ArcaneIcon.chevronDown,
                      padding: 3,
                    )
                  : null,
            ),
            Expanded(
              child: _Press(
                'Select ${node.key}',
                () => setState(() {
                  designer.node = node.key;
                  designer.section = 'Parts';
                }),
                fill: true,
                padding: 3,
                tip: '${node.title} · ${node.key}',
                child: Row(
                  spacing: 5,
                  children: <Widget>[
                    partIcon(node.kind)(size: IconSize.xs),
                    Expanded(child: label(node.title, size: 12, bold: node == selected)),
                  ],
                ),
              ),
            ),
          ],
        ),
      );
    }

    final bool removable = selected != null && recipe.removable(selected);
    void Function()? shift(int by) => selected != null && recipe.canShift(selected, by)
        ? () => recipeEdit((Recipe r) => designer.node = r.shift(r.byKey(selected.key), by))
        : null;
    Widget scope(bool isolated) {
      final active = designer.isolated == isolated;
      return Expanded(
        child: _Press(
          isolated ? 'Only this subtree' : 'Whole model',
          () => setState(() => designer.isolated = isolated),
          active: active,
          fill: true,
          padding: 0,
          height: 26,
          tip: isolated
              ? 'Preview the selected part and its children'
              : 'Preview all parts',
          child: Center(
            child: label(
              isolated ? 'Subtree' : 'Whole model',
              size: 12,
              bold: active,
              muted: !active,
            ),
          ),
        ),
      );
    }

    return stack([
      Container(
        height: 38,
        color: paint.panel,
        padding: const EdgeInsets.only(left: 10, right: 5),
        child: Row(
          children: [
            Expanded(child: label('Hierarchy', size: 12, bold: true)),
            tool('Add root', () => insertPart(null), icon: ArcaneIcon.plus),
            tool(
              'Add child',
              selected == null || _slots(selected).isEmpty ? null : () => insertPart(selected),
              icon: ArcaneIcon.cornerDownRight,
            ),
          ],
        ),
      ),
      rule(),
      inset(Row(spacing: 2, children: [scope(false), scope(true)]), x: 6, y: 5),
      rule(),
      if (height == null)
        for (int i = 0; i < nodes.length; i++) part(i)
      else
        ListView.builder(
          key: ValueKey('tree-$path'),
          height: math.max(1, height - 113),
          itemExtent: 28,
          itemCount: nodes.length,
          itemBuilder: (_, i) => part(i),
        ),
      rule(),
      Container(
        color: paint.panel,
        height: 36,
        padding: const EdgeInsets.symmetric(horizontal: 5),
        child: Row(
          children: [
            tool(
              'Move part',
              removable ? () => movePart(recipe, selected) : null,
              icon: ArcaneIcon.move,
            ),
            tool('Move part up', shift(-1), icon: ArcaneIcon.arrowUp),
            tool('Move part down', shift(1), icon: ArcaneIcon.arrowDown),
            tool(
              'Duplicate part',
              selected == null || selected.isCopy
                  ? null
                  : () => recipeEdit(
                      (r) => designer.node = r.duplicate(r.byKey(selected.key)),
                    ),
              icon: ArcaneIcon.copy,
            ),
            tool(
              'Save part',
              selected == null ? null : () => savePart(recipe, selected),
              icon: ArcaneIcon.save,
            ),
            const Spacer(),
            tool(
              'Remove part',
              removable
                  ? () => recipeEdit((r) {
                      r.remove(r.byKey(selected.key));
                      designer.node = selected.parent?.key ?? '';
                    })
                  : null,
              icon: ArcaneIcon.trash2,
            ),
          ],
        ),
      ),
    ], gap: 0);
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

  Widget recipeScene(Recipe recipe, RecipePart? selected, double h) {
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
          tool('New template', createRecipe),
          tool(
            'Vary seed',
            () => recipeEdit((r) {
              ui.previewSeed = null;
              r.doc['seed'] = math.Random().nextInt(2147483647);
            }),
          ),
          ?usedBy(index.structuresWith(path)),
          if (tab == 'Tool') editInPack(),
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

  Widget recipeDesigner(double w, double h, Json doc) {
    final ui = designer;
    if (ui.resource != path) {
      ui.reset(path);
      modelIndex = 0;
      objectUI.material = '';
      galleryPath = '';
    }
    final recipe = Recipe(doc);
    final selected =
        recipe.nodes.where((p) => p.key == ui.node).firstOrNull ??
        recipe.nodes.firstOrNull;
    ui.node = selected?.key ?? '';
    try {
      prepareRecipe(recipe, selected);
    } catch (error) {
      recipe.issues.add('Could not sketch this recipe. $error');
    }
    final tree = recipeHierarchy(recipe, selected, w < 890 ? null : h);
    final bool narrow = w < 890;
    final detail = stack([
      tabLine(<Widget>[
        for (final String name in const <String>['Parts', 'Materials', 'Params', 'Themes', 'Variants', 'Placement'])
          tool(
            name,
            () => setState(() => ui.section = name),
            active: ui.section == name,
            tab: true,
            padding: narrow ? 4 : 5,
            size: narrow ? 12 : 13,
          ),
      ]),
      switch (ui.section) {
        'Materials' => recipeMaterials(recipe),
        'Params' => recipeParams(recipe),
        'Themes' => recipeThemes(recipe),
        'Variants' => variationSettings(recipe),
        'Placement' => stack([
          objectPlacements(),
          if (models.isNotEmpty) materialCounts(models[modelIndex]),
        ]),
        _ =>
          selected == null
              ? action('Add part', () => insertPart(null))
              : partInspector(recipe, selected),
      },
    ], gap: 7);
    final scene = recipeScene(recipe, selected, h);
    if (narrow) {
      return splitView(w, h, scene, stack([tree, detail]), width: 360);
    }
    final treeWidth = paneWidth('Parts tree', 210, 183, w - 660);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: treeWidth - 6,
          height: h,
          color: paint.inset,
          child: tree,
        ),
        paneDivider('Parts tree', treeWidth, h, 183, w - 660, left: true),
        Expanded(
          child: splitView(
            w - treeWidth,
            h,
            scene,
            detail,
            width: 396,
            id: 'recipe-$path-${ui.node}-${ui.section}',
          ),
        ),
      ],
    );
  }
}
