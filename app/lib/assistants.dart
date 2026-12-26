part of 'studio.dart';

extension _Assistants on _Studio {
  Widget assistant(String type) {
    final bool named = newName.trim().isNotEmpty, elsewhere = type == 'regions' && hasLand(pack, path);
    void insert(Pack Function() build, String destination) {
      try {
        final Pack next = build();
        change(() => history!.edit(next));
        newName = '';
        openResource(destination);
      } catch (e) {
        setState(() => message = problemText(e));
      }
    }

    void biome(Foundation style) {
      final String key = freeKey('biomes', newName, (String key) => pack.files.containsKey('generators/terrain/$key.json'));
      final String file = 'biomes/$key.json';
      insert(() {
        final Pack next = pack.insertBiome(path, key, style);
        return next.write(file, <String, dynamic>{...next.read(file), 'name': newName.trim()});
      }, file);
    }

    void tree({required bool pine}) {
      final String key = freeKey('procedural', newName, (_) => false, tree: true);
      insert(() => pack.insertTree(path, key, pine: pine), 'procedural/trees/$key.json');
    }

    final String query = placementQuery.trim().toLowerCase();
    final List<String> destinations = <String>[
      for (final String type in <String>[
        if (!elsewhere) 'caves',
        'spawners', 'structures', //
        if (type != 'dimensions') ...<String>['objects', 'procedural'],
      ])
        for (final String file in index.byType[type] ?? const <String>[])
          if (called(file).toLowerCase().contains(query) || file.contains(query)) file,
    ];
    return stack(<Widget>[
      bar(<Widget>[
        tool('Create spawn group', () => newPopulation(owner: path)),
      ]),
      if (type == 'regions' && !elsewhere || type == 'biomes') ...<Widget>[
        heading(type == 'regions' ? 'Create a land biome' : 'Grow a tree'),
        _FieldFrame(TextInput(
          name: type == 'regions' ? 'Biome name' : 'Tree name',
          placeholder: 'Name',
          size: ComponentSize.sm,
          borderless: true,
          value: newName,
          onChanged: (String text) => setState(() => newName = text),
        )),
        if (type == 'regions')
          bar(<Widget>[
            for (final Foundation style in Foundation.values) action(style.title, named ? () => biome(style) : null),
          ])
        else
          bar(<Widget>[
            for (final bool pine in <bool>[false, true])
              action(pine ? 'Tall spruce' : 'Branching oak', named ? () => tree(pine: pine) : null),
          ]),
      ],
      if (destinations.isNotEmpty || query.isNotEmpty) ...<Widget>[
        heading('Add a placement'),
        searchBox(elsewhere ? 'Search models and spawners' : 'Search models, caves and spawners', placementQuery, (String text) => setState(() => placementQuery = text)),
        if (destinations.isEmpty) hint('No matches'),
        stack(<Widget>[
          for (final String file in destinations.take(8))
            rowItem(
              'Place ${called(file)}',
              () => insert(() => pack.attach(path, file), path),
              text: nameOf(file).full,
              leading: fileIcon(file),
              tip: called(file),
              trailing: ArcaneIcon.plus(size: IconSize.xs),
            ),
        ], gap: 0),
      ],
    ]);
  }
}
