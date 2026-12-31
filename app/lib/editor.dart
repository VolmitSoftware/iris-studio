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
    String section = '',
    String part = '',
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
      if (tab != 'Resources' || path != file) viewError = '';
      tab = 'Resources';
      path = file;
      revealBranch = safeTrail.isNotEmpty;
      branchOffset = 0;
      pane = section.isNotEmpty ? section : trail.isNotEmpty ? 'Settings' : panes[Schemas.forPath(file)] ?? 'Design';
      waterOpen = file == pack.dimension && part == 'Water';
      if (part.isNotEmpty && !waterOpen) designPart = part;
      leadToFile();
      allKeys = true;
      referenceQuery = '';
      mobileMenu = false;
      crumbs
        ..clear()
        ..addAll(safeTrail);
      filter = selectedKey = query = message =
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
    openResource(file, trail: trail.take(parent).toList(), section: 'Settings');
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
    settingTitle(link.trail),
    () => locate(link.from, link.trail),
  );

  Widget _linkRow(String name, String file, String detail, void Function()? open, {bool missing = false}) => _Press(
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
            label(detail, size: 11, muted: true),
          ], gap: 1),
        ),
        if (missing) label('Missing', size: 12, color: paint.problem),
      ],
    ),
  );

  /// Leaves the group of settings that is shown.
  void up() {
    if (crumbs.isEmpty) return;
    setState(() {
      expanded.remove(jsonEncode(crumbs));
      selectedKey = '${crumbs.removeLast()}';
      filter = '';
      revealBranch = true;
    });
  }

  /// Goes to what was shown before, or to the map when there is nothing.
  void goBack() {
    if (!visits.move(this, -1)) goTo(mapView);
  }

  Widget workspace(double w, double h) {
    return switch (tab) {
      'Maps' => onMap ? worldMap(w, h) : worldRegion(w, h),
      'Resources' when editors.length > 1 && h > 335 => stack([
        editorTabs(w),
        rule(),
        resource(w, h - _editorRow),
      ], gap: 0),
      'Resources' => resource(w, h),
      'Objects' => objectWall(w, h),
      'Noise' => noiseDesk(w, h),
      'Mods' => modList(w, h),
      'List' => kindPage(w, h),
      'Iris' => irisContent(w, h),
      historyPage => versions(w, h),
      exportPage => exportContent(w, h),
      linkedPage when host.folders != null => folderPage(w, h),
      _ => overview(w, h),
    };
  }

  Widget resource(double w, double h) {
    final bytes = pack.files[path];
    if (bytes == null) return opens(path) ? modPage(w, h) : overview(w, h);
    final _Document? open = path.endsWith('.json') ? document : null;
    final dynamic doc = open?.value;
    final String? parseError = open?.problem;
    final isJson = path.endsWith('.json') && parseError == null;
    final bool pictured = path.endsWith('.iob') || path.endsWith('.png') || isJson && (doc is Json || isSampled(fileType));
    final compact = w < 615;
    final sections = <String>[
      if (pictured || !path.endsWith('.json')) 'Design',
      if (!inWater) ...<String>[
        if (isJson) 'Settings',
        if (path.endsWith('.json')) 'Source',
        'Uses',
      ],
    ];
    final current = pane == 'Selection' && sections.contains('Source')
        ? 'Source'
        : sections.contains(pane)
        ? pane
        : sections.first;
    return stack([
      _resourceHeader(w, sections, current, compact: compact, detaches: pictured && (current == 'Design' || current == 'Settings')),
      rule(),
      if (compact && sections.length > 1) _sectionTabs(w, sections, current),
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
        if (current == 'Uses') return uses(height);
        if (current == 'Settings') return settingsArea(properties(w, height, doc, preview: pictured && !previewDetached));
        return design(w, height);
      })(h - _editorRow - (compact && sections.length > 1 ? 32 : 0)),
    ], gap: 0);
  }

  Widget _sectionTool(String name, String current, double height, double? padding) => tool(
    name,
    () => setState(() => pane = panes[fileType] = name),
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
    required bool detaches,
  }) => part((
    index, path, compact ? '' : sections.join(), current, detaches, previewDetached, inWater,
  ), () => Container(
    height: _editorHeader,
    color: paint.panel,
    padding: const EdgeInsets.symmetric(horizontal: 6),
    child: Row(
      spacing: 6,
      children: [
        tool('Back', goBack, icon: ArcaneIcon.arrowLeft),
        fileIcon(openTab),
        Expanded(
          child: Tooltip(
            message: called(openTab),
            child: nameLabel(openTab, bold: true),
          ),
        ),
        if (!compact && sections.length > 1)
          for (final String name in sections) _sectionTool(name, current, _editorHeader, null),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (previewDetached)
              tool('Dock Preview', () => dock(previewKey), icon: ArcaneIcon.panelRight)
            else if (detaches)
              detachTool('Preview'),
            if (!inWater && fileMenu(path).isNotEmpty)
              _MenuTool('More', ArcaneIcon.ellipsis, items: fileMenu(path)),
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
    final Set<String> direct = <String>{for (final Link link in index.usedBy[path] ?? const <Link>[]) link.from};
    final List<String> structures = <String>[
      for (final String file in index.structuresWith(path))
        if (!direct.contains(file) && words.every('$file ${called(file)}'.toLowerCase().contains)) file,
    ];
    Widget title(String name, int count) => Container(
      height: _entryRow - 2,
      alignment: Alignment.bottomLeft,
      padding: const EdgeInsets.fromLTRB(6, 0, 0, 7),
      child: label('$name   $count', bold: true),
    );
    final List<Widget Function()> rows = <Widget Function()>[
      () => title('Used by', incoming.length),
      for (final Link link in incoming) () => linkRow(link),
      if (structures.isNotEmpty) () => title('Also in structures', structures.length),
      for (final String file in structures)
        () => _linkRow('Open ${called(file)}', file, capital(nameOf(file).kind.noun), () => openResource(file)),
      () => title('Uses', outgoing.length),
      for (final Link link in outgoing) () => _use(link),
    ];
    return stack(<Widget>[
      inset(
        searchBox('Filter uses', referenceQuery, (String text) => setState(() => referenceQuery = text)),
        x: 10,
        y: 6,
      ),
      ListView.builder(
        key: ValueKey<(String, String)>((path, referenceQuery)),
        itemExtent: _entryRow,
        itemCount: rows.length,
        height: math.max(_entryRow, h - 44),
        itemBuilder: (_, int i) => inset(rows[i](), x: 10, y: 1),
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
          settingTitle(link.trail),
          exists ? () => openResource(link.to) : null,
          missing: !exists,
        ),
      ),
      if (!exists && index.broken.containsValue(link))
        tool('Repair', () => repairReference(link), tip: 'Repair ${called(link.to)}'),
      tool('Edit ${settingTitle(link.trail)}', () => locate(path, link.trail), icon: ArcaneIcon.slidersHorizontal),
    ]);
  }
}
