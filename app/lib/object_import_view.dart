part of 'studio.dart';

/// The builds that somebody brings in, until they are objects of the pack.
class _ImportState {
  final List<BuildFile> files = <BuildFile>[];

  /// Below objects/. Empty for the root.
  String folder;
  bool air = true, replace = false;

  /// Counts the readings. One that another took the place of is thrown away.
  int _reading = 0;
  final Set<SketchJob<ObjectBuild>> _jobs = <SketchJob<ObjectBuild>>{};
  _ImportState(this.folder);

  List<BuildFile> get ready => files.where((BuildFile file) => file.build != null).toList();
  bool get isRead => files.every((BuildFile file) => file.isRead);

  void stop() {
    _reading++;
    for (final SketchJob<ObjectBuild> job in _jobs.toList()) {
      job.cancel();
    }
    _jobs.clear();
  }
}

extension _ObjectImport on _Studio {
  static const String _importTitle = 'Import objects', _folderTitle = 'Folder';
  static const int _lanes = 4;
  static const double _fileRow = 44, _noteRow = 24;

  bool get _importShown => importing != null && dialog != null && (dialogName == _importTitle || dialogName == _folderTitle);

  /// Whether files that are let go above Studio become objects.
  bool get _takesFiles =>
      history != null && draft == null && choose == null && !busy && (dialog == null && drawer.isEmpty || _importShown);

  String get _minecraft => 'Minecraft ${assets.server?.minecraft ?? minecraftVersion}';

  void holdFiles(bool held) {
    if (mounted && held != dropping) setState(() => dropping = held);
  }

  void dropFiles(List<NamedFile> files) {
    if (!mounted) return;
    setState(() => dropping = false);
    if (!_takesFiles || files.isEmpty) return;
    if (!files.any((NamedFile file) => isBuild(file.name))) {
      if (files.any((NamedFile file) => _Mods.isModFile(file.name))) return unawaited(bringMods(files));
      setState(() => message = 'Studio imports ${_endings()}, .jar, .zip.');
      return;
    }
    bringIn(files);
  }

  static String _endings() => buildFiles.map((String ending) => '.$ending').join(', ');

  /// Asks for builds and shows what they will be. They go to the list of [kind].
  void importObjects({PackKind? kind}) => run(() async {
    final List<NamedFile> files = await host.pickAll(buildFiles);
    if (mounted && files.isNotEmpty) bringIn(files, kind: kind);
  });

  void bringIn(List<NamedFile> files, {PackKind? kind}) {
    if (!_importShown) importing?.stop();
    final _ImportState ui = _importShown ? importing! : importing = _ImportState(_importFolder(kind));
    ui.files.addAll(<BuildFile>[for (final NamedFile file in files) BuildFile(file.name, file.bytes)]);
    _showImport();
    unawaited(_readBuilds(ui));
  }

  /// The folder of the list of [kind], or the one on the wall if that list has none.
  /// A folder that would make trees or plants of its objects is only for files without a list.
  String _importFolder(PackKind? kind) {
    final String own = folderOf(kind), folder = wallShown ? wallUI.folder ?? '' : '';
    if (own.isNotEmpty || !folder.startsWith('objects/')) return own;
    if (kind != null && const <String>['/trees/', '/plants/'].any('$folder/'.contains)) return '';
    return folder.substring('objects/'.length);
  }

  Future<void> _readBuilds(_ImportState ui) async {
    ui.stop();
    final int reading = ui._reading;
    final Registries registries = widget.schemas.values.registries;
    final Map<String, String> renamed = renamedIn(registries);
    final List<BuildFile> left = ui.files.where((BuildFile file) => !file.isRead).toList();
    bool current() => mounted && importing == ui && ui._reading == reading;
    Future<void> lane() async {
      while (left.isNotEmpty && current()) {
        final BuildFile file = left.removeAt(0);
        final SketchJob<ObjectBuild> job = sketches.build(file.name, file.bytes, air: ui.air, renamed: renamed);
        ui._jobs.add(job);
        try {
          final ObjectBuild build = await job.result;
          if (!current()) return;
          file.take(build, registries);
        } catch (error) {
          if (!current()) return;
          file.problem = problemText(error);
        } finally {
          ui._jobs.remove(job);
        }
        if (_importShown) setPanel(() {});
      }
    }

    await Future.wait(<Future<void>>[for (int i = 0; i < _lanes; i++) lane()]);
  }

  void _endImport() {
    importing?.stop();
    importing = null;
    closePanel();
  }

  void _showImport() {
    panel(_importTitle, _importPanel, fits: true);
    dismiss = _endImport;
  }

  Widget _importPanel(double w, double h) {
    final _ImportState? ui = importing;
    if (ui == null) return const SizedBox.shrink();
    final List<BuildFile> ready = ui.ready;
    final List<String> plain = _importPaths(ui, ready, replace: true);
    final int taken = plain.where(pack.files.containsKey).length;
    final Map<String, int> unknown = summed(ready.map((BuildFile file) => file.unknown));
    final Map<String, int> left = summed(ready.map((BuildFile file) => file.build!.left));
    return form(h, <Widget>[
      ListView.builder(
        // Half of a row shows that there are more.
        height: math.min(ui.files.length, 5.5) * _fileRow,
        itemCount: ui.files.length,
        itemExtent: _fileRow,
        itemBuilder: (_, int i) => _fileLine(ui, ui.files[i]),
      ),
      choiceField('folder', _folderTitle, ui.folder.isEmpty ? 'objects' : 'objects/${ui.folder}', () => _pickFolder(ui)),
      if (ui.files.any((BuildFile file) => !file.isObject))
        _switch(
          label: 'Keep air',
          value: ui.air,
          onChanged: (bool air) {
            setPanel(() {
              ui.air = air;
              for (final BuildFile file in ui.files) {
                if (!file.isObject) file.forget();
              }
            });
            unawaited(_readBuilds(ui));
          },
        ),
      if (taken > 0)
        Row(spacing: 4, children: <Widget>[
          Expanded(child: label('${counted(taken, 'name')} in use')),
          for (final bool replace in const <bool>[false, true])
            tool(replace ? 'Replace' : 'Keep both', () => setPanel(() => ui.replace = replace), active: ui.replace == replace),
        ]),
      if (unknown.isNotEmpty) _counts('Not in $_minecraft', unknown),
      if (left.isNotEmpty) _counts('Left out', left),
    ], <Widget>[
      action(
        ready.isEmpty ? 'Import' : 'Import ${counted(ready.length, 'object')}',
        ready.isEmpty || !ui.isRead ? null : () => _finishImport(ui),
        primary: true,
      ),
      action('Add files', busy ? null : importObjects),
      action('Cancel', _endImport, quiet: true),
    ], gap: 10);
  }

  Widget _fileLine(_ImportState ui, BuildFile file) {
    final String below = switch (file.build) {
      final ObjectBuild build => _builtSize(build),
      _ => file.problem.isEmpty ? 'Reading' : file.problem,
    };
    return Row(spacing: 8, children: <Widget>[
      Expanded(child: stack(<Widget>[
        label(file.name),
        label(below, size: 11, muted: file.problem.isEmpty, color: file.problem.isEmpty ? null : paint.problem),
      ], gap: 1)),
      tool('Remove ${file.name}', () {
        setPanel(() => ui.files.remove(file));
        if (ui.files.isEmpty) _endImport();
      }, icon: ArcaneIcon.x),
    ]);
  }

  String _builtSize(ObjectBuild build) {
    final (int width, int height, int depth) = objectSize(build.object);
    final int blocks = build.states.values.fold(0, (int sum, int count) => sum + count);
    return '$width × $height × $depth  ·  ${counted(blocks, 'block')}';
  }

  /// The names of a few things beside what there is to say about each.
  Widget _notes(String title, List<(String, String)> rows) => stack(<Widget>[
    group(title, flush: true),
    ListView.builder(
      height: math.min(rows.length, 5) * _noteRow,
      itemCount: rows.length,
      itemExtent: _noteRow,
      itemBuilder: (_, int i) => Row(spacing: 8, children: <Widget>[
        Expanded(child: label(rows[i].$1, size: 12)),
        Flexible(child: label(rows[i].$2, size: 11, muted: true)),
      ]),
    ),
  ], gap: 0);

  Widget _counts(String title, Map<String, int> counts) =>
      _notes(title, <(String, String)>[for (final MapEntry<String, int> each in counts.entries) (each.key, '${each.value}')]);

  void _pickFolder(_ImportState ui) => pickChoice(
    _folderTitle,
    ui.folder,
    Choices.of(<Choice>[
      const Choice('', '', null, 'objects'),
      for (final String folder in wallUI.wall(index).importFolders) Choice(folder.substring('objects/'.length)),
    ], open: true),
    (String folder) {
      ui.folder = objectFolder(folder);
      _showImport();
    },
  );

  List<String> _importPaths(_ImportState ui, List<BuildFile> files, {required bool replace}) =>
      importPaths(pack.files.containsKey, ui.folder, files.map((BuildFile file) => file.name), replace: replace);

  void _finishImport(_ImportState ui) {
    final List<BuildFile> files = ui.ready;
    final List<String> paths = _importPaths(ui, files, replace: ui.replace);
    final Map<String, Uint8List?> made = <String, Uint8List?>{
      for (int i = 0; i < files.length; i++) paths[i]: files[i].build!.object,
    };
    _endImport();
    change(() => history!.edit(pack.edit(made)));
    if (paths.length == 1) return openResource(paths.single, section: 'Design');
    showObjects(nameOf(paths.first).kind);
    setState(() => wallUI
      // An object that was opened since the wall was on screen would bring its own folder.
      ..follow(wallUI.wall(index), _openObject)
      ..search('', ui.folder.isEmpty ? 'objects' : 'objects/${ui.folder}')
      ..selecting = true
      ..selected = paths.toSet()
      ..sought = paths.first);
  }

  /// One build from outside for a place that takes a single object.
  Future<ObjectBuild?> pickObject() async {
    final List<NamedFile> files = await host.pickAll(buildFiles, many: false);
    return files.isEmpty ? null : await sketches.build(files.first.name, files.first.bytes, air: true, renamed: renamedIn(widget.schemas.values.registries)).result;
  }

  /// Names the blocks of [build] that this Minecraft does not have.
  void tellUnknown(ObjectBuild build) {
    final List<String> unknown = unknownBlocks(widget.schemas.values.registries, build.states).keys.toList();
    if (unknown.isEmpty || !mounted) return;
    final String more = unknown.length > 4 ? ' and ${unknown.length - 4} more' : '';
    setState(() => message = 'Not in $_minecraft: ${unknown.take(4).join(', ')}$more');
  }

  /// Shows that Studio takes the files that are held above it.
  Widget dropHint(double w, double h) => Container(
    width: w,
    height: h,
    color: const Color(0x65000000),
    child: Center(
      child: island(
        inset(Row(mainAxisSize: MainAxisSize.min, spacing: 8, children: <Widget>[
          ArcaneIcon.fileUp(size: IconSize.sm),
          label('Drop to import', bold: true),
        ])),
        border: true,
      ),
    ),
  );
}
