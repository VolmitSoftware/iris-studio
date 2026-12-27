part of 'studio.dart';

extension _PopulationEditor on _Studio {
  List<Widget> rangeErrors(String type, Json doc) => <Widget>[
    for (final (:List<Object> trail, :String text) in populationErrors(type, doc))
      Text(
        <String>[if (trail.length > 1) settingTitle(trail.take(trail.length - 1)), text].join('   '),
        color: type == 'loot' ? TextColor.error : TextColor.warning,
      ),
  ];

  void newPopulation({String? owner}) {
    final plan = Population(owner ?? pack.dimension);
    String title = '';
    PopulationPreset? selected = PopulationPreset.pasture;
    final owners = [
      for (final kind in ['dimensions', 'regions', 'biomes'])
        ...index.targets(kind),
    ];
    void show() => panel('Create spawn group', (w, h) {
      if (title.trim().isNotEmpty) {
        plan.key = freeKey('spawners', title, (String key) => (plan..key = key).documents.keys.any(pack.files.containsKey));
      }
      final issue = title.trim().isEmpty ? '' : plan.error(pack);
      Widget option(
        String title,
        String current,
        Choices choices,
        void Function(String) edit, {
        Widget? art,
      }) => choiceRow(title, current, choices, (s) {
        edit(s);
        show();
      }, title: title, art: art);
      return scroll(
        stack([
          bar([
            for (final p in PopulationPreset.values)
              tool(
                p.title,
                () => setState(() {
                  selected = p;
                  plan.preset(p);
                }),
                active: selected == p,
              ),
          ]),
          TextInput(
            label: 'Name',
            value: title,
            onChanged: (s) => setState(() => title = s),
          ),
          TextInput(
            label: 'Name tag',
            value: plan.name,
            onChanged: (s) => setState(() => plan.name = s),
          ),
          option(
            'Creature',
            plan.entity,
            choicesOf('entities', <dynamic>['type']),
            (s) {
              plan.entity = s;
              selected = null;
            },
          ),
          option(
            'Position',
            plan.group,
            choicesOf('spawners', <dynamic>['group']),
            (s) {
              plan.group = s;
              selected = null;
            },
          ),
          option(
            'Surface',
            plan.surface,
            choicesOf('entities', <dynamic>['surface']),
            (s) {
              plan.surface = s;
              selected = null;
            },
          ),
          if (!plan.marker)
            fileRow('Spawn in', plan.owner, owners, (s) {
              plan.owner = s;
              show();
            }),
          bar([
            _switch(
              label: 'Initial population',
              value: plan.initial,
              onChanged: (v) => setState(() => plan.initial = v),
            ),
            _switch(
              label: 'Use object marker',
              value: plan.marker,
              onChanged: (v) => setState(() => plan.marker = v),
            ),
            _switch(
              label: 'Replace vanilla drops',
              value: plan.replaceDrops,
              onChanged: (v) => setState(() => plan.replaceDrops = v),
            ),
          ]),
          if (plan.replaceDrops)
            option(
              'Drop item',
              plan.item,
              choicesOf('loot', <dynamic>['loot', 0, 'type']),
              (s) => plan.item = s,
              art: itemIcon(plan.item, 22),
            ),
          if (!plan.initial) hourStrip(plan.start, plan.end),
          hint(
            'Up to ${plan.amount} per group   ·   ${counted(plan.documents.length, 'new file')}',
          ),
          if (issue != null && issue.isNotEmpty)
            Text(issue, color: TextColor.error),
          bar([
            action(
              'Create linked resources',
              issue == null
                  ? () {
                      try {
                        final next = plan.build(pack);
                        closePanel();
                        change(() => history!.edit(next));
                        openResource(
                          '${plan.marker ? "markers" : "spawners"}/${plan.key}.json',
                          section: 'Design',
                        );
                      } catch (e) {
                        setState(() => message = problemText(e));
                      }
                    }
                  : null,
              primary: true,
            ),
            action('Cancel', closePanel),
          ]),
        ], gap: 6),
        h,
        id: 'new-population',
      );
    });
    show();
  }

  Widget hourStrip(num start, num end) => stack([
    label(
      start == end
          ? (start == -1 ? 'Never active' : 'All day')
          : 'Active from $start to $end${start > end ? " across midnight" : ""}',
      bold: true,
    ),
    Row(
      spacing: 2,
      children: [
        for (int i = 0; i < 24; i++)
          Expanded(
            child: Tooltip(
              message: '$i:00',
              child: Container(
                height: 18,
                color: activeHour(start, end, i) ? paint.link : paint.border,
              ),
            ),
          ),
      ],
    ),
    Row(
      children: [
        for (final hour in ['00', '06', '12', '18'])
          Expanded(child: label(hour, mono: true, size: 11, muted: true)),
      ],
    ),
  ], gap: 3);

  Widget ruleTable(RuleTable table, double height) => scroll(
    stack([
      if (table.hours case (:final num start, :final num end))
        Padding(padding: const EdgeInsets.fromLTRB(8, 0, 8, 6), child: hourStrip(start, end)),
      for (final RuleRow row in table.rows) _ruleRow(row),
    ], gap: 0),
    height,
    padding: 8,
  );

  Widget _ruleRow(RuleRow row) => Container(
    height: 32,
    padding: const EdgeInsets.symmetric(horizontal: 8),
    child: stack([
      SizedBox(
        height: 28,
        child: Row(
          spacing: 12,
          children: <Widget>[
            if (row.item case final ItemFace item) itemPicture(item, 24),
            Expanded(child: label(row.name)),
            label(row.value, muted: true, size: 12),
          ],
        ),
      ),
      if (row.share case final double share)
        SizedBox(
          height: 2,
          child: LayoutBuilder(
            builder: (BuildContext _, BoxConstraints bounds) => Row(
              children: <Widget>[
                Container(width: math.max(1, bounds.maxWidth * math.min(1, share)), height: 2, color: paint.link),
              ],
            ),
          ),
        ),
    ], gap: 0),
  );

  Widget populationDesigner(double w, double h, Json doc) {
    final fields = _Fields(this, doc);
    final incoming = index.usedBy[path] ?? [];
    final outgoing = index.uses[path] ?? [];
    final (scene, controls) = switch (fileType) {
      'spawners' => spawnerEditor(fields),
      'entities' => entityEditor(fields),
      'markers' => markerEditor(fields),
      _ => lootEditor(fields),
    };
    return splitView(
      w,
      h,
      inset(
        stack([
          bar([
            heading(nameOf(path).title),
            action('Create spawn group', () => newPopulation()),
            action('New resource', () => newResource()),
          ]),
          scene,
          rule(),
          for (final (title, files) in [
            ('Used by', incoming.map((e) => e.from).toSet()),
            ('Uses', outgoing.map((e) => e.to).toSet()),
          ]) ...[
            if (files.isNotEmpty) group(title),
            for (final file in files)
              rowItem(
                'Open ${called(file)}',
                pack.files.containsKey(file)
                    ? () => openResource(file, section: 'Design')
                    : null,
                text: called(file),
                leading: fileIcon(file),
                trailing: pack.files.containsKey(file)
                    ? ArcaneIcon.chevronRight(size: IconSize.sm)
                    : hint('Missing'),
              ),
          ],
          if (!index.reachable.contains(path))
            hint('Not used'),
          if (fileType == 'spawners')
            bar([
              action(
                'Assign spawner',
                () => selectAsset(
                  'Place spawner',
                  [
                    for (final type in ['dimensions', 'regions', 'biomes'])
                      ...index.targets(type),
                  ],
                  '',
                  (s) {
                    try {
                      final next = pack.attach(s, path);
                      change(() => history!.edit(next));
                    } catch (e) {
                      setState(() => message = problemText(e));
                    }
                  },
                ),
              ),
            ]),
        ]),
      ),
      controls,
      id: 'population-$path',
      width: 340,
    );
  }

  (Widget, Widget) spawnerEditor(_Fields f) {
    final clock = f.child('timeBlock');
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
        if (rows is List && rows.isEmpty) hint('No entries'),
        if (rows is List)
          for (final (i, value) in rows.indexed)
            if (value is Json)
              spawnRow(f, key, i)
            else
              rowItem('$value', () => f.open(key)),
      ], gap: 4);
    }

    return (
      stack([
        if (f.get('timeBlock') is String)
          rowItem('Linked time window', () => f.open('timeBlock'))
        else if (start is num && end is num)
          hourStrip(start, end),
        pool('spawns', 'Ongoing spawns'),
        pool('initialSpawns', 'Initial population'),
        ...rangeErrors('spawners', f.doc),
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
          ('rarity', IrisEntitySpawn.rarity, 'Rarity'),
        ])
          SizedBox(
            width: 150,
            child: f.number(field, value, title: title, width: 46),
          ),
      ]),
    ], gap: 3);
  }

  Widget itemPicker(
    String title,
    String current,
    void Function(String) update, {
    Widget? art,
  }) => choiceRow(
    title,
    current,
    choicesOf('loot', <dynamic>['loot', 0, 'type']),
    update,
    title: title,
    placeholder: 'Empty',
    art: art,
  );

  /// The items of an entry that is in a file of its own.
  Widget? _sharedItems(Object? entry) => switch (snippetEntries(pack, 'snippet/loot', entry)) {
    [] => null,
    final List<Json> items => Row(mainAxisSize: MainAxisSize.min, spacing: 2, children: <Widget>[
      for (final Json item in items.take(4)) itemPicture(lootFace(item), 24),
    ]),
  };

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
        group('Equipment'),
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

  (Widget, Widget) lootEditor(_Fields f) {
    final rows = f.get('loot', []);
    Widget item(int i, String? share) {
      final row = f.child('loot').child(i, prefix: 'Drop ${i + 1}');
      final id = row.get('type', IrisLoot.type);
      return stack([
        Row(
          children: [
            itemPicture(lootFace(row.object as Json), 34),
            Expanded(
              child: itemPicker('Item ${i + 1}', id, (s) => row.set('type', s)),
            ),
            tool('Edit drop ${i + 1}', row.open, icon: ArcaneIcon.pencil),
            tool(
              'Remove drop ${i + 1}',
              () => f.removeAt('loot', i),
              icon: ArcaneIcon.x,
            ),
          ],
        ),
        bar([
          for (final (String key, int value, String title) in const [
            ('minAmount', IrisLoot.minAmount, 'Min'),
            ('maxAmount', IrisLoot.maxAmount, 'Max'),
            ('rarity', IrisLoot.rarity, '1 in'),
          ])
            SizedBox(
              width: 150,
              child: row.number(key, value, title: title, width: 42),
            ),
          if (share != null) label(share, muted: true, size: 12),
        ]),
        rule(),
      ], gap: 4);
    }

    return (
      withChest(pack, f.file, (Widget? chest, LootShares? shares) => stack([
        ?chest,
        bar([
          action(
            'Add item',
            () => pickChoice(
              'Choose a drop',
              '',
              choicesOf('loot', <dynamic>['loot', 0, 'type']),
              (s) => f.append('loot', {
                'type': s,
                'rarity': 1,
                'minAmount': 1,
                'maxAmount': 1,
              }),
            ),
            primary: true,
          ),
          action(
            'Add supplies',
            () => f.update((d) {
              final list = d.putIfAbsent('loot', () => <dynamic>[]);
              for (final id in ['bread', 'torch', 'iron_ingot']) {
                list.add({
                  'type': 'minecraft:$id',
                  'rarity': 1,
                  'minAmount': 1,
                  'maxAmount': 4,
                });
              }
            }),
          ),
        ]),
        if (rows is List)
          for (final (i, row) in rows.indexed)
            if (row is Json)
              item(i, shares?.ofRow(i))
            else
              rowItem('$row', () => f.open('loot'), leading: _sharedItems(row), trailing: switch (shares?.ofRow(i)) {
                final String share => label(share, muted: true, size: 12),
                null => null,
              }),
        ...rangeErrors('loot', f.doc),
      ])),
      stack([
        heading('Table rolls'),
        f.text('name'),
        f.number('rarity', IrisLootTable.rarity, title: 'Table rarity'),
        f.number('minPicked', IrisLootTable.minPicked, title: 'Minimum picks'),
        f.number('maxPicked', IrisLootTable.maxPicked, title: 'Maximum picks'),
        f.number('maxTries', IrisLootTable.maxTries, title: 'Attempts'),
        f.toggle('rerollable', IrisLootTable.rerollable),
      ]),
    );
  }

  (Widget, Widget) markerEditor(_Fields f) {
    void bind() {
      final entries = <String, ({String owner, int i})>{};
      final List<Choice> choices = <Choice>[];
      for (final type in ['biomes', 'regions']) {
        for (final path in index.targets(type)) {
          try {
            final objects = pack.read(path)['objects'];
            if (objects is List) {
              for (final (i, value) in objects.indexed) {
                if (value is Json) {
                  entries['$path $i'] = (owner: path, i: i);
                  choices.add(Choice('$path $i', describe(path, <dynamic>['objects', i, 'place'], value['place']), path, '${called(path)}   #${i + 1}'));
                }
              }
            }
          } on FormatException {
            continue;
          }
        }
      }
      if (entries.isEmpty) {
        setState(
          () => message = 'Add an object placement to a biome or region first.',
        );
        return;
      }
      final marker = loadKey(path);
      pickChoice(
        'Object placement',
        '',
        Choices.of(choices),
        (s) {
          final dest = entries[s]!;
          final placement = pack.read(dest.owner)['objects'][dest.i];
          final models = placement['place'];
          final materials = <String, int>{};
          final previews = <String, Uint8List>{};
          if (models is List) {
            for (final model in models.whereType<String>()) {
              final file = targetPath('objects', model);
              if (file == null || !file.endsWith('.iob')) continue;
              final bytes = pack.files[file];
              if (bytes == null) continue;
              try {
                for (final entry
                    in objectUI.fixed(bytes).model.materials.entries) {
                  final id = entry.key.split('[').first;
                  if (!isAir(id)) {
                    materials[id] = (materials[id] ?? 0) + entry.value;
                  }
                }
                if (previews.length < 4) previews[file] = bytes;
              } on FormatException {
                continue;
              }
            }
          }
          void tag(Json block) {
            try {
              final next = pack.tagPlacement(dest.owner, dest.i, marker, block);
              closePanel();
              change(() => history!.edit(next));
            } catch (e) {
              setState(() => message = problemText(e));
            }
          }

          if (materials.isEmpty) {
            pickMaterialBlock(null, tag);
            return;
          }
          final rows = materials.entries.toList()
            ..sort((a, b) => b.value.compareTo(a.value));
          panel(
            'Blocks in this placement',
            (w, h) => scroll(
              stack([
                label('${called(dest.owner)}   #${dest.i + 1}', wrap: true, bold: true),
                bar([
                  for (final e in previews.entries)
                    objectThumb(e.value, e.key, width: 110, height: 110),
                ]),
                ListView.builder(
                  itemCount: rows.length,
                  itemExtent: 42,
                  height: math.min(294, 42.0 * rows.length),
                  itemBuilder: (_, i) {
                    final e = rows[i];
                    return rowItem(
                      'Mark ${e.key}',
                      () => tag({'block': e.key}),
                      text: e.key,
                      leading: blockIcon(e.key, 38),
                      height: 40,
                      trailing: hint('${e.value}'),
                    );
                  },
                ),
                bar([
                  action(
                    'Browse other blocks',
                    () => pickMaterialBlock(null, tag),
                  ),
                  action('Cancel', closePanel),
                ]),
              ]),
              h,
            ),
          );
        },
      );
    }

    return (
      stack([
        f.references('spawners', 'spawners', single: 'spawner'),
        bar([action('Tag placement block', bind, primary: true)]),
      ]),
      stack([
        heading('Marker'),
        f.toggle('emptyAbove', IrisMarker.emptyAbove),
        f.toggle('removeOnChange', IrisMarker.removeOnChange),
        f.number('exhaustionChance', IrisMarker.exhaustionChance, min: 0, max: 1),
      ]),
    );
  }
}
