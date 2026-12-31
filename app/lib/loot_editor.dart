part of 'studio.dart';

extension _LootEditor on _Studio {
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
        if (!previewDetached) ?chest,
        Row(children: <Widget>[
          Expanded(
            child: bar([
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
          ),
          saveRules(f.doc),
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
}
