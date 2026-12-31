part of 'studio.dart';

/// The parts of a procedural object: the list of them, and what adds, moves and removes one.
extension _RecipeParts on _Studio {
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
    PartSlot slot = _slots(parent).first;
    panel(
      'Add part',
      (double w, double h) => scroll(partChoices(parent, slot: slot, choose: (PartSlot next) => setPanel(() => slot = next)), h),
    );
  }

  /// One part of [kind] alone, or null for a kind that shows nothing by itself.
  Pixels? _kindPicture(String kind) {
    final (Atlas, String) key = (widget.atlas, kind);
    if (designer.kinds[key] case final Pixels known) return known;
    final Recipe sample = Recipe(<String, dynamic>{
      'materials': <dynamic>[<String, dynamic>{'role': ProceduralMaterial.role, 'block': ProceduralMaterial.block}],
      'parts': <dynamic>[Recipe.newPart(kind)],
    });
    return designer.kinds[key] = Growth(pack, sample, ProceduralObject.seed, 0).model().render(widget.atlas, pixels: 144);
  }

  /// Everything that [parent] can take, or the object itself without one.
  Widget partChoices(RecipePart? parent, {PartSlot slot = PartSlot.child, void Function(PartSlot slot)? choose}) {
    final List<PartSlot> slots = _slots(parent);
    final String? snippets = widget.schemas
        .forms(widget.schemas.at('procedural', null, <dynamic>['parts', 0]))
        .where((Setting form) => form.snippet)
        .firstOrNull
        ?.resource;
    void add(Object data) => recipeEdit((Recipe recipe) {
      designer
        ..stage = ''
        ..section = 'Part'
        ..node = recipe.append(parent == null ? null : recipe.byKey(parent.key), data, slot: slot)
        ..collapsed.remove(parent?.key);
    });
    void addObject() => pickChoice(
      'Choose object',
      '',
      widget.schemas.values.resource('objects', index),
      (String key) {
        if (targetPath('objects', key) case final String file when file == path || recipeReaches(pack, file, path)) {
          setState(() => message = 'This would put the object inside itself.');
          return;
        }
        add(<String, dynamic>{
          'object': <String, dynamic>{'place': <dynamic>[key]},
        });
      },
    );
    Widget kindButton(String kind, String name, void Function() open) {
      final Widget icon = SizedBox(height: 78, child: Center(child: partIcon(kind)(size: IconSize.lg)));
      return _thumbnail(
        'Add ${kind == partFile ? 'shared setting' : kind}',
        name,
        const <String>{'object', partGroup, partFile}.contains(kind)
            ? icon
            : _Drawn((widget.atlas, kind), designer.kinds[(widget.atlas, kind)], () => _kindPicture(kind), alt: '', height: 78, missing: icon),
        () {
          closePanel();
          open();
        },
        tip: kind == partFile ? null : _aboutPart(kind),
      );
    }

    final List<Widget> kinds = <Widget>[
      for (final String kind in <String>[...shapesByName.keys, partGroup])
        kindButton(kind, partName(kind), kind == 'object' ? addObject : () => add(Recipe.newPart(kind))),
      if (index.byType[snippets]?.isNotEmpty ?? false)
        kindButton(
          partFile,
          'Shared setting',
          () => pickChoice('Choose shared setting', '', widget.schemas.values.resource(snippets!, index, lists: slot == PartSlot.child), add),
        ),
    ];
    return stack(<Widget>[
      if (parent == null && choose == null)
        heading('Add part')
      else if (parent != null)
        Row(
          children: <Widget>[
            Expanded(child: label(parent.title, size: 12, muted: true)),
            if (slots.length > 1)
              for (final PartSlot place in slots)
                tool(switch (place) {
                  PartSlot.child => 'Child',
                  PartSlot.option => 'Option',
                  PartSlot.copy => parent.kind == 'hand' ? 'Fingertips' : 'Limb tips',
                }, () => choose?.call(place), active: slot == place),
          ],
        ),
      LayoutBuilder(
        builder: (_, BoxConstraints bounds) {
          final int across = math.max(3, bounds.maxWidth ~/ 116);
          return stack(<Widget>[
            for (int row = 0; row < kinds.length; row += across)
              Row(spacing: 3, children: <Widget>[
                for (int i = row; i < row + across; i++) i < kinds.length ? kinds[i] : const Expanded(child: SizedBox.shrink()),
              ]),
          ], gap: 3);
        },
      ),
      if (savedParts.isNotEmpty) ...<Widget>[
        group('Saved parts', flush: true),
        for (final String name in savedParts.keys)
          Row(
            children: <Widget>[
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
      if (index.byType['procedural'] case final List<String> others when others.any((String file) => file != path)) ...<Widget>[
        group('Other procedural objects', flush: true),
        bar(<Widget>[
          action('Copy parts from', () {
            selectAsset('Copy parts from', others.where((String file) => file != path), '', (String file) {
              try {
                graftRecipe(parent, pack.read(file));
              } catch (error) {
                setState(() => message = problemText(error));
              }
            });
          }),
        ]),
      ],
    ], gap: 6);
  }

  void graftRecipe(RecipePart? parent, Json template) {
    closePanel();
    recipeEdit((recipe) {
      final target = parent == null ? null : recipe.byKey(parent.key);
      designer.stage = '';
      designer.section = 'Part';
      designer.node = recipe.graft(target, template);
      designer.collapsed.remove(parent?.key);
    });
  }

  void savePart(Recipe recipe, RecipePart selected) {
    String text = '';
    panel('Save part', (double w, double h) {
      final String name = text.trim();
      return stack([
        TextInput(
          label: 'Part name',
          value: text,
          onChanged: (String v) => setState(() => text = v),
        ),
        if (savedParts.containsKey(name)) hint('Choose a new name.'),
        bar([
          action('Save as object', () {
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
      ]);
    }, fits: true);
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

  /// Takes the part [key] out with everything on it. What was chosen stays chosen.
  void removePart(String key) => recipeEdit((Recipe recipe) {
    final RecipePart gone = recipe.byKey(key);
    final RecipePart? chosen = recipe.nodes.where((RecipePart part) => part.key == designer.node).firstOrNull;
    final RecipePart? next = chosen == null || gone.contains(chosen) ? gone.parent : chosen;
    recipe.remove(gone);
    designer.node = next == null
        ? ''
        : Recipe(recipe.doc).nodes
              .where((RecipePart part) => part.file == next.file && identical(part.data, next.data))
              .firstOrNull
              ?.key ??
              '';
  });

  /// The Delete key on the Design tab of a procedural object.
  bool removeSelectedPart() {
    if (tab != 'Resources' || pane != 'Design' || fileType != 'procedural' || !path.endsWith('.json') || comparing) return false;
    final Recipe recipe = Recipe(pack.read(path));
    final RecipePart? part = recipe.nodes.where((RecipePart part) => part.key == designer.node).firstOrNull;
    if (part != null && recipe.removable(part)) removePart(part.key);
    return true;
  }

  bool _bypassed(RecipePart part) => part.file == null && (part.data['enabled'] ?? ProceduralPart.enabled) == false;

  List<ArcaneMenuItem> _partMenu(Recipe recipe, RecipePart part) {
    MenuItemAction shift(String name, int by) => MenuItemAction(
      label: name,
      disabled: !recipe.canShift(part, by),
      onSelect: () => recipeEdit((Recipe next) => designer.node = next.shift(next.byKey(part.key), by)),
    );
    final bool removable = recipe.removable(part), off = _bypassed(part);
    return <ArcaneMenuItem>[
      MenuItemAction(
        label: 'Duplicate',
        disabled: part.isCopy,
        onSelect: () => recipeEdit((Recipe next) => designer.node = next.duplicate(next.byKey(part.key))),
      ),
      if (part.file == null) ...<ArcaneMenuItem>[
        MenuItemAction(
          label: off ? 'Enable' : 'Bypass',
          onSelect: () => recipeEdit((Recipe next) => next.byKey(part.key).data['enabled'] = off),
        ),
        MenuItemAction(
          label: 'Reroll',
          onSelect: () => recipeEdit((Recipe next) => _reroll(next.byKey(part.key).data, ProceduralPart.salt)),
        ),
      ],
      shift('Move up', -1),
      shift('Move down', 1),
      MenuItemAction(label: 'Move to', disabled: !removable, onSelect: () => movePart(recipe, part)),
      MenuItemAction(label: 'Save part', onSelect: () => savePart(recipe, part)),
      const MenuItemSeparator(),
      MenuItemAction(label: 'Delete', destructive: true, disabled: !removable, onSelect: () => removePart(part.key)),
    ];
  }

  /// The menu of [part] and what takes it out.
  List<Widget> _partTools(Recipe recipe, RecipePart part, {required bool chosen, double height = 28, double padding = 6}) => <Widget>[
    _MenuTool('Part ${part.key}', ArcaneIcon.ellipsis, items: _partMenu(recipe, part), height: height, padding: padding),
    tool(
      'Delete ${part.key}',
      recipe.removable(part) ? () => removePart(part.key) : null,
      icon: ArcaneIcon.trash2,
      tip: chosen ? 'Delete part (Delete)' : 'Delete part',
      height: height,
      padding: padding,
    ),
  ];

  /// Shows the parts as a list or as a graph.
  List<Widget> partsTabs() => <Widget>[
    tool(
      'Parts',
      () => setState(() => designer
        ..graph = false
        ..through = null
        ..stage = ''),
      active: !designer.graph,
      tab: true,
    ),
    tool('Graph', () => setState(() => designer.graph = true), active: designer.graph, tab: true),
  ];

  Widget partList(Recipe recipe, RecipePart selected, double? height) {
    final nodes = <RecipePart>[];
    RecipePart? hidden;
    for (final node in recipe.nodes) {
      if (hidden?.contains(node) == true) continue;
      hidden = designer.collapsed.contains(node.key) ? node : null;
      nodes.add(node);
    }
    Widget part(int index) {
      final RecipePart node = nodes[index];
      final bool chosen = node == selected, folded = designer.collapsed.contains(node.key);
      final bool hasChildren = recipe.nodes.any((RecipePart other) => other.parent == node);
      final bool off = recipe.nodes.any((RecipePart other) => _bypassed(other) && other.contains(node));
      return _HoverRow(key: ValueKey<String>(node.key), (bool hover) => Container(
        height: 28,
        color: chosen
            ? paint.selected
            : hover
            ? paint.hover
            : paint.propertyBackground(node.depth, index.isOdd),
        padding: EdgeInsets.only(left: 4 + math.min(72, node.depth * 14).toDouble(), right: 3),
        child: Row(children: <Widget>[
          SizedBox(
            width: 24,
            child: hasChildren
                ? tool(
                    'Toggle ${node.key}',
                    () => setState(() {
                      if (!designer.collapsed.remove(node.key)) designer.collapsed.add(node.key);
                    }),
                    icon: folded ? ArcaneIcon.chevronRight : ArcaneIcon.chevronDown,
                    padding: 3,
                  )
                : null,
          ),
          Expanded(
            child: ArcaneContextMenu(
              trigger: _Press(
                'Select ${node.key}',
                () => setState(() {
                  designer.picked = null;
                  designer.node = node.key;
                  designer.digit = -1;
                  designer.section = 'Part';
                }),
                flat: true,
                fill: true,
                padding: 3,
                tip: '${node.title} · ${node.key}',
                child: Row(spacing: 5, children: <Widget>[
                  partIcon(node.kind)(size: IconSize.xs),
                  Expanded(child: label(node.title, size: 12, bold: chosen, muted: off)),
                ]),
              ),
              items: _partMenu(recipe, node),
            ),
          ),
          if (hover || chosen) ..._partTools(recipe, node, chosen: chosen, height: 22, padding: 3),
        ]),
      ));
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
        padding: const EdgeInsets.symmetric(horizontal: 5),
        child: Row(
          children: [
            ...partsTabs(),
            const Spacer(),
            tool('Add part', () => insertPart(null), icon: ArcaneIcon.plus),
            tool(
              'Add child',
              _slots(selected).isEmpty ? null : () => insertPart(selected),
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
          height: math.max(1, height - 78),
          itemExtent: 28,
          itemCount: nodes.length,
          itemBuilder: (_, i) => part(i),
        ),
    ], gap: 0);
  }
}
