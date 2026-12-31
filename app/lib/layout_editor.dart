part of 'studio.dart';

extension _LayoutEditor on _Studio {
  String layoutAbout(String kind) => Setting(widget.schemas.at('structures', null, <dynamic>['layout', kind])).doc;

  /// A new structure with a layout of [kind] that Iris can plan at once.
  Json layoutStructure(String kind) => <String, dynamic>{
    'layout': <String, dynamic>{kind: _startLayout(kind)},
  };

  Json _startLayout(String kind) {
    // Iris assembles saved objects only.
    final String? object = kind == 'assembly'
        ? index.byType['objects']?.map((String file) => referenceKey('objects', file)).firstOrNull
        : firstBuilding(pack, index.byType['procedural'] ?? const <String>[]) ?? index.firstKey('objects');
    return <String, dynamic>{
      ...startLayout(widget.schemas, kind, (String folder) => folder == 'objects' ? object : index.firstKey(folder)),
      if (kind == 'assembly') ...startAssembly(pack, index.byType[doorType] ?? const <String>[]),
    };
  }

  /// Builds the structure with a layout of [kind].
  void buildStructure(String kind) {
    final Json structure = pack.read(path);
    final List<String> kinds = layoutKinds(widget.schemas);
    final Json layout = <String, dynamic>{if (structure['layout'] case final Json old) ...old}
      ..removeWhere((String key, _) => key != kind && kinds.contains(key));
    layout[kind] ??= _startLayout(kind);
    structure['layout'] = layout;
    change(() => history!.edit(pack.write(path, structure)));
    // The kind of layout decides which list of the tree the structure is in.
    setState(leadToFile);
  }

  /// The kinds of layout, with the one of the structure [doc] marked.
  Widget layoutTabs(Json doc) => bar(<Widget>[
    for (final String kind in layoutKinds(widget.schemas))
      tool(
        words(kind),
        () => buildStructure(kind),
        active: doc['layout'] is Json && doc['layout'][kind] != null,
        tab: true,
        padding: 7,
        tip: layoutAbout(kind),
      ),
  ], gap: 2);

  Widget _routeEditor(Json doc, Json dungeon) {
    const trail = <dynamic>['layout', 'dungeon', 'route'];
    final List<dynamic> entries = dungeon['route'] as List<dynamic>? ?? const [];
    void update(void Function(List<dynamic> route) apply) => mutate((d) {
      final Json owner = d['layout']['dungeon'];
      final List<dynamic> list = owner.putIfAbsent('route', () => <dynamic>[]);
      apply(list);
      if (list.isEmpty) owner.remove('route');
    });

    if (entries.isEmpty) {
      return bar([
        action(
          'Design route',
          () => update(
            (route) => route.addAll(<Json>[
              {'id': 'entrance'},
              {'id': 'guard', 'from': 'entrance'},
              {'id': 'vault', 'from': 'guard', if (dungeon['endChamber'] != null) 'chamber': Schemas.copy(dungeon['endChamber'])},
            ]),
          ),
        ),
      ]);
    }
    final route = DungeonRoute(entries);
    final ids = route.ids, parents = route.parents, depth = route.depth, order = route.order;
    if (!route.valid) {
      return stack([
        hint(
          'Use 2 to ${PackLimits.MAX_DUNGEON_ROOMS} unique room names. The entrance starts the route. Each other room connects to an earlier one.',
        ),
        settingForm(doc, ['layout', 'dungeon'], names: ['route']),
      ]);
    }
    void add(int parent) => namePanel(
      'Add room',
      'Room name',
      Recipe.unusedName(ids, 'room'),
      ids,
      (name) => update((list) {
        // Preserve implicit edges when inserting before the exit.
        final last = list.last as Json;
        last['from'] = ids[parents.last];
        final next = <String, dynamic>{'id': name, 'from': ids[parent]};
        if (parent == ids.length - 1) {
          list.add(next);
        } else {
          list.insert(list.length - 1, next);
        }
      }),
    );
    void changeParent(int i) =>
        pickChoice('Connect room', ids[parents[i]], Choices.values(ids.take(i)), (name) => update((list) => list[i]['from'] = name));
    void rename(int i) => namePanel(
      'Rename room',
      'Room name',
      ids[i],
      ids,
      (name) => update((list) {
        for (final stage in list) {
          if (stage['from'] == ids[i]) stage['from'] = name;
        }
        list[i]['id'] = name;
      }),
    );
    final selected = structureUI.routeIndex.clamp(0, entries.length - 1);
    return stack([
      Row(
        children: [
          Expanded(child: heading('Dungeon route')),
          tool('Random route', () {
            structureUI.graph = false;
            update((list) => list.clear());
          }),
        ],
      ),
      bar([
        tool(structureUI.graph ? 'Show dungeon' : 'Room graph', () => setState(() {
          structureUI.graph = !structureUI.graph;
          structureUI.routeSheet.reset();
        }), active:structureUI.graph),
        tool('Encounters', () => setState(() => structureUI.encounters = !structureUI.encounters),active:structureUI.encounters),
      ]),
      if (structureUI.encounters) _encounterEditor(route,update),
      hint('Every room must fit. Count can add side rooms. Set Loops to zero to keep a single path to each room.'),
      for (final i in order)
        Row(
          spacing: 4,
          children: [
            if (depth[i] > 0) ...[SizedBox(width: math.min(5, depth[i] - 1) * 10.0), ArcaneIcon.cornerDownRight(size: IconSize.xs)],
            Expanded(
              child: rowItem(
                'Select room ${ids[i]}',
                () => setState(() {
                  structureUI.routeIndex = i;
                  structureUI.routeSheet.reset();
                }),
                text: i == 0
                    ? '${ids[i]} · Start'
                    : i == ids.length - 1
                    ? '${ids[i]} · End'
                    : ids[i],
                trailing: i == selected ? ArcaneIcon.check(size: IconSize.sm) : null,
              ),
            ),
            tool('Grow from ${ids[i]}', entries.length < PackLimits.MAX_DUNGEON_ROOMS ? () => add(i) : null, icon: ArcaneIcon.plus),
          ],
        ),
      rule(),
      Row(
        children: [
          Expanded(child: heading(ids[selected])),
          tool('Rename room', () => rename(selected), icon: ArcaneIcon.pencil),
          tool(
            'Remove room',
            entries.length <= 2 || selected == 0 || parents.contains(selected) ? null : () => update((list) => list.removeAt(selected)),
            icon: ArcaneIcon.trash2,
          ),
        ],
      ),
      if (selected > 0)
        rowItem(
          'Connect room',
          () => changeParent(selected),
          text: 'From ${ids[parents[selected]]}',
          trailing: ArcaneIcon.chevronDown(size: IconSize.xs),
        ),
      settingForm(doc, [...trail, selected], names: ['level', 'chamber']),
    ], gap: 5);
  }

  Widget layoutSettings(Json doc) {
    final List<String> kinds = layoutKinds(widget.schemas);
    final Json layout = doc['layout'] as Json;
    return stack(<Widget>[
      if (layout['dungeon'] case final Json dungeon) _routeEditor(doc, dungeon),
      for (final String kind in kinds)
        if (layout[kind] is Json) settingForm(doc, <dynamic>['layout', kind], without: {if (kind == 'dungeon') 'route'}),
      group('Layout'),
      settingForm(doc, <dynamic>['layout'], without: kinds.toSet()),
    ], gap: 6);
  }
}
