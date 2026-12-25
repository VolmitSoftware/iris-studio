part of 'studio.dart';

extension _ModPanels on _Studio {
  static const double _shown = 6.5;

  /// How high a list with rows of [_entryRow] is in a panel that also has [other] pixels of fields and actions.
  static double _listHeight(int rows, double h, double other) =>
      math.max(_entryRow, math.min(math.min(rows.toDouble(), _shown) * _entryRow, h - other));

  /// The pictures and names of what a panel is about.
  Widget _chosen(List<ModRow> rows, String noun, Widget Function(String id, double size) picture) => Row(spacing: 9, children: <Widget>[
    for (final ModRow row in rows.take(narrow ? 5 : 10)) picture(row.id, _entryPicture),
    Expanded(
      child: rows.length > 1
          ? label(counted(rows.length, noun), bold: true)
          : stack(<Widget>[nameLine(rows.single.title, bold: true), label(rows.single.id, size: 11, muted: true)], gap: 1),
    ),
  ]);

  /// A file that can be chosen.
  Widget _checkRow(String file, String below, {required bool on, required void Function() toggle}) => _Press(
    '${on ? 'Deselect' : 'Select'} ${called(file)}',
    toggle,
    fill: true,
    height: _entryRow - 2,
    padding: 6,
    child: Row(spacing: 9, children: <Widget>[
      (on ? ArcaneIcon.squareCheck : ArcaneIcon.square)(size: IconSize.sm),
      filePicture(file, 32),
      Expanded(child: stack(<Widget>[nameLabel(file), if (below.isNotEmpty) label(below, size: 11, muted: true)], gap: 1)),
    ]),
  );

  Widget _allOrNone(String title, int on, int all, void Function(bool all) choose) => Row(spacing: 4, children: <Widget>[
    Expanded(child: Row(spacing: 6, children: <Widget>[label(title, bold: true), label('$on of $all', size: 11, muted: true)])),
    tool('All', on == all ? null : () => choose(true)),
    tool('None', on == 0 ? null : () => choose(false)),
  ]);

  /// Files to choose from, which leave [other] pixels of the panel for the rest.
  List<Widget> _fileChoice(String title, List<String> files, Set<String> on, String query, void Function(String query) search, double h, double other) {
    final String wanted = query.trim().toLowerCase();
    final List<String> shown = files.where((String file) => called(file).toLowerCase().contains(wanted)).toList();
    return <Widget>[
      _allOrNone(title, on.length, files.length, (bool all) => setPanel(() => all ? on.addAll(files) : on.clear())),
      if (files.length > _shown) searchBox('Search ${title.toLowerCase()}', query, search),
      ListView.builder(
        height: _listHeight(math.max(1, shown.length), h, other),
        itemCount: shown.length,
        itemExtent: _entryRow,
        itemBuilder: (_, int i) => _checkRow(
          shown[i],
          '',
          on: on.contains(shown[i]),
          toggle: () => setPanel(() => on.remove(shown[i]) || on.add(shown[i])),
        ),
      ),
    ];
  }

  static String _blockName(String block) => words(block.split('[').first.split(':').last);

  /// Gives blocks of a mod a share of a block that the pack has.
  void _mixPanel(List<ModRow> rows) {
    final Set<String> own = <String>{for (final ModRow row in rows) row.id};
    final ModPack uses = modPages.use(pack, rows.first.mod);
    final Map<String, int> held = uses.held();
    final List<String> blocks = held.keys.where((String block) => !own.contains(block)).toList()
      ..sort((String a, String b) => held[b]!.compareTo(held[a]!));
    if (blocks.isEmpty) return setState(() => message = 'This pack has no blocks to mix it with.');
    String block = blocks.first;
    List<BlockSpot> spots = uses.holding(block);
    final Set<BlockSpot> off = <BlockSpot>{};
    num share = 10;
    late void Function() show;

    void mix() {
      final List<BlockSpot> chosen = spots.where((BlockSpot spot) => !off.contains(spot)).toList();
      final List<double> shares = evenShares(rows.length, share / 100);
      Pack next = pack;
      for (final (int i, ModRow row) in rows.indexed) {
        next = modPages.on(next, row.mod).mix(row.id, chosen, shares[i]);
      }
      closePanel();
      modPages.select(null);
      change(() => history!.edit(next));
    }

    Widget build(double w, double h) {
      final int on = spots.length - off.length;
      return stack(<Widget>[
        _chosen(rows, 'block', blockIcon),
        choiceField('block', 'Into', _blockName(block), () => pickChoice(
          'Into',
          block,
          Choices.of(<Choice>[for (final String each in blocks) Choice(each, counted(held[each]!, 'place'), null, _blockName(each))]),
          (String next) {
            block = next;
            spots = uses.holding(next);
            off.clear();
            show();
          },
          art: (Choice choice) => blockIcon(choice.key.split('[').first, 34, inlineStates(choice.key)),
          artHeight: 50,
        )),
        inspectorField('Share', share, (dynamic next) => setPanel(() => share = next as num), title: 'Share in percent', decimal: true, min: 0, max: 100, width: 128),
        _allOrNone('Files', on, spots.length, (bool all) => setPanel(() => all ? off.clear() : off.addAll(spots))),
        ListView.builder(
          height: _listHeight(spots.length, h, 210),
          itemCount: spots.length,
          itemExtent: _entryRow,
          itemBuilder: (_, int i) => _checkRow(
            spots[i].file,
            spots[i].objects ? 'Blocks of its objects' : counted(spots[i].palettes, 'palette'),
            on: !off.contains(spots[i]),
            toggle: () => setPanel(() => off.remove(spots[i]) || off.add(spots[i])),
          ),
        ),
        bar(<Widget>[
          action('Mix into ${counted(on, 'file')}', on == 0 || share <= 0 ? null : mix, primary: true),
          action('Cancel', closePanel, quiet: true),
        ]),
      ], gap: 10);
    }

    show = () => panel('Mix in', build, fits: true);
    show();
  }

  /// Adds a biome to regions. In each it takes the land of a biome that is there already.
  void _regionPanel(ProjectMod mod, ModRow row, {void Function()? then}) {
    final Map<(String, String), List<ModBiomeSpot>> found = <(String, String), List<ModBiomeSpot>>{};
    for (final ModBiomeSpot spot in modPages.use(pack, row.mod).spots(row.id)) {
      (found[(spot.region, spot.list)] ??= <ModBiomeSpot>[]).add(spot);
    }
    if (found.isEmpty) return setState(() => message = 'This pack has no region for it.');
    final List<List<ModBiomeSpot>> groups = found.values.toList();
    final Set<int> on = <int>{0};
    final List<int> lands = List<int>.filled(groups.length, 0);
    late void Function() show;

    // The biome comes with its first region and only goes into the others.
    Future<void> add() async {
      final List<ModBiomeSpot> spots = <ModBiomeSpot>[for (final int i in on) groups[i][lands[i]]];
      closePanel();
      if (modPages.use(pack, row.mod).fileOf(ModPart.biome, row.id) == null) {
        if (!await _build(mod, ModPart.biome, row, spots: spots)) return;
      } else {
        change(() => history!.edit(spots.fold(pack, (Pack next, ModBiomeSpot spot) => modPages.on(next, row.mod).addBiome(row.id, spot))));
      }
      then?.call();
    }

    Widget build(double w, double h) => stack(<Widget>[
      ListView.builder(
        height: _listHeight(groups.length, h, 60),
        itemCount: groups.length,
        itemExtent: _entryRow,
        itemBuilder: (_, int i) {
          final ModBiomeSpot spot = groups[i][lands[i]];
          return Row(spacing: 4, children: <Widget>[
            Expanded(
              child: _checkRow(
                spot.region,
                '${words(spot.list)}  ·  Land of ${nameOf(spot.basis).title}',
                on: on.contains(i),
                toggle: () => setPanel(() => on.remove(i) || on.add(i)),
              ),
            ),
            if (groups[i].length > 1)
              tool(
                'Land in ${nameOf(spot.region).title}',
                () => selectAsset('Land in ${nameOf(spot.region).title}', groups[i].map((ModBiomeSpot each) => each.basis), spot.basis, (String basis) {
                  lands[i] = groups[i].indexWhere((ModBiomeSpot each) => each.basis == basis);
                  on.add(i);
                  show();
                }),
                icon: ArcaneIcon.mountain,
              ),
          ]);
        },
      ),
      bar(<Widget>[
        startControl(action('Add to ${counted(on.length, 'region')}', on.isEmpty ? null : add, primary: true)),
        action('Cancel', closePanel, quiet: true),
      ]),
    ], gap: 10);

    show = () => panel('Add ${row.title}', build, fits: true);
    show();
  }

  void _lootPanel(List<ModRow> rows) {
    final List<String> tables = index.names.sorted(PackKind.loot);
    final Set<String> on = <String>{if (tables.length == 1) tables.single};
    String query = '';
    int rarity = IrisLoot.rarity, least = IrisLoot.minAmount, most = IrisLoot.maxAmount;

    void add() {
      Pack next = pack;
      for (final ModRow row in rows) {
        next = modPages.on(next, row.mod).addLoot(
          row.id,
          tables.where(on.contains).toList(),
          rarity: rarity,
          least: math.min(least, most),
          most: math.max(least, most),
        );
      }
      closePanel();
      modPages.select(null);
      change(() => history!.edit(next));
    }

    Widget number(String name, int value, ({num min, num max}) range, void Function(int) write) => Expanded(
      child: inspectorField(
        name,
        value,
        (dynamic next) => setPanel(() => write((next as num).round())),
        inline: false,
        min: range.min,
        max: range.max.isFinite ? range.max : null,
      ),
    );

    panel('Add to loot', (double w, double h) {
      return stack(<Widget>[
        _chosen(rows, 'item', itemIcon),
        if (tables.isEmpty)
          bar(<Widget>[action('New loot table', () => newResource(kind: PackKind.loot), primary: true)])
        else ...<Widget>[
          Row(spacing: 8, children: <Widget>[
            number('Rarity', rarity, IrisLoot.rarityRange, (int next) => rarity = next),
            number('Min', least, IrisLoot.minAmountRange, (int next) => least = next),
            number('Max', most, IrisLoot.maxAmountRange, (int next) => most = next),
          ]),
          ..._fileChoice('Loot tables', tables, on, query, (String text) => setPanel(() => query = text), h, 250),
          bar(<Widget>[
            action('Add to ${counted(on.length, 'table')}', on.isEmpty ? null : add, primary: true),
            action('Cancel', closePanel, quiet: true),
          ]),
        ],
      ], gap: 10);
    }, fits: true);
  }

  /// The biomes for a feature or a structure that has none of its own in this pack.
  void _placesPanel(ProjectMod mod, ModPart part, ModRow row) {
    final ModNeed? need = modPages.use(pack, row.mod).need(part, row.id);
    final List<ModRow> own = <ModRow>[
      for (final ModRow biome in modPages.rows(mod).sections[ModSection.biomes] ?? const <ModRow>[])
        if (need?.biomes.contains(biome.id) ?? false) biome,
    ];
    final List<String> biomes = index.names.byName(<String>[for (final String key in biomesFor(pack, need)) 'biomes/$key.json']);
    final Set<String> on = <String>{};
    String query = '';

    void add() {
      closePanel();
      unawaited(_build(mod, part, row, places: <String>[
        for (final String file in biomes)
          if (on.contains(file)) file.substring('biomes/'.length, file.length - '.json'.length),
      ]));
    }

    panel(row.title, (double w, double h) {
      final double owned = own.isEmpty ? 0 : math.min(own.length, 2.5) * _entryRow + 34;
      return stack(<Widget>[
        if (own.isNotEmpty) ...<Widget>[
          label('Biomes of the ${mod.datapack ? 'datapack' : 'mod'}', bold: true),
          ListView.builder(
            height: owned - 34,
            itemCount: own.length,
            itemExtent: _entryRow,
            itemBuilder: (_, int i) => Row(spacing: 9, children: <Widget>[
              SizedBox(width: _entryPicture, height: _entryPicture, child: Center(child: art('biomes'))),
              Expanded(child: stack(<Widget>[nameLine(own[i].title), label(own[i].id, size: 11, muted: true)], gap: 1)),
              _regionTool(mod, own[i], then: () => _setUse(mod, part, row, ModUse.iris)),
            ]),
          ),
        ],
        ..._fileChoice('Biomes of the pack', biomes, on, query, (String text) => setPanel(() => query = text), h, 150 + owned),
        bar(<Widget>[
          action('Add to ${counted(on.length, 'biome')}', on.isEmpty ? null : add, primary: true),
          action('Cancel', closePanel, quiet: true),
        ]),
      ], gap: 10);
    }, fits: true);
  }

  /// What differs from the original, and the files that Iris uses instead.
  void _builtPanel(ModRow row, Built built, String? main) => panel(row.title, (double w, double h) {
    final List<String> files = <String>[
      ?main,
      for (final String file in built.files)
        if (file != main && pack.files.containsKey(file)) file,
    ];
    return stack(<Widget>[
      if (built.notes.isNotEmpty) ...<Widget>[
        group('Different from the original', flush: true),
        for (final String note in built.notes) label(note, wrap: true),
      ],
      group('Files', flush: true),
      ListView.builder(
        height: _listHeight(files.length, h, 70 + built.notes.length * 40),
        itemCount: files.length,
        itemExtent: _entryRow,
        itemBuilder: (_, int i) => _Press(
          'Open ${called(files[i])}',
          () => openResource(files[i]),
          fill: true,
          height: _entryRow - 2,
          padding: 6,
          child: Row(spacing: 9, children: <Widget>[
            filePicture(files[i], 32),
            Expanded(child: stack(<Widget>[nameLabel(files[i]), label(capital(nameOf(files[i]).kind.noun), size: 11, muted: true)], gap: 1)),
          ]),
        ),
      ),
    ], gap: 6);
  }, fits: true);

  void _removeMod(ProjectMod mod) => run(() async {
    await _meetLand();
    if (mounted && identical(mods.at(mod.key), mod)) _askRemove(mod);
  });

  void _askRemove(ProjectMod mod) {
    final Map<String, List<ModTrace>> traces = <String, List<ModTrace>>{};
    for (final ModContent content in mod.contents) {
      for (final ModTrace trace in modPages.use(pack, content).traces()) {
        (traces[trace.file] ??= <ModTrace>[]).add(trace);
      }
    }
    if (traces.isEmpty) return _removeNow(mod);
    bool goes(String file) => traces[file]!.any((ModTrace trace) => trace.only);
    final List<String> deleted = traces.keys.where(goes).toList();
    final List<String> changed = traces.keys.where((String file) => !goes(file)).toList();
    final List<String> files = <String>[...deleted, ...changed];
    panel('Remove ${mod.name}', (double w, double h) => stack(<Widget>[
      label(<String>[
        if (deleted.isNotEmpty) '${counted(deleted.length, 'file')} deleted',
        if (changed.isNotEmpty) '${counted(changed.length, 'file')} changed',
      ].join('  ·  '), bold: true),
      ListView.builder(
        height: _listHeight(files.length, h, 90),
        itemCount: files.length,
        itemExtent: _entryRow,
        itemBuilder: (_, int i) => inset(
          Row(spacing: 9, children: <Widget>[
            filePicture(files[i], 32),
            Expanded(child: stack(<Widget>[
              nameLabel(files[i]),
              label(<String>{for (final ModTrace trace in traces[files[i]]!) trace.id}.join(', '), size: 11, muted: true),
            ], gap: 1)),
            label(i < deleted.length ? 'Deleted' : 'Changed', size: 12, muted: i >= deleted.length),
          ]),
          x: 6,
          y: 5,
        ),
      ),
      bar(<Widget>[startControl(action('Remove', () => _removeNow(mod), primary: true)), action('Cancel', closePanel, quiet: true)]),
    ], gap: 10), fits: true);
  }

  void _removeNow(ProjectMod mod) {
    if (dialog != null) closePanel();
    final Pack before = pack;
    Pack after = before;
    for (final ModContent content in mod.contents) {
      after = modPages.on(after, content).without();
    }
    // An undo needs a step to bring the mod back, even when the pack stays as it is.
    if (identical(after, before)) after = before.edit(const <String, Uint8List?>{});
    change(() {
      history!.edit(after);
      mods.shelf!.remove(mod, before, after);
    });
    _modsChanged();
  }
}
