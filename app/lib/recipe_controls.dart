part of 'studio.dart';

IconData partIcon(String kind) => switch (kind) {
  'stem' => ArcaneIcon.spline,
  'blob' => ArcaneIcon.circle,
  'branches' => ArcaneIcon.gitBranch,
  'cluster' => ArcaneIcon.boxes,
  'colony' => ArcaneIcon.treeDeciduous,
  'field' => ArcaneIcon.mountain,
  'hand' => ArcaneIcon.hand,
  'object' => ArcaneIcon.package,
  'box' => ArcaneIcon.box,
  'wall' => ArcaneIcon.brickWall,
  'roof' => ArcaneIcon.tent,
  'steps' => ArcaneIcon.signal,
  'building' => ArcaneIcon.house,
  'blocks' => ArcaneIcon.blocks,
  'drawing' => ArcaneIcon.grid3x3,
  'choose' => ArcaneIcon.shuffle,
  partFile => ArcaneIcon.link,
  _ => ArcaneIcon.group,
};

extension _RecipeControls on _Studio {
  Widget partInspector(Recipe recipe, RecipePart part) {
    final Json doc = recipe.doc;
    if (part.file != null) {
      return stack(<Widget>[
        Row(
          spacing: 6,
          children: <Widget>[partIcon(part.kind)(size: IconSize.sm), Expanded(child: heading(part.title))],
        ),
        _FormRow(this, _Cursor(this, doc, part.trail.sublist(0, part.trail.length - 1)), part.trail.last, 1).row,
      ], gap: 5);
    }
    final Object? role = part.data['role'];
    return stack(<Widget>[
      Row(
        spacing: 6,
        children: <Widget>[
          partIcon(part.kind)(size: IconSize.sm),
          Expanded(child: heading(part.title)),
          if (recipe.roles.contains(role))
            tool('Rename role $role', () => _renameRole(recipe, role as String), icon: ArcaneIcon.pencil),
          tool('All part settings', () => jump(part.trail), icon: ArcaneIcon.ellipsis),
        ],
      ),
      settingForm(doc, part.trail, names: const <String>['role']),
      if (part.option != null)
        settingForm(doc, part.trail.sublist(0, part.trail.length - 1)),
      if (part.shape.isNotEmpty || part.kind != partGroup && part.kind != 'choose') ...<Widget>[
        group(part.name),
        if (part.kind == 'blocks')
          settingForm(doc, part.trail, names: const <String>['blocks'])
        else if (part.kind == 'drawing' && part.shape.isEmpty)
          settingForm(doc, part.trail, names: const <String>['drawing'])
        else if (part.kind == 'drawing')
          _DrawingEditor(
            this,
            doc,
            <dynamic>[...part.trail, 'drawing'],
            part: part.data,
            key: ValueKey<String>('drawing/$path/${part.key}'),
          )
        else if (part.kind == 'hand')
          handControls(recipe, part)
        else
          settingForm(doc, <dynamic>[...part.trail, part.kind]),
      ],
      group('Part'),
      settingForm(
        doc,
        part.trail,
        without: <String>{'role', if (!part.isBuilt) ...<String>{'turn', 'mirror'}, if (part.parent == null || part.isCopy || part.option != null) 'at', ...shapesByName.keys},
      ),
    ], gap: 5);
  }

  void _renameRole(Recipe recipe, String role) => namePanel(
    'Rename role',
    'Material role',
    role,
    recipe.roles,
    (String to) => recipeEdit((Recipe recipe) => recipe.renameRole(role, to)),
  );

  /// The entries of a list that other settings of the recipe call by [name].
  Widget _entries(
    Recipe recipe,
    String key,
    String noun,
    void Function(Recipe recipe, String from, String to) rename, {
    required String usual,
    String name = 'name',
    bool required = false,
    Iterable<String> offered = const <String>[],
  }) {
    final List<dynamic> entries = recipe.doc[key] as List<dynamic>? ?? const <dynamic>[];
    final Set<Object?> taken = <Object?>{for (final Object? entry in entries) if (entry is Json) entry[name]};
    final _Cursor? list = entries.isEmpty ? null : _Cursor(this, recipe.doc, <dynamic>[key]);
    void add(String id) {
      final Json schema = widget.schemas.at('procedural', recipe.doc, <dynamic>[key, 0]);
      final Json entry = widget.schemas.initial(schema, reference: index.firstKey)! as Json;
      recipeEdit((Recipe recipe) =>
          (recipe.doc.putIfAbsent(key, () => <dynamic>[]) as List<dynamic>).add(<String, dynamic>{...entry, name: id}));
    }

    Widget row(int i, Json entry) {
      final Object? id = entry[name];
      final String title = id is String && id.isNotEmpty ? id : '${words(noun)} ${i + 1}';
      return stack(<Widget>[
        rule(),
        Row(
          children: <Widget>[
            Expanded(child: heading(title)),
            tool(
              'Rename $title',
              () => namePanel('Rename $noun', words(name), title, taken, (String to) {
                if (title != id) return _Cursor(this, recipe.doc, <dynamic>[key, i]).put(name, to);
                recipeEdit((Recipe recipe) => rename(recipe, title, to));
              }),
              icon: ArcaneIcon.pencil,
            ),
            tool('All settings of $title', () => jump(<dynamic>[key, i]), icon: ArcaneIcon.ellipsis),
            tool(
              'Remove $title',
              required && entries.length == 1 ? null : () => list!.remove(i),
              icon: ArcaneIcon.trash2,
            ),
          ],
        ),
        settingForm(recipe.doc, <dynamic>[key, i], without: <String>{name}, owner: title),
      ], gap: 4);
    }

    void addNamed() => namePanel('Add $noun', words(name), Recipe.unusedName(taken, usual), taken, add);
    return stack(<Widget>[
      bar(<Widget>[
        action(
          'Add $noun',
          offered.isEmpty
              ? addNamed
              : () => pickChoice('Add $noun', '', Choices.values(offered), add, other: (label: 'Other name', open: addNamed)),
        ),
      ]),
      for (final (int i, Object? entry) in entries.indexed)
        // A string names a file of the pack.
        entry is Json ? row(i, entry) : settingForm(recipe.doc, <dynamic>[key], names: <Object>[i]),
    ], gap: 5);
  }

  Widget recipeMaterials(Recipe recipe) => stack(<Widget>[
    _entries(recipe, 'materials', 'role', (Recipe recipe, String from, String to) => recipe.renameRole(from, to),
        usual: 'accent', name: 'role', required: true, offered: recipe.builtRoles.difference(recipe.roles)),
    rule(),
    settingForm(recipe.doc, const <dynamic>[], names: const <String>['decorations']),
  ], gap: 5);

  Widget recipeParams(Recipe recipe) =>
      _entries(recipe, 'params', 'param', (Recipe recipe, String from, String to) => recipe.renameParam(from, to), usual: 'size');

  Widget recipeThemes(Recipe recipe) => stack(<Widget>[
    _entries(recipe, 'themes', 'theme', (Recipe recipe, String from, String to) => recipe.renameTheme(from, to), usual: 'theme'),
    rule(),
    settingForm(recipe.doc, const <dynamic>[], names: const <String>['wear']),
  ], gap: 5);

  Widget variationSettings(Recipe recipe) {
    final ui = designer;
    final doc = recipe.doc;
    final seed = doc['seed'] ?? ProceduralObject.seed;
    final Set<String> amounts = recipe.amounts(widget.schemas);
    return stack([
      heading('Variations'),
      inspectorField(
        'Variants',
        doc['variants'] ?? ProceduralObject.variants,
        (n) => mutate((d) => d['variants'] = n),
        min: ProceduralObject.variantsRange.min,
        max: ProceduralObject.variantsRange.max,
      ),
      inspectorField(
        'Recipe seed',
        seed,
        (n) => mutate((d) {
          d['seed'] = n;
          ui.previewSeed = null;
        }),
      ),
      inspectorField(
        'Preview seed',
        ui.previewSeed ?? seed,
        (n) => setState(() => ui.previewSeed = n),
      ),
      if (ui.previewSeed != null)
        bar([
          tool(
            'Use seed',
            () => mutate((d) {
              d['seed'] = ui.previewSeed;
              ui.previewSeed = null;
            }),
          ),
          tool('Reset preview', () => setState(() => ui.previewSeed = null)),
        ]),
      group('Mutation locks'),
      bar([
        for (final String key in amounts)
          tool(
            words(key),
            () => setState(() {
              if (!ui.locked.remove(key)) ui.locked.add(key);
            }),
            active: ui.locked.contains(key),
          ),
      ], gap: 3),
      bar([
        action(
          'Mutate',
          () => recipeEdit(
            (Recipe r) => r.vary(widget.schemas, math.Random().nextInt(2147483647), ui.locked),
          ),
          primary: true,
        ),
        tool('Unlock all', ui.locked.isEmpty ? null : () => setState(ui.locked.clear)),
      ]),
      rule(),
      settingForm(doc, const <dynamic>[], without: const <String>{
        'variants', 'seed', 'materials', 'parts', 'params', 'themes', 'wear', 'decorations', //
      }),
    ], gap: 7);
  }
}
