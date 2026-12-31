part of 'studio.dart';

extension _ModList on _Studio {
  static const String _nothing = 'It holds nothing that Studio can use.';

  Widget _modList(double w, double h) {
    _meetServer();
    final List<(ServerMod, ProjectMod?)> offered = _offered;
    final bool connected = mods.problem.isNotEmpty || offered.isNotEmpty || servers.follow != null && mods.server == null;
    final List<Widget Function()> rows = <Widget Function()>[
      for (final String name in mods.reading) () => _modLine(name, 'Reading'),
      for (final ProjectMod mod in mods.all) () => _modEntry(mod),
      if (connected) () => _serverTitle(offered.map(((ServerMod, ProjectMod?) each) => each.$1).toList()),
      for (final (ServerMod mod, ProjectMod? old) in offered) () => _serverEntry(mod, old),
    ];
    return stack(<Widget>[
      viewHeader(<Widget>[
        art(PackKind.mods.icon),
        Expanded(child: label(PackKind.mods.title, bold: true)),
      ]),
      rule(),
      if (rows.isEmpty)
        inset(mods.opening ? hint('Loading') : bar(<Widget>[action('Add mod or datapack', busy ? null : pickMods)]))
      else
        ListView.builder(
          height: math.max(1, h - _editorRow),
          itemExtent: _entryRow,
          itemCount: rows.length,
          itemBuilder: (_, int i) => rows[i](),
        ),
    ], gap: 0);
  }

  /// Where a mod comes from, in the words of the list.
  static String _origin(ProjectMod mod) => switch (mod.source) {
    ModSource.plugin => 'Plugin',
    ModSource.server => '${mod.datapack ? 'Datapack' : 'Mod'} of the server',
    _ => mod.datapack ? 'Datapack' : 'Mod',
  };

  static String _below(ProjectMod mod) => <String>[if (mod.version.isNotEmpty) mod.version, _origin(mod)].join('  ·  ');

  Widget _modLine(String name, String below, {Widget? trailing}) => inset(
    Row(spacing: 9, children: <Widget>[
      SizedBox(width: _entryPicture, height: _entryPicture, child: Center(child: art('mod'))),
      Expanded(child: stack(<Widget>[nameLine(name), label(below, size: 11, muted: true)], gap: 1)),
      ?trailing,
    ]),
    x: 12,
    y: 4,
  );

  Widget _modEntry(ProjectMod mod) {
    final Widget row = _Press(
      'Open ${mod.name}',
      () => returnToEditor('$_modTab${mod.key}'),
      fill: true,
      height: _entryRow - 2,
      padding: 6,
      child: Row(spacing: 9, children: <Widget>[
        SizedBox(width: _entryPicture, height: _entryPicture, child: Center(child: art('mod'))),
        Expanded(child: stack(<Widget>[nameLine(mod.name), label(_below(mod), size: 11, muted: true)], gap: 1)),
      ]),
    );
    final List<ArcaneMenuItem> menu = modMenu(mod.key);
    return inset(menu.isEmpty ? row : ArcaneContextMenu(trigger: row, items: menu), x: 6, y: 1);
  }

  Widget _serverTitle(List<ServerMod> offered) => Container(
    height: _entryRow,
    padding: const EdgeInsets.only(left: 12, right: 8),
    child: Row(spacing: 6, children: <Widget>[
      Expanded(child: stack(<Widget>[
        label('On the server', bold: true),
        if (mods.problem.isNotEmpty) Tooltip(message: mods.problem, child: label(mods.problem, size: 11, muted: true)),
      ], gap: 1)),
      if (mods.problem.isNotEmpty)
        tool('Retry', () => setState(() => mods.asked = null))
      else if (mods.server == null)
        label('Loading', size: 11, muted: true)
      else if (offered.length > 1)
        tool('Add all', mods.reading.isEmpty ? () => unawaited(_addFromServer(offered)) : null),
    ]),
  );

  Widget _serverEntry(ServerMod mod, ProjectMod? old) {
    final String verb = old == null ? 'Add' : 'Update';
    return _modLine(
      mod.name,
      <String>[if (mod.version.isNotEmpty) mod.version, if (mod.datapack) 'Datapack', fileSize(mod.size)].join('  ·  '),
      trailing: mods.reading.contains(mod.name)
          ? null
          : _Press('$verb ${mod.name}', () => unawaited(_addFromServer(<ServerMod>[mod])), child: label(verb)),
    );
  }

  /// The mods of the server that the project does not have, or has in another version.
  List<(ServerMod, ProjectMod?)> get _offered => <(ServerMod, ProjectMod?)>[
    if (mods.server case final ServerMods server)
      for (final (ServerMod, ProjectMod?) each in offers(server, mods.all))
        if (!mods.reading.contains(each.$1.name)) each,
  ];

  /// Asks a new server for its mods, and takes its plugins into the list.
  void _meetServer() {
    final ServerFiles? current = servers.files;
    if (current == null) return;
    if (!identical(mods.asked, current)) {
      mods
        ..asked = current
        ..problem = '';
      unawaited(_askServer(current));
    }
    final ServerMods? server = mods.server;
    final LiveCatalog? catalog = assets.server;
    if (server == null || catalog == null || identical(catalog, mods.catalog)) return;
    mods.catalog = catalog;
    // The catalog also has the ids of mods.
    final Set<String> modded = <String>{for (final ServerMod mod in server.mods) ...mod.namespaces};
    _shelfOf(mods).plugins = pluginContent(catalog).where((ModContent plugin) => !modded.contains(plugin.id)).toList();
    _useMods();
  }

  ModShelf _shelfOf(_ModState ui, [String? draft]) => ui.shelf ??= ModShelf(ui.store, draft ?? ui.draft, host.readMod);

  /// Reads the stored mods and answers with what went wrong.
  Future<String> _openStored(String draft) async {
    final _ModState ui = mods;
    final List<String> lost = await _shelfOf(ui, draft).open(() {
      if (mounted && identical(ui, mods)) _modsChanged();
    });
    return lost.isEmpty ? '' : '${lost.map(words).join(', ')} could not be read. Add the file again.';
  }

  Future<void> _askServer(ServerFiles current) async {
    bool here() => mounted && identical(servers.files, current);
    try {
      final ServerMods found = await current.mods();
      if (here()) setState(() => mods.server = found);
    } on Object catch (error) {
      if (here()) setState(() => mods.problem = problemText(error));
    }
  }

  Future<void> _addMods(List<NamedFile> files) async {
    final List<NamedFile> found = files.where((NamedFile file) => _Mods.isModFile(file.name)).toList();
    await _bring(<(String, Future<ProjectMod> Function())>[
      for (final NamedFile file in found) (file.name, () => _open(file)),
    ]);
  }

  Future<ModJar> _readMod(Uint8List file, [ServerLand? land]) async {
    final ModJar jar = await host.readMod(file, server: land);
    if (jar.mods.isEmpty) throw const FormatException(_nothing);
    return jar;
  }

  Future<ProjectMod> _open(NamedFile file) async => ProjectMod.of(await _readMod(file.bytes), file: file.name);

  Future<void> _addFromServer(List<ServerMod> wanted) {
    final ServerFiles from = servers.files!;
    final ServerMods server = mods.server!;
    final Set<String> problems = <String>{};
    Future<ProjectMod> open(ServerMod mod) async {
      final ModJar jar = await _readMod(await from.modFiles(mod), ServerLand.of(server.worldgen, mod.namespaces.toSet(), format: server.format));
      KeptLand? land;
      if (jar.mods.any((ModContent each) => each.land.biomes.isNotEmpty)) {
        try {
          land = await _landOf(from, server, jar);
        } on Object catch (error) {
          problems.add(problemText(error));
        }
      }
      return ProjectMod.of(jar, from: ServedFile.of(server, mod), land: land);
    }

    return _bring(<(String, Future<ProjectMod> Function())>[for (final ServerMod mod in wanted) (mod.name, () => open(mod))], problems);
  }

  /// The land that the server has now. It is only fetched when neither the project nor the last mod brought it.
  Future<KeptLand> _landOf(ServerFiles from, ServerMods server, ModJar jar) async {
    final _ModState ui = mods;
    final Json list = await from.land();
    final KeptLand? known = ui.land;
    if (known != null && known.stored.key == KeptLand.keyOf(list)) return known;
    if (ui.shelf?.landOf(list) case final KeptLand stored) return ui.land = stored;
    final CapturedLand land = CapturedLand(list, <String, Uint8List>{
      for (final String dimension in CapturedLand.dimensionsIn(list)) dimension: await from.landFiles(dimension),
    });
    return ui.land = KeptLand(land, await host.readClimates(land, biomeTags(server.worldgen, jar.mods)));
  }

  /// Reads one after the other. A single mod opens its page, and several show the list.
  /// Reading adds to [troubles] what went wrong beside it.
  Future<void> _bring(List<(String, Future<ProjectMod> Function())> wanted, [Set<String> troubles = const <String>{}]) async {
    final _ModState ui = mods;
    bool here() => mounted && identical(ui, mods);
    final List<String> problems = <String>[];
    final List<ProjectMod> brought = <ProjectMod>[];
    setState(() => ui.reading.addAll(wanted.map(((String, Future<ProjectMod> Function()) each) => each.$1)));
    for (final (String name, Future<ProjectMod> Function() read) in wanted) {
      try {
        final ProjectMod mod = await read();
        if (!here()) return;
        brought.add(mod);
        final Future<bool> kept = _shelfOf(ui).put(mod);
        _modsChanged();
        if (!await kept) problems.add('${mod.name} could not be stored. It is gone when Studio closes.');
      } on Object catch (error) {
        problems.add('$name: ${problemText(error)}');
      }
      if (!here()) return;
      setState(() => ui.reading.remove(name));
    }
    if (brought.length == 1 && wanted.length == 1) {
      returnToEditor('$_modTab${brought.single.key}');
    } else if (brought.isNotEmpty) {
      showMods();
    }
    if (problems.isNotEmpty || troubles.isNotEmpty) setState(() => message = <String>[...problems, ...troubles].join(' '));
  }

  /// Another file of the same mod.
  void _updateMod(ProjectMod old) => run(() async {
    final List<NamedFile> files = await host.pickAll(const <String>['jar', 'zip'], many: false);
    if (!mounted || files.isEmpty) return;
    unawaited(_bring(<(String, Future<ProjectMod> Function())>[
      (files.first.name, () async {
        final ProjectMod mod = await _open(files.first);
        if (mod.key != old.key) throw FormatException('This is ${mod.name}, not ${old.name}.');
        return mod;
      }),
    ]));
  });
}
