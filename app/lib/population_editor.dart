part of 'studio.dart';

extension _PopulationEditor on _Studio {
  List<Widget> rangeErrors(String type, Json doc) => <Widget>[
    for (final (:List<Object> trail, :String text) in populationErrors(type, doc))
      Text(
        <String>[if (trail.length > 1) settingTitle(trail.take(trail.length - 1)), text].join('   '),
        color: type == 'loot' ? TextColor.error : TextColor.warning,
      ),
  ];

  /// The picture of a creature, spawn group, loot table or marker is its table of chances. It is
  /// in the lists that edit it, and what comes from other files is below them.
  Widget populationDesigner(double w, double h, Json doc) {
    final _Fields fields = _Fields(this, doc);
    final (Widget scene, Widget controls) = switch (fileType) {
      'spawners' => spawnerEditor(fields),
      'entities' => entityEditor(fields),
      'markers' => markerEditor(fields),
      _ => lootEditor(fields),
    };
    return splitView(
      w,
      h,
      inset(stack(<Widget>[
        scene,
        if (!index.reachable.contains(path)) hint('Not used'),
      ])),
      controls,
      id: 'population-$path',
      width: 340,
      keepScene: true,
    );
  }

  (Widget, Widget) spawnerEditor(_Fields f) {
    final clock = f.child('timeBlock');
    final Json time = resolveMaterial(pack, f.get('timeBlock')) ?? const <String, dynamic>{};
    final light = f.whole('allowedLightLevels', IrisSpawner.allowedLightLevels);
    final start = clock.get('startHour', IrisTimeBlock.startHour);
    final end = clock.get('endHour', IrisTimeBlock.endHour);
    Widget pool(String key, String title) {
      final rows = f.get(key, []);
      return stack([
        Row(
          children: [
            Expanded(child: group(title)),
            tool(
              'Add $key',
              () => f.addReference(
                key,
                'entities',
                title: 'Choose an entity',
                unique: false,
                wrap: (s) => {
                  'entity': s,
                  'rarity': 1,
                  'minSpawns': 1,
                  'maxSpawns': 1,
                },
              ),
              icon: ArcaneIcon.plus,
            ),
          ],
        ),
        if (rows is List && rows.isEmpty) inset(hint('No entries'), x: 8, y: 0),
        if (rows is List)
          for (final (i, value) in rows.indexed)
            if (value is Json)
              spawnRow(f, key, i)
            else
              rowItem('$value', () => f.open(key), trailing: switch (snippetEntries(pack, 'snippet/entity-spawn', value)) {
                [final Json entry] => label('1/${_rarityOf(entry)}', muted: true, size: 12),
                _ => null,
              }),
      ], gap: 4);
    }

    return (
      stack([
        Row(children: <Widget>[Expanded(child: group('Active hours')), saveRules(f.doc)]),
        inset(
          hourStrip(
            numberOr(time['startHour'], IrisTimeBlock.startHour),
            numberOr(time['endHour'], IrisTimeBlock.endHour),
          ),
          x: 8,
          y: 0,
        ),
        if (f.get('timeBlock') is String)
          rowItem('Linked time window', () => f.open('timeBlock')),
        pool('spawns', 'Ongoing spawns'),
        pool('initialSpawns', 'Initial population'),
        ...rangeErrors('spawners', f.doc),
        bar(<Widget>[action('Assign spawn group', _assignSpawns)]),
      ]),
      stack([
        heading('Placement'),
        f.options('group', IrisSpawner.group),
        f.number('maxEntitiesPerChunk', IrisSpawner.maxEntitiesPerChunk, title: 'Chunk limit'),
        f.options('weather', IrisSpawner.weather),
        group('Ongoing spawns'),
        if (f.get('timeBlock') is! String) ...[
          bar([
            for (final (name, a, b) in [
              ('Day', 6, 18),
              ('Night', 18, 6),
              ('Any time', 0, 0),
            ])
              tool(
                name,
                () => clock.update((d) {
                  d['startHour'] = a;
                  d['endHour'] = b;
                }),
                active: start == a && end == b,
              ),
          ]),
          clock.number('startHour', IrisTimeBlock.startHour, min: -1, max: 24),
          clock.number('endHour', IrisTimeBlock.endHour, min: -1, max: 24),
        ],
        if (f.get('allowedLightLevels') is String)
          rowItem('Linked light range', () => f.open('allowedLightLevels'))
        else ...[
          for (final (String key, num partial) in const [
            ('min', IrisRange.min),
            ('max', IrisRange.max),
          ])
            inspectorField(
              'Light $key',
              light.get(
                key,
                light.object == null
                    ? IrisSpawner.allowedLightLevels[key]
                    : partial,
              ),
              (v) => light.set(key, v),
              min: 0,
              max: 15,
            ),
        ],
        for (final key in ['maximumRate', 'maximumRatePerChunk'])
          if (f.get(key) != null)
            rowItem(words(key), () => f.open(key))
          else
            action(
              'Add ${words(key).toLowerCase()}',
              () => f.set(key, {
                'amount': 1,
                'per': {'seconds': 30},
              }),
            ),
      ]),
    );
  }

  Widget spawnRow(_Fields root, String key, int i) {
    final f = root.child(key).child(i, prefix: '$key ${i + 1}');
    return stack([
      Row(
        children: [
          Expanded(
            child: f.reference(
              'entity',
              'entities',
              title: 'Entity ${i + 1}',
              optional: false,
            ),
          ),
          tool(
            'Remove $key ${i + 1}',
            () => root.removeAt(key, i),
            icon: ArcaneIcon.x,
          ),
        ],
      ),
      bar([
        for (final (String field, int value, String title) in const [
          ('minSpawns', IrisEntitySpawn.minSpawns, 'Min'),
          ('maxSpawns', IrisEntitySpawn.maxSpawns, 'Max'),
          ('rarity', IrisEntitySpawn.rarity, '1 in'),
        ])
          SizedBox(
            width: 150,
            child: f.number(field, value, title: title, width: 46),
          ),
      ]),
    ], gap: 3);
  }

  static num _rarityOf(Json entry) => math.max(1, numberOr(entry['rarity'], IrisEntitySpawn.rarity));

  /// Puts the open spawn group into a dimension, region or biome.
  void _assignSpawns() => selectAsset('Spawn in', landFiles, '', (String file) {
    try {
      final Pack next = pack.attach(file, path);
      change(() => history!.edit(next));
    } catch (e) {
      setState(() => message = problemText(e));
    }
  });

  (Widget, Widget) entityEditor(_Fields f) {
    Widget gear(String key) {
      final slot = f.child(key, prefix: key);
      final exists = f.get(key) != null;
      if (f.get(key) is String) {
        return rowItem('$key   ·   ${f.get(key)}', () => f.open(key), leading: _sharedItems(f.get(key)));
      }
      return stack([
        Row(
          children: [
            Expanded(
              child: itemPicker(
                words(key),
                '${slot.get('type', IrisLoot.type)}',
                (s) => slot.set('type', s),
                art: slot.object is Json ? itemPicture(lootFace(slot.object as Json), 22) : null,
              ),
            ),
            if (exists)
              tool('Clear $key', () => f.set(key, null), icon: ArcaneIcon.x),
          ],
        ),
        if (exists)
          bar([
            SizedBox(
              width: 196,
              child: slot.number('rarity', IrisLoot.rarity, title: '1 in', width: 42),
            ),
            action('Edit ${words(key)}', () => f.open(key)),
          ]),
      ], gap: 2);
    }

    return (
      stack([
        Row(children: <Widget>[Expanded(child: group('Equipment')), saveRules(f.doc)]),
        for (final slot in [
          'helmet',
          'chestplate',
          'leggings',
          'boots',
          'mainHand',
          'offHand',
        ])
          gear(slot),
        rule(),
        if (f.get('loot') is String)
          rowItem('Linked loot', () => f.open('loot'))
        else
          f
              .child('loot')
              .references(
                'tables',
                'loot',
                title: 'Drop tables',
                single: 'loot table',
              ),
        ...linkedRules('loot', resolveMaterial(pack, f.get('loot'))?['tables']),
      ]),
      stack([
        heading('Creature'),
        f.options('type', 'Choose entity'),
        f.options('surface', IrisEntity.surface),
        f.text('customName', title: 'Name tag'),
        f.toggle('customNameVisible', IrisEntity.customNameVisible),
        group('Behavior'),
        for (final (String key, bool value) in const [
          ('ai', IrisEntity.ai),
          ('aware', IrisEntity.aware),
          ('gravity', IrisEntity.gravity),
          ('removable', IrisEntity.removable),
          ('glowing', IrisEntity.glowing),
          ('baby', IrisEntity.baby),
          ('silent', IrisEntity.silent),
          ('pickupItems', IrisEntity.pickupItems),
          ('invulnerable', IrisEntity.invulnerable),
          ('keepEntity', IrisEntity.keepEntity),
        ])
          f.toggle(key, value),
      ]),
    );
  }

}
