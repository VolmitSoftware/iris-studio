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
  /// The settings of [part], with the [tools] that the graph has no list for.
  Widget partInspector(Recipe recipe, RecipePart part, {List<Widget> tools = const <Widget>[]}) {
    final Json doc = recipe.doc;
    if (part.file != null) {
      return stack(<Widget>[
        Row(
          spacing: 6,
          children: <Widget>[
            partIcon(part.kind)(size: IconSize.sm),
            Expanded(child: heading(part.title)),
            ...tools,
          ],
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
          if (recipe.roles.contains(role)) tool('Rename role $role', () => _renameRole(recipe, role as String), icon: ArcaneIcon.pencil),
          tool('All part settings', () => jump(part.trail), icon: ArcaneIcon.slidersHorizontal),
          ...tools,
        ],
      ),
      settingForm(doc, part.trail, names: const <String>['role']),
      if (part.option != null) settingForm(doc, part.trail.sublist(0, part.trail.length - 1)),
      if (part.shape.isNotEmpty || part.kind != partGroup && part.kind != 'choose') ...<Widget>[
        group(part.name),
        if (part.kind == 'colony' && part.data['colony'] is Json)
          _CrownEditor(
            part.shape,
            designer.values[modelIndex] ?? const {},
            (points) => recipeEdit((r) {
              final shape = r.byKey(part.key).shape;
              if (points == null) {
                shape.remove('profile');
              } else {
                shape['profile'] = points;
              }
            }),
            key: ValueKey((path, part.key)),
          ),
        if (part.kind == 'object') ..._linkedInputs(recipe, part),
        if (part.kind == 'cluster' && part.shape['layout'] == 'BAYS')
          hint('Each bay faces forward. Margin leaves space at both ends. Spacing sets the minimum width.'),
        if (part.kind == 'blocks')
          settingForm(doc, part.trail, names: const <String>['blocks'])
        else if (part.kind == 'drawing' && part.shape.isEmpty)
          settingForm(doc, part.trail, names: const <String>['drawing'])
        else if (part.kind == 'drawing')
          _DrawingEditor(this, doc, <dynamic>[...part.trail, 'drawing'], part: part.data, key: ValueKey<String>('drawing/$path/${part.key}'))
        else if (part.kind == 'hand')
          handControls(recipe, part)
        else
          settingForm(
            doc,
            <dynamic>[...part.trail, part.kind],
            without: {
              if (part.kind == 'cluster' && part.shape['layout'] == 'BAYS') ...['count', 'rows', 'on', 'face'],
              if (part.kind == 'cluster' && part.shape['layout'] != 'BAYS') 'margin',
            },
          ),
      ],
      group('Part'),
      settingForm(
        doc,
        part.trail,
        without: <String>{
          'role',
          if (!part.isBuilt) ...<String>{'turn', 'mirror'},
          if (part.parent == null || part.isCopy || part.option != null) 'at',
          ...shapesByName.keys,
        },
      ),
    ], gap: 5);
  }

  void _renameRole(Recipe recipe, String role) =>
      namePanel('Rename role', 'Material role', role, recipe.roles, (String to) => recipeEdit((Recipe recipe) => recipe.renameRole(role, to)));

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
    final Set<Object?> taken = <Object?>{
      for (final Object? entry in entries)
        if (entry is Json) entry[name],
    };
    final _Cursor? list = entries.isEmpty ? null : _Cursor(this, recipe.doc, <dynamic>[key]);
    void add(String id) {
      final Json schema = widget.schemas.at('procedural', recipe.doc, <dynamic>[key, 0]);
      final Json entry = widget.schemas.initial(schema, reference: index.firstKey)! as Json;
      recipeEdit((Recipe recipe) => (recipe.doc.putIfAbsent(key, () => <dynamic>[]) as List<dynamic>).add(<String, dynamic>{...entry, name: id}));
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
            tool('All settings of $title', () => jump(<dynamic>[key, i]), icon: ArcaneIcon.slidersHorizontal),
            tool('Remove $title', required && entries.length == 1 ? null : () => list!.remove(i), icon: ArcaneIcon.trash2),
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
          offered.isEmpty ? addNamed : () => pickChoice('Add $noun', '', Choices.values(offered), add, other: (label: 'Other name', open: addNamed)),
        ),
      ]),
      for (final (int i, Object? entry) in entries.indexed)
        // A string names a file of the pack.
        entry is Json ? row(i, entry) : settingForm(recipe.doc, <dynamic>[key], names: <Object>[i]),
    ], gap: 5);
  }

  Widget recipeMaterials(Recipe recipe) => stack(<Widget>[
    _entries(
      recipe,
      'materials',
      'role',
      (Recipe recipe, String from, String to) => recipe.renameRole(from, to),
      usual: 'accent',
      name: 'role',
      required: true,
      offered: recipe.builtRoles.difference(recipe.roles),
    ),
    rule(),
    settingForm(recipe.doc, const <dynamic>[], names: const <String>['decorations']),
    if (models.isNotEmpty && models[modelIndex].voxels.isNotEmpty) ...<Widget>[rule(), materialCounts(models[modelIndex])],
  ], gap: 5);

  Widget recipeParams(Recipe recipe) => stack([
    if (recipe.hasHouseControls) ...[_houseControls(recipe), rule()],
    _entries(recipe, 'params', 'param', (Recipe recipe, String from, String to) => recipe.renameParam(from, to), usual: 'size'),
  ]);

  /// Presets write ordinary param values, so the range editor and undo stay in sync.
  Widget _houseSlider(int index, String title, num value, {bool age = false}) => Row(
    spacing: 8,
    children: [
      label(title, size: 12, bold: true),
      Expanded(
        child: Slider(
          label: title,
          min: 0,
          max: age ? 1 : 12,
          value: value.clamp(0, age ? 1 : 12).toDouble(),
          onChanged: (n) {
            final num next = age ? (n * 100).round() / 100 : n.round();
            if (next == value || history == null) return;
            change(() {
              if (age) designer.decay = null;
              designer.sliders.apply(history!, path, index, 'value', next, param: true);
            });
          },
        ),
      ),
      label(age ? '${(value * 100).round()}%' : counted(value.round(), 'block'), mono: true, size: 12),
    ],
  );

  Widget _leanShares(int index, Json formula) {
    final num low = formula['low'] ?? ProceduralFormula.low;
    final num high = formula['high'] ?? ProceduralFormula.high;
    if (low < 0 || high > 1 || low > high) return hint('Set Low and High between 0 and 1 in ascending order.');
    Widget share(String title, num amount, {required bool first}) => Row(
      spacing: 6,
      children: [
        SizedBox(width: 92, child: label(title, size: 12)),
        Expanded(
          child: Slider(
            label: title,
            min: 0,
            max: 100,
            value: amount.toDouble() * 100,
            onChanged: (n) {
              if (history == null) return;
              // The middle outcome always takes the remaining probability.
              final next = first ? math.min(n.round() / 100, high) : math.max((100 - n.round()) / 100, low);
              if (next == (first ? low : high)) return;
              change(() => designer.sliders.apply(history!, path, index, first ? 'low' : 'high', next, formula: true));
            },
          ),
        ),
        label('${(100 * amount).round()}%', size: 12, mono: true),
      ],
    );
    return stack([
      share('Straight share', low, first: true),
      share('Crooked share', 1 - high, first: false),
      hint('Slight lean gets the remaining ${((high - low) * 100).round()}%.'),
    ], gap: 3);
  }

  Widget _houseControls(Recipe recipe) {
    final byName = {for (final p in recipe.params) p['name']: p};
    bool matches(Json p, Object value) {
      final f = p['formula'];
      if (f is Json && (f['enabled'] ?? ProceduralFormula.enabled) && (f['operation'] ?? ProceduralFormula.operation) != ParamOperation.VALUE.name) {
        return false;
      }
      return switch ((p['value'], value)) {
        ([final lo, final hi], [final from, final to]) => lo == from && hi == to,
        _ => p['value'] == value,
      };
    }

    Widget houseChoice(String name, String label, Object value, {Object? tilt}) {
      final changes = {name: value, if (tilt != null && byName.containsKey('roof_tilt')) 'roof_tilt': tilt};
      return tool(
        label,
        () => recipeEdit((r) {
          for (final p in r.params) {
            if (changes[p['name']] case final Object next) {
              p['value'] = next;
              if (p['formula'] case final Json f) f['enabled'] = false;
            }
          }
        }),
        active: changes.entries.every((e) => matches(byName[e.key]!, e.value)),
      );
    }

    Widget reroll(String title, Set<String> names, String field, int usual, num maximum) {
      Iterable<Json> independent(Recipe r) => r.nodes.map((part) => part.data['building']).whereType<Json>()
          .where((b) => b[field] is int && b[field] != usual);
      bool varies(Json p) {
        if (!names.contains(p['name'])) return false;
        if (p['value'] case [num a, num b] when a != b) return true;
        final f = p['formula'];
        return f is Json &&
            (f['enabled'] ?? ProceduralFormula.enabled) &&
            (f['operation'] == ParamOperation.PICK.name || f['operation'] == ParamOperation.TRIANGLE.name);
      }

      return tool(
        title,
        recipe.params.any(varies) || independent(recipe).isNotEmpty
            ? () => recipeEdit((r) {
                for (final building in independent(r)) {
                  final next = (building[field] as int) + 1;
                  building[field] = next == usual || next > maximum ? usual + 1 : next;
                }
                for (final p in r.params.where(varies)) {
                  _reroll(p.putIfAbsent('formula', () => <String, dynamic>{}), ProceduralFormula.salt);
                }
              })
            : null,
      );
    }

    final lean = recipe.params.firstWhere((p) => p['name'] == 'crookedness');
    final weighted = lean['formula']?['operation'] == ParamOperation.PICK.name && (lean['formula']?['enabled'] ?? ProceduralFormula.enabled) == true;
    final aging =
        Recipe.paramsIn(recipe.doc['parts']).contains('age') &&
        (recipe.doc['wear'] is Json && recipe.doc['wear']['decay'] is Json && recipe.doc['wear']['decay']['param'] == 'damage');
    final separates = recipe.warps.any((w) => w['mode'] == WarpMode.EXPLODE.name && w['amount'] is Json && w['amount']['param'] == 'gap');
    return stack([
      for (final (i, p) in recipe.params.indexed)
        if (p['formula'] == null && p['value'] is num)
          if (aging && p['name'] == 'age')
            _houseSlider(i, 'Age', p['value'], age: true)
          else if (separates && p['name'] == 'gap')
            _houseSlider(i, 'Floor gap', p['value']),
      heading('Wall lean'),
      bar([
        houseChoice('crookedness', 'Straight', 0),
        houseChoice('crookedness', 'Slight', 1),
        houseChoice('crookedness', 'Crooked', 2),
        houseChoice('crookedness', 'Mixed', [0, 2]),
        tool(
          'Weighted',
          () => recipeEdit((r) {
            final p = r.params.firstWhere((p) => p['name'] == 'crookedness');
            final old = p['formula'];
            p['value'] = 0;
            p['formula'] = <String, dynamic>{
              if (old is Json && old['operation'] == ParamOperation.PICK.name) ...old,
              'enabled': true,
              'operation': ParamOperation.PICK.name,
              'b': 1,
              'c': 2,
            };
          }),
          active: weighted,
        ),
      ], gap: 3),
      if (weighted && lean['value'] == 0 && (lean['formula']['b'] ?? ProceduralFormula.b) == 1 && (lean['formula']['c'] ?? ProceduralFormula.c) == 2)
        _leanShares(recipe.params.indexOf(lean), lean['formula'])
      else if (weighted)
        hint('Edit the custom choices on the crookedness node in Graph.'),
      heading('Roof bend'),
      bar([
        houseChoice('roof_bend', 'Level', 0, tilt: 0),
        houseChoice('roof_bend', 'Gentle', 1, tilt: 0),
        houseChoice('roof_bend', 'Bent', 4, tilt: 1),
        houseChoice('roof_bend', 'Vary roof', [2, 4], tilt: [0, 2]),
      ], gap: 3),
      heading('Furniture placement'),
      bar([
        houseChoice('layout', 'Wall', 0),
        houseChoice('layout', 'Middle', 1),
        houseChoice('layout', 'Far wall', 2),
        houseChoice('layout', 'Vary by house', [0, 2]),
      ], gap: 3),
      heading('Decor'),
      bar([
        houseChoice('decor', 'Bare', 0),
        houseChoice('decor', 'Sparse', 1),
        houseChoice('decor', 'Furnished', 2),
        houseChoice('decor', 'Full', 3),
        houseChoice('decor', 'Vary', [1, 3]),
      ], gap: 3),
      bar([
        reroll('Reroll roof', {'roof_bend', 'roof_tilt'}, 'roofSalt', PartBuilding.roofSalt, PartBuilding.roofSaltRange.max),
        reroll('Reroll decor', {'decor', 'layout'}, 'furnitureSalt', PartBuilding.furnitureSalt, PartBuilding.furnitureSaltRange.max),
      ]),
      hint('Reroll keeps fixed values. Generate variants on desktop to see the furniture.'),
    ], gap: 5);
  }

  Widget recipeThemes(Recipe recipe) => stack(<Widget>[
    _entries(recipe, 'themes', 'theme', (Recipe recipe, String from, String to) => recipe.renameTheme(from, to), usual: 'theme'),
    rule(),
    settingForm(recipe.doc, const <dynamic>[], names: const <String>['wear']),
  ], gap: 5);

  Widget _seedRow(String name, int seed, void Function(int seed) put, IconData icon, String another, void Function() change) => Row(
    children: <Widget>[
      Expanded(child: inspectorField(name, seed, (dynamic next) => put(next as int))),
      tool(another, change, icon: icon),
    ],
  );

  Widget variationSettings(Recipe recipe) {
    final ui = designer;
    final doc = recipe.doc;
    final int seed = recipe.seed, preview = ui.previewSeed ?? seed;
    void showSeed(int next) => setState(() => ui.previewSeed = next);
    void writeSeed(int next) => mutate((Json d) {
      d['seed'] = next;
      ui.previewSeed = null;
    });
    final Set<String> amounts = recipe.amounts(widget.schemas);
    return stack([
      inspectorField(
        'Variants',
        doc['variants'] ?? ProceduralObject.variants,
        (n) => mutate((d) => d['variants'] = n),
        min: ProceduralObject.variantsRange.min,
        max: ProceduralObject.variantsRange.max,
      ),
      _seedRow('Seed', seed, writeSeed, ArcaneIcon.dices, 'New seed', () => writeSeed(math.Random().nextInt(2147483647))),
      _seedRow('Preview seed', preview, showSeed, ArcaneIcon.plus, 'Next preview seed', () => showSeed(preview + 1)),
      if (ui.previewSeed != null)
        bar([
          tool('Use seed', () => writeSeed(preview)),
          tool('Reset preview', () => setState(() => ui.previewSeed = null)),
        ]),
      _variantTools(recipe),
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
        action('Mutate', () => recipeEdit((Recipe r) => r.vary(widget.schemas, math.Random().nextInt(2147483647), ui.locked)), primary: true),
        tool('Unlock all', ui.locked.isEmpty ? null : () => setState(ui.locked.clear)),
      ]),
      rule(),
      settingForm(
        doc,
        const <dynamic>[],
        without: const <String>{
          'variants', 'seed', 'materials', 'parts', 'params', 'themes', 'wear', 'decorations', 'warps', //
        },
      ),
    ], gap: 7);
  }
}

extension _GeneratorInputs on _Studio {
  List<Widget> _linkedInputs(Recipe host, RecipePart part) {
    final choices = part.shape['place'];
    if (choices is! List || choices.length != 1 || choices.first is! String) return [];
    final file = '${(choices.first as String).split('#').first}.json';
    if (!file.startsWith('procedural/') || !pack.files.containsKey(file)) return [];
    final Recipe generator;
    try {
      generator = Recipe(pack.read(file));
    } catch (_) {
      return [hint('Check the source of $file.')];
    }
    final inputs = part.shape['inputs'] as List? ?? const [];
    return [
      rowItem(
        'Open linked object',
        () => openResource(file, section: 'Design'),
        text: nameOf(file).title,
        leading: ArcaneIcon.link(size: IconSize.sm),
      ),
      if (generator.params.isNotEmpty) ...[
        group('Instance inputs'),
        hint('Set a value here or keep the roll from the linked object.'),
        for (final p in generator.params)
          if (inputs.indexWhere((entry) => entry is Json && entry['name'] == p['name']) case final i)
            if (i < 0)
              tool(
                'Set ${p['name']}',
                () => recipeEdit((r) {
                  final list = r.byKey(part.key).shape.putIfAbsent('inputs', () => <dynamic>[]) as List;
                  list.add(<String, dynamic>{'name': p['name'], 'value': generator.usualParams[p['name']]});
                }),
              )
            else
              Row(
                children: [
                  Expanded(
                    child: settingForm(host.doc, [...part.trail, 'object', 'inputs', i], names: ['value'], owner: '${p['name']}'),
                  ),
                  tool(
                    'Reset ${p['name']}',
                    () => recipeEdit((r) {
                      final shape = r.byKey(part.key).shape;
                      (shape['inputs'] as List).removeAt(i);
                      if (shape['inputs'].isEmpty) shape.remove('inputs');
                    }),
                    icon: ArcaneIcon.x,
                  ),
                ],
              ),
      ],
    ];
  }

  Widget _materialControls(ObjectGraph graph, ObjectNode node) {
    final i = node.index, j = node.ordinal;
    final recipe = graph.recipe;
    final Json m = recipe.materials[i];
    final list = m['rules'] as List? ?? const [];
    final trail = <dynamic>['materials', i];
    void select(String key) {
      _chooseObjectNode(graph.nodes[key]!);
      designer.layout
        ..size = null
        ..fit = true;
    }

    void move(int to) => recipeEdit((r) => designer.stage = ObjectGraph(r).moveRule(node, to));
    if (node.kind == ObjectNodeKind.rule) {
      final current = graph.ruleAt(node);
      final enabled = flagOr(current['enabled'], MaterialRule.enabled);
      return stack([
        bar([
          tool(words(m['role']), () => select('material$i'), icon: ArcaneIcon.chevronLeft),
          heading('${words(m['role'])} · Rule ${j + 1}'),
          tool('Earlier rule', j > 0 ? () => move(j - 1) : null, icon: ArcaneIcon.arrowUp),
          tool('Later rule', j + 1 < list.length ? () => move(j + 1) : null, icon: ArcaneIcon.arrowDown),
          tool(
            'Remove rule',
            () => recipeEdit((r) {
              final material = r.materials[i];
              (material['rules'] as List).removeAt(j);
              if (material['rules'].isEmpty) material.remove('rules');
              designer.stage = 'material$i';
            }),
            icon: ArcaneIcon.trash2,
          ),
        ]),
        tool(enabled ? 'Bypass rule' : 'Enable rule', () => recipeEdit((r) => ObjectGraph(r).ruleAt(node)['enabled'] = !enabled)),
        hint('The first matching rule paints the block. Drag a noise output here to copy its field.'),
        settingForm(recipe.doc, [...trail, 'rules', j], without: {'enabled', if (current['field'] == null) 'threshold'}),
      ]);
    }
    return stack([
      heading('${words(m['role'])} material'),
      settingForm(recipe.doc, trail, without: {'rules', 'role'}),
      rule(),
      bar([
        group('Rules'),
        action(
          'Add rule',
          () => recipeEdit((r) {
            final material = r.materials[i];
            final rules = material.putIfAbsent('rules', () => <dynamic>[]) as List;
            rules.add(<String, dynamic>{'block': material['block'] ?? ProceduralMaterial.block});
            designer.stage = 'rule$i.${rules.length - 1}';
          }),
        ),
      ]),
      if (list.isNotEmpty) hint('Rules run from top to bottom. The first match wins.'),
      for (final (index, entry) in list.indexed)
        if (entry is Json)
          rowItem(
            'Edit rule ${index + 1}',
            () => select('rule$i.$index'),
            text:
                '${index + 1}  ${graph.nodes['rule$i.$index']!.subtitle} · ${entry['palette'] != null ? 'Palette' : entry['block'] ?? ProceduralMaterial.block}',
          ),
    ], gap: 6);
  }
}
