part of 'studio.dart';

/// The open file, decoded once per revision. Rows of the editor compare it.
class _Document {
  final Uint8List bytes;
  Object? value;
  String? problem;
  _Document(this.bytes) {
    try {
      value = jsonDecode(utf8.decode(bytes));
    } on FormatException catch (error) {
      problem = error.message;
    }
  }
}

extension _Editor on _Studio {
  _Document get document {
    final Uint8List bytes = pack.files[path]!;
    return switch (_document) {
      final _Document known? when identical(known.bytes, bytes) => known,
      _ => _document = _Document(bytes),
    };
  }

  void openResource(
    String file, {
    List<dynamic> trail = const [],
    String section = 'Settings',
    String part = '',
    bool remember = true,
  }) {
    if (!opens(file)) {
      setState(() => message = 'Missing ${called(file)}');
      return;
    }
    leaveScreen();
    var safeTrail = trail;
    if (trail.isNotEmpty && file.endsWith('.json')) {
      try {
        safeTrail = validTrail(
          jsonDecode(utf8.decode(pack.files[file]!)),
          trail,
        );
      } on FormatException {
        safeTrail = [];
      }
    }
    setState(() {
      if (remember && tab == 'Resources' && path != file && path.isNotEmpty) {
        backStack.add((path: path, trail: List.of(crumbs)));
      }
      if (tab != 'Resources' || path != file) viewError = '';
      // Every side has its own path.
      tab = 'Resources';
      path = file;
      revealBranch = safeTrail.isNotEmpty;
      branchOffset = 0;
      pane = section;
      if (part.isNotEmpty) designPart = part;
      leadToFile();
      allKeys = true;
      referenceQuery = '';
      mobileMenu = false;
      crumbs
        ..clear()
        ..addAll(safeTrail);
      filter = selectedKey = placementQuery = newName = query = message =
          drawer = '';
      dialog = null;
      rememberEditor();
      if (galleryPath != file) {
        models = [];
        galleryPath = '';
        objectUI.materialQuery = objectUI.material = '';
      }
    });
  }

  /// Opens the settings of [file] with the setting at [trail] marked.
  void locate(String file, List<dynamic> trail) {
    final int parent = math.max(0, trail.length - 1);
    openResource(file, trail: trail.take(parent).toList());
    if (trail.isEmpty || path != file || crumbs.length != parent) return;
    setState(() {
      selectedKey = '${trail.last}';
      revealBranch = true;
    });
  }

  /// A setting that refers to something, called by the file it is in. It opens there.
  Widget linkRow(Link link) => _linkRow(
    'Edit ${called(link.from)} ${settingTitle(link.trail)}',
    link.from,
    link,
    () => locate(link.from, link.trail),
  );

  Widget _linkRow(String name, String file, Link link, void Function()? open, {bool missing = false}) => _Press(
    name,
    open,
    fill: true,
    height: _entryRow - 2,
    padding: 6,
    child: Row(
      spacing: 9,
      children: <Widget>[
        filePicture(file, 32),
        Expanded(
          child: stack(<Widget>[
            nameLabel(file, color: missing ? paint.problem : null),
            label(settingTitle(link.trail), size: 11, muted: true),
          ], gap: 1),
        ),
        if (missing) label('Missing', size: 12, color: paint.problem),
      ],
    ),
  );

  void up() {
    if (crumbs.isNotEmpty) {
      setState(() {
        expanded.remove(jsonEncode(crumbs));
        selectedKey = '${crumbs.removeLast()}';
        filter = '';
        revealBranch = true;
      });
    } else if (backStack.isNotEmpty) {
      final previous = backStack.removeLast();
      if (opens(previous.path)) {
        openResource(previous.path, trail: previous.trail, remember: false);
      } else {
        up();
      }
    } else {
      navigate('Overview');
    }
  }

  Widget workspace(double w, double h) {
    return switch (tab) {
      'Maps' => viewContent(w, h),
      'Resources' when editors.length > 1 && h > 335 => stack([
        editorTabs(w),
        rule(),
        resource(w, h - _editorRow),
      ], gap: 0),
      'Resources' => resource(w, h),
      'Objects' => objectWall(w, h),
      'History' => versions(w, h),
      'Linked folder' when host.folders != null => folderPage(w, h),
      'Tool' => viewContent(w, h),
      'Iris' => irisContent(w, h),
      _ => overview(w, h, export: tab == 'Export'),
    };
  }

  Widget resource(double w, double h) {
    final bytes = pack.files[path];
    if (bytes == null) return opens(path) ? modPage(w, h) : overview(w, h);
    final _Document? open = path.endsWith('.json') ? document : null;
    final dynamic doc = open?.value;
    final String? parseError = open?.problem;
    final isJson = path.endsWith('.json') && parseError == null;
    final isModel = path.endsWith('.iob');
    final preview = isModel || path.endsWith('.png') || isJson && (doc is Json &&
        (widget.schemas.types.contains(fileType) || fileType.startsWith('snippet/')) || isSampled(fileType));
    final compact = w < (preview ? 709 : 615);
    final sections = [
      if (isJson) 'Settings',
      if (preview && !windows.containsKey(path)) 'Preview',
      if (canDesign(path) && (isJson || !path.endsWith('.json'))) 'Design' else if (!isJson) 'File',
      if (path.endsWith('.json')) 'Source',
      'Uses',
    ];
    final current = pane == 'Selection' && sections.contains('Source')
        ? 'Source'
        : sections.contains(pane)
        ? pane
        : sections.first;
    return stack([
      _resourceHeader(w, sections, current, compact: compact, settings: isJson),
      rule(),
      if (compact) _sectionTabs(w, sections, current),
      ((double height) {
        if (current == 'Source') {
          final steps = validTrail(doc, crumbs);
          dynamic branch = doc;
          for (final step in steps) {
            branch = branch[step];
          }
          final key = branch is List ? int.tryParse(selectedKey) : selectedKey;
          if (selectedKey.isNotEmpty &&
              (branch is Map && branch.containsKey(key) ||
                  branch is List &&
                      key is int &&
                      key >= 0 &&
                      key < branch.length)) {
            steps.add(key);
            branch = branch[key];
          }
          final selected = pane == 'Selection' && steps.isNotEmpty;
          final pointer = settingPointer(steps);
          final source = selected
              ? const JsonEncoder.withIndent('  ').convert(branch)
              : utf8.decode(bytes, allowMalformed: true);
          return scroll(
            inset(
              stack([
                bar([
                  if (steps.isNotEmpty) ...[
                    tool(
                      'Full file',
                      () => setState(() => pane = 'Source'),
                      active: !selected,
                    ),
                    tool(
                      'Selection',
                      () => setState(() => pane = 'Selection'),
                      active: selected,
                    ),
                  ],
                  hint(
                    selected
                        ? 'Read only   ·   Formatted selection'
                        : 'Read only   ·   ${counted(bytes.length, 'byte')}',
                  ),
                ]),
                if (steps.isNotEmpty)
                  label(
                    pointer,
                    mono: true,
                    selectable: true,
                    wrap: true,
                    size: 12,
                  ),
                if (parseError != null) hint('Cannot read JSON. $parseError'),
                TextArea(
                  key: ValueKey('$path/$pane/$pointer'),
                  name: 'JSON source',
                  value: source,
                  rows: math.max(6, ((height - 108) / 23).floor()),
                  readOnly: true,
                  resize: TextAreaResize.none,
                ),
              ], gap: 6),
            ),
            height,
            id: 'source/$path/$pane',
          );
        }
        if (current == 'Preview') {
          return resourcePreview(height);
        }
        if (current == 'Uses') return uses(height);
        if (current == 'Design') return design(w, height);
        if (isJson) return settingsArea(properties(w, height, doc, preview:preview && !previewDetached));
        return scroll(
          inset(
            stack([
              heading(nameOf(path).full),
              hint(counted(bytes.length, 'byte')),
              if (parseError != null)
                Text('Cannot read JSON. $parseError', color: TextColor.error),
              if (path.endsWith('.png'))
                picture(
                  PngImage(bytes),
                  alt: nameOf(path).full,
                  height: math.min(height * .6, 560.0),
                  fillWidth: true,
                ),
              if (RegExp(r'\.(md|txt|csv|properties|yml|yaml)$').hasMatch(path))
                label(
                  utf8.decode(bytes, allowMalformed: true),
                  mono: true,
                  selectable: true,
                  wrap: true,
                ),
              bar([
                action(
                  'Save file',
                  () => run(() async {
                    await host.save(path.split('/').last, bytes);
                  }),
                ),
              ]),
            ]),
          ),
          height,
          id: path,
        );
      })(h - _editorRow - (compact ? 32 : 0)),
    ], gap: 0);
  }

  Widget _sectionTool(String name, String current, double height, double? padding) => tool(
    name,
    () => setState(() => pane = name),
    active: current == name,
    tab: true,
    height: height,
    padding: padding,
  );

  Widget _sectionTabs(double w, List<String> sections, String current) =>
      part((path, sections.join(), current, w < 390), () => Container(
        height: 32,
        color: paint.panel,
        child: Row(
          children: [
            for (final String name in sections) _sectionTool(name, current, 32, w < 390 ? 3 : 7),
          ],
        ),
      ));

  Widget _resourceHeader(double w, List<String> sections, String current, {
    required bool compact,
    required bool settings,
  }) => part((
    path, nameOf(path), compact ? '' : sections.join(), current, settings, previewDetached, w < 640,
  ), () => Container(
    height: _editorHeader,
    color: paint.panel,
    padding: const EdgeInsets.symmetric(horizontal: 6),
    child: Row(
      spacing: 6,
      children: [
        tool('Back', up, icon: ArcaneIcon.arrowLeft),
        fileIcon(path),
        Expanded(child: Tooltip(message: called(path), child: nameLabel(path, bold: true))),
        if (!compact)
          for (final String name in sections) _sectionTool(name, current, _editorHeader, null),
        ?showInViews(path, compact: w < 540),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (previewDetached)
              tool('Dock Preview', () => dock(previewKey), icon: ArcaneIcon.panelRight)
            else if (current == 'Design' && w >= 640)
              detachTool('Preview'),
            if (settings)
              tool('Find nested settings', searchNested, icon: ArcaneIcon.search),
            if (w >= 640)
              tool(
                'Duplicate resource',
                () => duplicateResource(path),
                icon: ArcaneIcon.copy,
              ),
            if (path != pack.dimension)
              tool(
                'Delete resource',
                () => deleteFiles(<String>[path]),
                icon: ArcaneIcon.trash2,
                tip: 'Delete resource (Delete)',
              ),
            tool(
              'Manage resource',
              () => manageResource(path),
              icon: ArcaneIcon.ellipsis,
            ),
          ],
        ),
      ],
    ),
  ));

  /// What refers to the open file and what it refers to, with the settings that do.
  Widget uses(double h) => part((index, path, referenceQuery, h), () {
    final List<String> words = referenceQuery.toLowerCase().split(RegExp(r'\s+'))..remove('');
    List<Link> matching(List<Link>? links, String Function(Link link) file) => <Link>[
      for (final Link link in links ?? const <Link>[])
        if ('${file(link)} ${called(file(link))} ${settingTitle(link.trail)}'.toLowerCase() case final String text
            when words.every(text.contains))
          link,
    ];
    final List<Link> incoming = matching(index.usedBy[path], (Link link) => link.from);
    final List<Link> outgoing = matching(index.uses[path], (Link link) => link.to);
    Widget title(String name, int count) => Container(
      height: _entryRow,
      alignment: Alignment.bottomLeft,
      padding: const EdgeInsets.fromLTRB(6, 0, 0, 7),
      child: label('$name   $count', bold: true),
    );
    return stack(<Widget>[
      inset(
        searchBox('Filter uses', referenceQuery, (String text) => setState(() => referenceQuery = text)),
        x: 10,
        y: 6,
      ),
      ListView.builder(
        key: ValueKey<(String, String)>((path, referenceQuery)),
        itemExtent: _entryRow,
        itemCount: incoming.length + outgoing.length + 2,
        height: math.max(_entryRow, h - 44),
        itemBuilder: (_, int i) {
          if (i == 0) return inset(title('Used by', incoming.length), x: 10, y: 0);
          if (i <= incoming.length) return inset(linkRow(incoming[i - 1]), x: 10, y: 1);
          if (i == incoming.length + 1) return inset(title('Uses', outgoing.length), x: 10, y: 0);
          return inset(_use(outgoing[i - incoming.length - 2]), x: 10, y: 1);
        },
      ),
    ], gap: 0);
  });

  Widget _use(Link link) {
    final bool exists = pack.files.containsKey(link.to);
    return Row(spacing: 4, children: <Widget>[
      Expanded(
        child: _linkRow(
          'Open ${called(link.to)}',
          link.to,
          link,
          exists ? () => openResource(link.to) : null,
          missing: !exists,
        ),
      ),
      if (!exists && index.broken.containsValue(link))
        tool('Repair', () => repairReference(link), tip: 'Repair ${called(link.to)}'),
      tool('Edit ${settingTitle(link.trail)}', () => locate(path, link.trail), icon: ArcaneIcon.slidersHorizontal),
    ]);
  }

  void saveZip() => run(() async {
    final Pack source = await exported();
    final name = '${source.key}.zip';
    if (await saveArchive(name, source)) message = 'Exported $name';
  });

  Widget overview(double w, double h, {bool export = false}) {
    final List<IssueGroup> errors = index.errorGroups, engine = engineIssues;
    final Set<String> notes = <String>{...index.designNotes, ...index.notes};
    final ready = errors.isEmpty;
    final List<String> unused = index.detached;
    return scroll(
      inset(
        stack([
          heading(export ? 'Export ${pack.key}' : 'Dimension overview'),
          if (export) ...[
            bar([
              action('Save ZIP', ready ? () => saveZip() : null, primary: true),
              if (host.canExportFolder)
                action(
                  'Export pack folder',
                  ready
                      ? () => run(() async {
                          final Pack source = await exported();
                          if (await host.exportFolder(source)) message = 'Exported ${source.key}/';
                        })
                      : null,
                ),
              action('Save as template', () => saveTemplate(pack.dimension)),
              action('Git handoff', ready ? gitExport : null),
              action('Region screenshot', ready ? regionScreenshot : null),
            ]),
            folderOptions(),
            if (host.hasEngine)
              nativeExports(ready)
            else
              hint(
                'For .iris compilation, native verification and Minecraft datapacks, open the ZIP in Iris Studio desktop.',
              ),
          ] else ...[
            bar([
              action('New resource', newThing),
              action('New noise design', () => newResource(kind: PackKind.noise)),
              action('Geography', () => openResource(pack.dimension, section: 'Design', part: 'Geography')),
              action('My templates', () => templateLibrary()),
              action('History', () => navigate('History')),
              action('Export dimension', () => navigate('Export dimension')),
              if (official != null) commitControl(),
            ]),
          ],
          rule(),
          heading('Project health'),
          if (ignoredWarnings.isNotEmpty)
            action('Manage ignored warnings', reviewIssues),
          if (ready && engine.isEmpty)
            const Text(
              'Local reference checks passed.',
              color: TextColor.success,
            ),
          if (engine.isNotEmpty)
            Text('${counted(engine.length, 'error')} from Iris', color: TextColor.error),
          if (errors.isNotEmpty)
            Text(
              errors.length == 1
                  ? 'Resolve one issue before export'
                  : '${errors.length} issues to resolve before export',
              color: TextColor.error,
            ),
          if (errors.isNotEmpty || engine.isNotEmpty) ...[
            for (final IssueGroup error in engine.followedBy(errors).take(4))
              Row(spacing: 5, children: <Widget>[issueIcon(true), Expanded(child: issueRow(error))]),
            bar([
              action(
                'Review issues',
                reviewIssues,
              ),
            ]),
          ],
          if (notes.isNotEmpty)
            rowItem(
              'Design observations (${notes.length})',
              () => reviewHealth('Design observations', notes),
              leading: ArcaneIcon.info(size: IconSize.sm),
            ),
          if (index.compatibility.isNotEmpty)
            rowItem(
              'Block compatibility (${index.compatibility.length})',
              () => reviewHealth('Block compatibility', index.compatibility),
              leading: art('palettes'),
            ),
          if (index.unrecognized.isNotEmpty)
            rowItem(
              'Unlisted keys (${index.unrecognized.values.expand((Set<String> keys) => keys).map((String s) => s.split('/').last).toSet().length})',
              () => reviewHealth('Unlisted keys', [
                for (final e in index.unrecognized.entries)
                  for (final String key in e.value.map((String s) => s.split('/').last).toSet()) '${e.key}   $key',
              ]),
              leading: art('file'),
            ),
          if (!export && unused.isNotEmpty)
            rowItem(
              'Unused (${unused.length})',
              () => pickChoice('Unused', '', fileChoices(unused, detail: (String file) => nameOf(file).what), openResource),
              leading: ArcaneIcon.folderClosed(size: IconSize.sm),
            ),
          hint(
            '${counted(index.reachable.length, 'linked file')}. Minecraft ${assets.server?.minecraft ?? minecraftVersion} reference catalog. Verify generation against the Iris and Minecraft versions you plan to use.',
          ),
        ], gap: 8),
        x: 18,
        y: 16,
      ),
      h,
      id: tab,
    );
  }
}
