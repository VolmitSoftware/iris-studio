part of 'studio.dart';

typedef _BuildId = (String mod, ModPart part, String key);

/// What the pages of mods keep between frames.
class _ModPages {
  final Expando<ModRows> _rows = Expando<ModRows>();
  final Map<ModContent, ModPack> _uses = <ModContent, ModPack>{};
  final ListTop top = ListTop();
  Pack? _pack;

  /// Null until the first page asks for it.
  VanillaLand? land;

  /// The builds that nobody took back, one after the other.
  final Map<_BuildId, Object> building = <_BuildId, Object>{};
  Future<void> _last = Future<void>.value();

  /// The list whose rows can be chosen, and those that are.
  (String mod, ModSection section)? selecting;
  final Set<String> selected = <String>{};

  ModRows rows(ProjectMod mod) => _rows[mod] ??= ModRows(mod.contents);

  /// What [pack] takes from [mod].
  ModPack use(Pack pack, ModContent mod) {
    if (!identical(pack, _pack)) {
      _uses.clear();
      _pack = pack;
    }
    return _uses[mod] ??= on(pack, mod);
  }

  ModPack on(Pack pack, ModContent mod) => ModPack(pack, mod, vanilla: land);

  void select((String, ModSection)? list) {
    selecting = list;
    selected.clear();
  }

  Future<T> next<T>(Future<T> Function() job) {
    final Future<T> result = _last.then((_) => job());
    _last = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }
}

extension _ModPageView on _Studio {
  static const double _toolRow = 40;

  _ModPages get modPages => mods.pages ??= _ModPages();

  /// What a pack takes from a mod is only clear next to the land of the game.
  Future<void> _meetLand() async {
    final _ModPages pages = modPages;
    if (pages.land != null) return;
    final VanillaLand land = await host.vanillaLand();
    if (mounted) setState(() => pages.land = land);
  }

  Widget _modPage(String key, double w, double h) {
    if (modPages.land == null) {
      unawaited(_meetLand());
      return _RegionLoader('Loading ${nameOf(path).title}…', h);
    }
    final ProjectMod mod = mods.at(key)!;
    final ModRows rows = modPages.rows(mod);
    final ModSection? section = rows.section(pane);
    if (modPages.selecting case final (String, ModSection) list? when list != (key, section)) modPages.select(null);
    return stack(<Widget>[
      _modHeader(mod, w),
      rule(),
      if (section == null)
        inset(hint(mod.contents.any((ModContent each) => each.entities.isNotEmpty) ? 'Creatures only' : 'Terrain only'))
      else ...<Widget>[
        Container(
          height: 32,
          width: w,
          color: paint.panel,
          child: tabLine(<Widget>[for (final ModSection each in rows.sections.keys) _modTabOf(each, rows.sections[each]!.length, each == section)]),
        ),
        _modTools(mod, section, rows, w),
        rule(),
        _modRows(mod, section, rows.search(section, filter), w, h - _editorRow - 32 - _toolRow - 1),
      ],
    ], gap: 0);
  }

  Widget _modHeader(ProjectMod mod, double w) => Container(
    height: _editorHeader,
    color: paint.panel,
    padding: const EdgeInsets.symmetric(horizontal: 6),
    child: Row(spacing: 6, children: <Widget>[
      tool('Back', up, icon: ArcaneIcon.arrowLeft),
      art('mod'),
      Flexible(child: nameLine(mod.name, bold: true)),
      Expanded(child: label(_ModList._below(mod), size: 12, muted: true)),
      if (mod.stored != null) ...<Widget>[
        tool('Update ${mod.name} from a file', busy ? null : () => _updateMod(mod), icon: ArcaneIcon.refreshCw, tip: 'Update from a file'),
        tool('Remove ${mod.name}', () => _removeMod(mod), icon: ArcaneIcon.trash2, tip: 'Remove'),
      ],
    ]),
  );

  Widget _modTabOf(ModSection section, int count, bool active) => _Press(
    section.title,
    () => setState(() {
      pane = section.title;
      filter = '';
    }),
    active: active,
    tab: true,
    height: 32,
    padding: 8,
    child: Row(mainAxisSize: MainAxisSize.min, spacing: 5, children: <Widget>[
      label(section.title, bold: active),
      label('$count', size: 11, muted: true),
    ]),
  );

  Widget _modTools(ProjectMod mod, ModSection section, ModRows rows, double w) {
    final bool selecting = modPages.selecting != null;
    final Set<String> selected = modPages.selected;
    final String verb = section == ModSection.blocks ? 'Mix in' : 'Add to loot';
    return Container(
      height: _toolRow,
      color: paint.panel,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Row(spacing: 4, children: <Widget>[
        Expanded(
          child: searchBox(
            'Search ${section.title.toLowerCase()}',
            filter,
            (String text) => setState(() => filter = text),
          ),
        ),
        if (section.selects)
          if (!selecting)
            tool('Select', () => setState(() => modPages.select((mod.key, section))))
          else ...<Widget>[
            _Press(
              verb,
              selected.isEmpty ? null : () => _useSelected(section, rows),
              primary: true,
              child: selected.isEmpty ? null : label('$verb  ·  ${selected.length}', bold: true, color: Color(paint.palette.onAccent)),
            ),
            tool('Cancel selection', () => setState(() => modPages.select(null)), icon: ArcaneIcon.x),
          ],
      ]),
    );
  }

  void _useSelected(ModSection section, ModRows rows) {
    final List<ModRow> chosen = rows.sections[section]!.where((ModRow row) => modPages.selected.contains(row.id)).toList();
    section == ModSection.blocks ? _mixPanel(chosen) : _lootPanel(chosen);
  }

  Widget _modRows(ProjectMod mod, ModSection section, List<ModRow> found, double w, double h) => found.isEmpty
      ? inset(hint('No matches.'))
      : ListView.builder(
          key: modPages.top.keyFor((mod.key, section, filter)),
          height: math.max(1, h),
          itemExtent: _entryRow,
          itemCount: found.length,
          onScroll: modPages.top.scrolled,
          itemBuilder: (_, int i) => _modRow(mod, section, found[i], w),
        );

  Widget _modRow(ProjectMod mod, ModSection section, ModRow row, double w) => switch (section.part) {
    final ModPart part? when part != ModPart.biome => _madeRow(mod, section, part, row, w),
    ModPart.biome => _biomeRow(mod, row, w),
    _ => _thingRow(section, row, w),
  };

  /// One row: a picture, the name above what there is to say, and what can be done.
  Widget _face(
    ModRow row,
    Widget picture, {
    String? below,
    void Function()? open,
    String? name,
    bool active = false,
    Widget? mark,
    List<Widget> tools = const <Widget>[],
  }) {
    final Widget text = Row(spacing: 9, children: <Widget>[
      SizedBox(width: _entryPicture, height: _entryPicture, child: Center(child: picture)),
      Expanded(
        child: Tooltip(
          message: below == null ? row.id : '${row.id}\n$below',
          child: stack(<Widget>[nameLine(row.title), label(below ?? row.id, size: 11, muted: true)], gap: 1),
        ),
      ),
      ?mark,
    ]);
    return inset(
      Row(spacing: 4, children: <Widget>[
        Expanded(
          child: open == null
              ? Container(height: _entryRow - 2, padding: const EdgeInsets.symmetric(horizontal: 6), child: text)
              : _Press(name ?? 'Open ${row.title}', open, fill: true, height: _entryRow - 2, padding: 6, active: active, child: text),
        ),
        ...tools,
      ]),
      x: 6,
      y: 1,
    );
  }

  static String _useName(ModUse use, ProjectMod mod) => switch (use) {
    ModUse.mod => mod.datapack ? 'Datapack' : 'Mod',
    ModUse.iris => 'Iris',
    ModUse.off => 'Off',
  };

  /// A feature or a structure, which the mod, Iris or nobody makes.
  Widget _madeRow(ProjectMod mod, ModSection section, ModPart part, ModRow row, double w) {
    final ModPack uses = modPages.use(pack, row.mod);
    final bool building = modPages.building.containsKey((mod.key, part, row.id));
    final ModUse now = building
        ? ModUse.iris
        : part == ModPart.feature
        ? uses.feature(row.id)
        : uses.structure(row.id);
    final String? refusal = uses.refusal(part, row.id);
    final Built? built = now == ModUse.iris && !building ? mod.built[(part, row.id)] : null;
    final String? file = now == ModUse.iris && !building ? uses.fileOf(part, row.id) : null;
    return _face(
      row,
      part == ModPart.structure ? art('structure') : _featurePicture(section, row),
      below: building ? 'Building' : built?.notes.isEmpty ?? true ? null : built!.notes.join('  ·  '),
      open: file == null ? null : () => openResource(file),
      tools: <Widget>[
        if (built != null) tool('About ${row.title}', () => _builtPanel(row, built, file), icon: ArcaneIcon.info),
        if (mod.placesNowhere(row.mod, part, row.id))
          now == ModUse.iris
              ? tool('Remove ${row.title}', () => _setUse(mod, part, row, ModUse.mod), icon: ArcaneIcon.x, tip: 'Remove from the pack')
              : _useTool('Add ${row.title} to biomes', 'Add to biomes', row, refusal, () => _placesPanel(mod, part, row))
        else for (final ModUse use in const <ModUse>[ModUse.mod, ModUse.iris, ModUse.off])
          _useTool(
            '${row.title}: ${_useName(use, mod)}',
            _useName(use, mod),
            row,
            use == ModUse.iris ? refusal : null,
            () => _setUse(mod, part, row, use),
            active: use == now,
          ),
      ],
    );
  }

  /// A refused use tells why when somebody presses it, because a phone shows no tips.
  Widget _useTool(String name, String text, ModRow row, String? refusal, void Function() use, {bool active = false}) => _Press(
    name,
    refusal != null ? () => setState(() => message = '${row.title}: $refusal') : use,
    active: active,
    padding: 7,
    tip: refusal,
    child: label(text, size: 12, muted: refusal != null),
  );

  Widget _featurePicture(ModSection section, ModRow row) {
    final ModFeature? feature = row.mod.land.features[row.id];
    final Atlas atlas = widget.atlas;
    final String? shown = faceOf(section, <String>[
      for (final String block in feature?.blocks ?? const <String>[])
        if (atlas.knows(normalizeBlock(block.split('[').first))) block,
    ]);
    return shown != null
        ? blockIcon(shown.split('[').first, _entryPicture, inlineStates(shown))
        : switch (section) {
            ModSection.trees => art('tree'),
            ModSection.plants => art('plant'),
            _ => ArcaneIcon.box(size: IconSize.sm),
          };
  }

  void _setUse(ProjectMod mod, ModPart part, ModRow row, ModUse use) {
    final _BuildId id = (mod.key, part, row.id);
    if (use == ModUse.iris && modPages.building.containsKey(id)) return;
    // Any other choice takes a build back.
    modPages.building.remove(id);
    final ModPack uses = modPages.use(pack, row.mod);
    final ModUse now = part == ModPart.feature ? uses.feature(row.id) : uses.structure(row.id);
    if (use == now) return setState(() {});
    if (use == ModUse.iris && uses.places(part, row.id).isEmpty) return _placesPanel(mod, part, row);
    if (use == ModUse.iris && uses.bakes(part, row.id)) return unawaited(_build(mod, part, row));
    final Pack next = part == ModPart.feature ? uses.setFeature(row.id, use) : uses.setStructure(row.id, use);
    change(() => history!.edit(next));
    if (now == ModUse.iris && mod.built.containsKey((part, row.id))) _keepBuilt(mod);
  }

  /// Builds away from the page, while the person goes on. True when the pack took it.
  Future<bool> _build(ProjectMod mod, ModPart part, ModRow row, {List<String>? places, List<ModBiomeSpot>? spots}) async {
    final _ModState ui = mods;
    final _ModPages pages = modPages;
    final _BuildId id = (mod.key, part, row.id);
    final Object turn = Object();
    setState(() => pages.building[id] = turn);
    bool wanted() => mounted && identical(ui, mods) && identical(pages.building[id], turn) && identical(ui.at(mod.key), mod);
    ModBuild? build;
    String problem = '';
    try {
      build = await pages.next(() async => wanted() ? await host.buildMod(part, row.id, mod.jar, pack) : null);
      problem = build?.refusal ?? '';
    } on Object catch (error) {
      problem = problemText(error);
    }
    final bool still = wanted();
    if (identical(pages.building[id], turn)) pages.building.remove(id);
    if (!mounted || !identical(ui, mods)) return false;
    if (!still || build == null || problem.isNotEmpty) {
      setState(() {
        if (still && problem.isNotEmpty) message = '${row.title}: $problem';
      });
      return false;
    }
    final Pack before = pack;
    final Pack next = pages.use(before, row.mod).take(part, row.id, build, places: places, spots: spots);
    if (identical(next, before)) {
      setState(() => message = '${row.title}: Iris found no place for it.');
      return false;
    }
    mod.built[(part, row.id)] = Built(build.notes, build.files.keys.toList());
    change(() => history!.edit(next));
    _keepBuilt(mod);
    return true;
  }

  /// Notes stay as long as Iris makes what they are about.
  void _keepBuilt(ProjectMod mod) {
    final Pack now = pack;
    unawaited(mods.shelf!.keepBuilt(mod, (ModPart part, String key) => mod.contents.any((ModContent content) {
      final ModPack uses = modPages.use(now, content);
      return switch (part) {
        ModPart.feature => content.land.features.containsKey(key) && uses.feature(key) == ModUse.iris,
        ModPart.structure => content.land.structures.containsKey(key) && uses.structure(key) == ModUse.iris,
        ModPart.biome => content.land.biomes.containsKey(key) && uses.fileOf(ModPart.biome, key) != null,
      };
    })));
  }

  Widget _biomeRow(ProjectMod mod, ModRow row, double w) {
    final _BuildId id = (mod.key, ModPart.biome, row.id);
    final bool building = modPages.building.containsKey(id);
    final ModPack uses = modPages.use(pack, row.mod);
    final String? file = uses.fileOf(ModPart.biome, row.id);
    final Built? built = file == null ? null : mod.built[(ModPart.biome, row.id)];
    final List<String> facts = <String>[
      if (file != null) <String>{for (final ModBiomeSpot each in uses.biome(row.id)) nameOf(each.region).title}.join(', '),
      ...?built?.notes,
    ].where((String fact) => fact.isNotEmpty).toList();
    void remove() {
      change(() => history!.edit(uses.removeBiome(row.id)));
      if (built != null) _keepBuilt(mod);
    }

    return _face(
      row,
      file == null ? art('biomes') : filePicture(file, _entryPicture),
      below: building ? 'Building' : facts.isEmpty ? null : facts.join('  ·  '),
      open: file == null ? null : () => openResource(file),
      tools: <Widget>[
        if (building)
          tool('Stop building ${row.title}', () => setState(() => modPages.building.remove(id)), icon: ArcaneIcon.x, tip: 'Stop')
        else if (file == null)
          _regionTool(mod, row)
        else ...<Widget>[
          if (built != null) tool('About ${row.title}', () => _builtPanel(row, built, file), icon: ArcaneIcon.info),
          tool('Add ${row.title} to another region', () => _regionPanel(mod, row), icon: ArcaneIcon.plus, tip: 'Add to another region'),
          tool('Remove ${row.title}', remove, icon: ArcaneIcon.x, tip: 'Remove from the pack'),
        ],
      ],
    );
  }

  Widget _regionTool(ProjectMod mod, ModRow row, {void Function()? then}) => _Press(
    'Add ${row.title} to region',
    () => _regionPanel(mod, row, then: then),
    padding: 7,
    child: label('Add to region', size: 12),
  );

  /// A block or an item.
  Widget _thingRow(ModSection section, ModRow row, double w) {
    final bool selecting = modPages.selecting != null;
    final bool selected = modPages.selected.contains(row.id);
    final bool block = section == ModSection.blocks;
    void toggle() => setState(() => selected ? modPages.selected.remove(row.id) : modPages.selected.add(row.id));
    return _face(
      row,
      block ? blockIcon(row.id, _entryPicture) : itemIcon(row.id, _entryPicture),
      open: selecting ? toggle : null,
      name: '${selected ? 'Deselect' : 'Select'} ${row.title}',
      active: selected,
      mark: selecting ? (selected ? ArcaneIcon.squareCheck : ArcaneIcon.square)(size: IconSize.sm) : null,
      tools: <Widget>[
        if (!selecting)
          _Press(
            block ? 'Mix in ${row.title}' : 'Add ${row.title} to loot',
            () => block ? _mixPanel(<ModRow>[row]) : _lootPanel(<ModRow>[row]),
            padding: 7,
            child: label(block ? 'Mix in' : 'Add to loot', size: 12),
          ),
      ],
    );
  }
}
