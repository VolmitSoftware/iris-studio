part of 'studio.dart';

Widget drawRecipe(State<Studio> studio, double w, double h) => (studio as _Studio).recipeDesign(w, h);

class _DesignerState {
  final parents = RecipeParents();
  final brushes = <int,_StencilMode>{};
  bool showGallery = false;
  int checked = 0;
  final checks = <int,String>{};
  Object? run;
  Pack? checkSource;
  final fields = _RecipeFields();
  WarpSliderEdits sliders = WarpSliderEdits();
  bool graph = false, materialGraph = false;
  (int, int, int)? picked;
  int? painting;
  bool erase = false, highlight = false, handles = false;
  String handle = '';
  Growth? sketch;
  int? sketchIndex;
  String stage = '';
  final layout = _RecipeLayout();
  String resource = '', node = '', section = 'Parts';
  final collapsed = <String>{}, locked = <String>{};
  bool isolated = false, exact = false, clipped = false;
  int? previewSeed, through;
  final values = <int,Map<String,double>>{};
  double? decay, checkDecay;
  int offset = 0;

  /// The digit of a hand whose own settings are open: 0 is the thumb, -1 none.
  int digit = -1;
  String? signature;
  final Map<(List<Model>, int), Pixels> icons = <(List<Model>, int), Pixels>{};
  void reset(String file) {
    node = '';
    fields.clear();
    painting = null;
    picked = null;
    highlight = handles = erase = false;
    sketch = null;
    sketchIndex = null;
    handle = '';
    showGallery = false;
    parents.saved.clear();
    brushes.clear();
    checks.clear();
    run = null;
    checkSource = null;
    sliders = WarpSliderEdits();
    graph = materialGraph = false;
    stage = '';
    layout.reset();
    resource = file;
    section = 'Parts';
    collapsed.clear();
    locked.clear();
    isolated = exact = clipped = false;
    through = null;
    values.clear();
    previewSeed = decay = null;
    offset = 0;
    digit = -1;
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
        for (final String name in <String>[...recipeTemplates, ...buildingTemplates])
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
    final List<PartSlot> slots = _slots(parent);
    final String? snippets = widget.schemas
        .forms(widget.schemas.at('procedural', null, <dynamic>['parts', 0]))
        .where((Setting form) => form.snippet)
        .firstOrNull
        ?.resource;
    PartSlot slot = slots.first;
    void add(Object data) => recipeEdit((Recipe recipe) {
      designer.stage = '';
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
                      PartSlot.copy => parent.kind == 'hand' ? 'Fingertips' : 'Limb tips',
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
          if (savedParts.isNotEmpty) ...[
            group('Saved parts'),
            for (final name in savedParts.keys)
              Row(
                children: [
                  Expanded(
                    child: rowItem(
                      'Insert $name',
                      () => graftRecipe(parent, savedParts[name]!),
                      text: name,
                      leading: art('objects'),
                    ),
                  ),
                  tool(
                    'Forget $name',
                    () => run(() async {
                      savedParts.remove(name);
                      await host.write('part-library', jsonEncode(savedParts));
                    }),
                    icon: ArcaneIcon.x,
                  ),
                ],
              ),
          ],
          if (index.byType['procedural']?.isNotEmpty == true) ...[
            group('Combine recipes'),
            bar([
              action('Link recipe', () {
                closePanel();
                selectAsset('Link recipe', index.byType['procedural']!.where((f) => f != path).toList(), '', (file) {
                  if (recipeReaches(pack, file, path)) {
                    setState(() => message = 'This link would put a recipe inside itself.');
                    return;
                  }
                  add(<String, dynamic>{
                    'object': <String, dynamic>{
                      'place': <dynamic>[file.substring(0, file.length - 5)],
                    },
                  });
                });
              }),
              action('Insert another recipe', () {
                selectAsset(
                  'Choose a recipe',
                  index.byType['procedural']!,
                  '',
                  (file) {
                    try {
                      graftRecipe(parent, pack.read(file));
                    } catch (error) {
                      setState(() => message = problemText(error));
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
      designer.stage = '';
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
          if (savedParts.containsKey(name)) hint('Choose a new name.'),
          bar([
            action('Save as recipe', () {
              closePanel();
              newResource(type: 'procedural', initial: recipe.template(selected));
            }),
            action(
              'Save to library',
              busy || name.isEmpty || savedParts.containsKey(name)
                  ? null
                  : () => run(() async {
                      final entry = recipe.template(selected);
                      await host.write(
                        'part-library',
                        jsonEncode({...savedParts, name: entry}),
                      );
                      savedParts[name] = entry;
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
                PartSlot.copy => '${node.key} ${node.kind == 'hand' ? 'fingertips' : 'limb tips'}',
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

  Widget _partTools(Recipe recipe, RecipePart? selected, {bool compact = false}) {
    final bool removable = selected != null && recipe.removable(selected);
    void Function()? shift(int by) => selected != null && recipe.canShift(selected, by)
        ? () => recipeEdit((Recipe r) => designer.node = r.shift(r.byKey(selected.key), by))
        : null;
    final actions = <Widget>[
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
      if (!compact) const Spacer(),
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
    ];
    return compact ? bar(actions) : Row(children: actions);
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
                  designer.picked = null;
                  designer.node = node.key;
                  designer.digit = -1;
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
        child: _partTools(recipe, selected),
      ),
    ], gap: 0);
  }

  Widget recipeDesign(double w, double h) {
    final _DesignerState ui = designer;
    final (Recipe recipe, RecipePart? selected) = openRecipe();
    final ObjectGraph? graph = ui.graph
        ? ObjectGraph(recipe, materials: ui.materialGraph, drawn: ui.exact ? const {} : ui.values[modelIndex] ?? const {})
        : null;
    if (graph != null && !graph.nodes.containsKey(ui.stage)) ui.stage = '';
    final bool narrow = w < 890;
    if (ui.painting != null &&
        (ui.stage != 'warp${ui.painting}' || ui.painting! >= recipe.warps.length || recipe.warps[ui.painting!]['mask'] == null)) {
      ui.painting = null;
    }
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
      if (ui.picked != null && !ui.exact && ui.section == 'Parts') ..._blockTrace(recipe),
      switch (ui.section) {
        'Materials' => recipeMaterials(recipe),
        'Params' => recipeParams(recipe),
        'Themes' => recipeThemes(recipe),
        'Variants' => variationSettings(recipe),
        'Placement' => stack([
          objectPlacements(),
          if (models.isNotEmpty) materialCounts(models[modelIndex]),
        ]),
        _ when graph != null => _graphTools(graph, selected),
        _ =>
          selected == null
              ? action('Add part', () => insertPart(null))
              : partInspector(recipe, selected),
      },
    ], gap: 7);
    if (graph != null) return _graphWorkspace(graph, selected, detail, w, h);
    final tree = recipeHierarchy(recipe, selected, narrow ? null : h);
    final Widget scene = recipeScene(recipe, h, editing:true, tools: <Widget>[
      tool('Object graph', () => setState(() => ui.graph = true)),
      tool('New template', createRecipe),
      tool(
        'Vary seed',
        () => recipeEdit((Recipe recipe) {
          ui.previewSeed = null;
          recipe.doc['seed'] = math.Random().nextInt(2147483647);
        }),
      ),
    ]);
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
