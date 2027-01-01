part of 'studio.dart';

/// The parts of a procedural object: the list of them, and what adds, moves and removes one.
extension _RecipeParts on _Studio {
  /// What the schema says about a shape.
  String _aboutPart(String kind) => kind == partGroup
      ? ''
      : widget.schemas.resolve(widget.schemas.at('procedural', null, <dynamic>['parts', 0, kind])).doc;

  void insertPart(RecipePart? parent) {
    PartSlot slot = parent?.slots.first ?? PartSlot.child;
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
    final List<PartSlot> slots = parent?.slots ?? const <PartSlot>[PartSlot.child];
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
    final PartLoad load = partLoad(selected, pack);
    final Map<String, (String, PartPlace)> places = <String, (String, PartPlace)>{
      if (selected.parent != null) 'Root': ('', (parent: null, slot: PartSlot.child, index: null)),
      for (final RecipePart node in recipe.nodes)
        for (final PartSlot slot in node.slots)
          if (node != selected.parent || slot != selected.slot)
            switch (slot) {
              PartSlot.child => node.key,
              PartSlot.option => '${node.key} option',
              PartSlot.copy => '${node.key} ${node.kind == 'hand' ? 'fingertips' : 'limb tips'}',
            }: (node.title, (parent: node.key, slot: slot, index: null)),
    }..removeWhere((String _, (String, PartPlace) place) => recipe.refusal(selected, place.$2, load: load) != null);
    pickChoice(
      'Move part',
      '',
      Choices.of(<Choice>[
        for (final MapEntry<String, (String, PartPlace)> place in places.entries) Choice(place.key, place.value.$1),
      ]),
      (String place) => placePart(selected.key, places[place]!.$2),
    );
  }

  /// Applies a move as one step of the history. What was chosen and folded stays so.
  PartMove? _rearrange(PartMove Function(Recipe recipe) edit) {
    final Pack before = pack;
    PartMove? made;
    recipeEdit((Recipe recipe) => made = edit(recipe));
    final PartMove? move = made;
    if (move == null || identical(before, pack)) return null;
    designer
      ..moves[pack] = (before: WeakReference<Pack>(before), file: path, move: move)
      ..follow(move);
    return move;
  }

  void choosePart(String key) => setState(() {
    designer
      ..picked = null
      ..node = key
      ..digit = -1
      ..section = 'Part';
  });

  /// Says why a part stays where it is, until the next one moves.
  void _refuseMove(String why) => setState(() => message = designer.refused = why);

  /// Moves the part [key] to [place] and shows it there, or says why not. It asks before something is lost.
  void placePart(String key, PartPlace place) {
    final Recipe recipe = Recipe(pack.read(path));
    final RecipePart? part = recipe.nodes.where((RecipePart each) => each.key == key).firstOrNull;
    if (part == null || recipe.stays(part, place)) return;
    if (recipe.refusal(part, place, load: partLoad(part, pack)) case final String why) return _refuseMove(why);
    final Json lost = recipe.lost(part, place);
    if (lost.isEmpty) return _applyMove(key, place);
    final String file = path;
    final Uint8List? source = pack.files[file];
    panel('Move ${part.name}', (double w, double h) => stack(<Widget>[
      label('This discards ${lost.entries.map(_settingText).join(', ')}.', wrap: true),
      bar(<Widget>[
        startControl(action('Move and discard', () {
          closePanel();
          if (path != file || !identical(source, pack.files[file])) return _refuseMove('The object has changed. Move the part again.');
          _applyMove(key, place, discard: true);
        }, primary: true)),
        action('Cancel', closePanel, quiet: true),
      ]),
    ], gap: 10), fits: true);
  }

  /// A setting with its value, if that is a short one.
  static String _settingText(MapEntry<String, dynamic> setting) => switch (setting.value) {
    final Object value when value is num || value is bool || value is String && value.length < 40 => '${words(setting.key)} $value',
    _ => words(setting.key),
  };

  void _applyMove(String key, PartPlace place, {bool discard = false}) {
    final String? next = _rearrange((Recipe recipe) {
      final RecipePart part = recipe.byKey(key);
      return recipe.move(part, place, load: partLoad(part, pack), discard: discard);
    })?.key;
    if (next == null) return;
    if (message == designer.refused) message = '';
    designer
      ..stage = ''
      ..collapsed.removeWhere((String fold) => next.startsWith('$fold.'));
    choosePart(next);
  }

  /// Takes the part [key] out with everything on it. What was chosen stays chosen.
  void removePart(String key) {
    String parent = '';
    final PartMove? move = _rearrange((Recipe recipe) {
      final RecipePart gone = recipe.byKey(key);
      parent = gone.parent?.key ?? '';
      return recipe.remove(gone);
    });
    if (move != null && designer.node.isEmpty) designer.node = parent;
  }

  /// Whether the keys go to the parts of an object.
  bool get _partKeys => tab == 'Resources' && pane == 'Design' && fileType == 'procedural' && path.endsWith('.json') && !comparing;

  /// The Delete key on the Design tab of a procedural object.
  bool removeSelectedPart() {
    if (!_partKeys) return false;
    final Recipe recipe = Recipe(pack.read(path));
    final RecipePart? part = recipe.nodes.where((RecipePart part) => part.key == designer.node).firstOrNull;
    if (part != null && recipe.removable(part)) removePart(part.key);
    return true;
  }

  /// The arrow keys with Ctrl or Command in the list of parts. The graph can have something else chosen.
  bool stepPart(PartStep step) {
    if (!_partKeys || designer.graph) return false;
    final Recipe recipe = Recipe(pack.read(path));
    final RecipePart? part = recipe.nodes.where((RecipePart part) => part.key == designer.node).firstOrNull;
    final PartPlace? place = part == null ? null : recipe.neighbor(part, step);
    if (place != null) placePart(part!.key, place);
    return true;
  }

  bool _bypassed(RecipePart part) => part.file == null && (part.data['enabled'] ?? ProceduralPart.enabled) == false;

  List<ArcaneMenuItem> _partMenu(Recipe recipe, RecipePart part) {
    MenuItemAction shift(String name, PartStep step) {
      final PartPlace? place = recipe.neighbor(part, step);
      return MenuItemAction(label: name, disabled: place == null, onSelect: () => placePart(part.key, place!));
    }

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
      shift('Move up', PartStep.up),
      shift('Move down', PartStep.down),
      MenuItemAction(label: 'Move to', disabled: !removable, onSelect: () => movePart(recipe, part)),
      MenuItemAction(label: 'Save part', onSelect: () => savePart(recipe, part)),
      const MenuItemSeparator(),
      MenuItemAction(label: 'Delete', destructive: true, disabled: !removable, onSelect: () => removePart(part.key)),
    ];
  }

  /// The menu of the chosen [part] and what takes it out, beside the graph.
  List<Widget> _partTools(Recipe recipe, RecipePart part) => <Widget>[
    _MenuTool('Part ${part.key}', ArcaneIcon.ellipsis, items: _partMenu(recipe, part)),
    tool(
      'Delete ${part.key}',
      recipe.removable(part) ? () => removePart(part.key) : null,
      icon: ArcaneIcon.trash2,
      tip: 'Delete part (Delete)',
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
              selected.slots.isEmpty ? null : () => insertPart(selected),
              icon: ArcaneIcon.cornerDownRight,
            ),
          ],
        ),
      ),
      rule(),
      inset(Row(spacing: 2, children: [scope(false), scope(true)]), x: 6, y: 5),
      rule(),
      _PartRows(
        this,
        recipe,
        selected,
        pack.files[path],
        height == null ? null : math.max(1.0, height - 78),
        key: ValueKey<String>('tree-$path'),
      ),
    ], gap: 0);
  }
}
