part of 'studio.dart';

const double _issueRow = 46;

/// What the page about the state of the project shows.
class _HealthState {
  String list = '', term = '';
  bool ignored = false;

  /// The issues whose places are open, by what they say.
  final Set<String> open = <String>{};
}

/// The page with everything that is wrong or worth to know about the open project.
extension _Overview on _Studio {
  static const String _issues = 'Issues', _unused = 'Unused files';

  /// Shows the issues, or only the one that says [text] with its places.
  void showIssues([String text = '']) {
    health = _HealthState()
      ..term = text
      ..open.add(text);
    navigate(overviewPage);
  }

  Widget overview(double w, double h) {
    final (:int errors, :int warnings) = issues;
    final Map<String, Iterable<String>> notes = <String, Iterable<String>>{
      'Design observations': <String>{...index.designNotes, ...index.notes},
      'Block compatibility': index.compatibility,
      'Unlisted keys': <String>[
        for (final MapEntry<String, Set<String>> file in index.unrecognized.entries)
          for (final String key in file.value.map((String each) => each.split('/').last).toSet()) '${file.key}   $key',
      ],
    }..removeWhere((_, Iterable<String> entries) => entries.isEmpty);
    final List<String> unused = _unusedFiles();
    final Map<String, int> lists = <String, int>{
      _issues: errors + warnings,
      for (final MapEntry<String, Iterable<String>> note in notes.entries) note.key: note.value.length,
      if (unused.isNotEmpty) _unused: unused.length,
    };
    final String shown = lists.containsKey(health.list) ? health.list : _issues;
    final double body = math.max(1, h - 2 * _editorRow);
    return stack(<Widget>[
      placeHeader(overviewPage, tools: <Widget>[
        if (w >= 460) label('Minecraft ${assets.server?.minecraft ?? minecraftVersion}', size: 12, muted: true),
        if (official != null) commitControl(),
      ]),
      rule(),
      Container(
        height: _editorHeader,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        alignment: Alignment.centerLeft,
        child: tabLine(<Widget>[
          for (final MapEntry<String, int> list in lists.entries)
            tool('${list.key}   ${list.value}', () => setState(() => health = _HealthState()..list = list.key),
                active: list.key == shown, tab: true, height: _editorHeader, padding: 8),
        ]),
      ),
      rule(),
      switch (shown) {
        _issues => _issuePage(errors, warnings, body),
        _unused => _unusedPage(unused, body),
        _ => _notePage(groupIssues(notes[shown]!, index.placeOf, error: false), body),
      },
    ], gap: 0);
  }

  /// What nothing uses. The names of objects and pictures are looked for in every text of the pack, so these come a moment later.
  List<String> _unusedFiles() {
    final ResourceIndex of = index;
    final UnusedFiles? found = knownUnusedFiles(of);
    if (found == null) {
      unawaited(unusedFiles(of).then((_) {
        if (mounted && identical(of, index)) setState(() {});
      }));
      return of.detached;
    }
    return <String>[
      ...of.detached,
      ...found.paths.where((String path) => path.endsWith('.iob')),
      ...found.pictures,
    ]..sort();
  }

  /// A list of the page below the field that filters it.
  Widget _healthList(Widget Function(double h) rows, double h, {Widget? tools}) => inset(stack(<Widget>[
    SizedBox(
      height: 28,
      child: Row(spacing: 8, children: <Widget>[
        Expanded(child: searchBox('Filter results', health.term, (String text) => setState(() => health.term = text))),
        ?tools,
      ]),
    ),
    rows(math.max(_issueRow, h - 28 - 10 - 20)),
  ], gap: 10), x: 12, y: 10);

  Widget _issuePage(int errors, int warnings, double h) {
    final List<IssueGroup> engine = engineIssues, all = _warningsBeside(engine);
    final int ignored = all.where(_ignored).length;
    if (errors + warnings + ignored == 0) return inset(hint('No issues.'), x: 16, y: 14);
    final List<IssueGroup> rows = _matching(<IssueGroup>[
      ...engine,
      ...index.errorGroups,
      ...all.where((IssueGroup group) => health.ignored || !_ignored(group)),
    ], health.term);
    return _healthList(
      (double h) => rows.isEmpty
          ? hint(health.term.isEmpty ? 'No active issues.' : 'No matches.')
          : _issueList(ValueKey<Object>((health.term, health.ignored, ignored)), rows, h, beside: _withIgnore),
      h,
      tools: Row(mainAxisSize: MainAxisSize.min, spacing: 8, children: <Widget>[
        if (winWidth >= 600) label('${counted(errors, 'error')} · ${counted(warnings, 'warning')}', size: 12, muted: true),
        if (ignored > 0)
          tool(health.ignored ? 'Hide ignored' : 'Show ignored ($ignored)', () => setState(() => health.ignored = !health.ignored), active: health.ignored),
      ]),
    );
  }

  Widget _withIgnore(IssueGroup group, Widget row) {
    final bool ignored = _ignored(group);
    return Row(spacing: 5, children: <Widget>[
      issueIcon(group.error),
      Expanded(child: row),
      if (!group.error)
        tool(
          ignored ? 'Restore warning' : 'Ignore warning',
          () => setState(() => ignored ? ignoredWarnings.removeAll(group.issues) : ignoredWarnings.addAll(group.issues)),
          icon: ignored ? ArcaneIcon.undo2 : ArcaneIcon.eyeOff,
          tip: ignored ? 'Restore warning' : 'Ignore warning for this session',
        ),
    ]);
  }

  Widget _notePage(List<IssueGroup> groups, double h) {
    final List<IssueGroup> rows = _matching(groups, health.term);
    return _healthList(
      (double h) => rows.isEmpty ? hint('No matches.') : _issueList(ValueKey<Object>((health.list, health.term)), rows, h),
      h,
    );
  }

  Widget _unusedPage(List<String> files, double h) {
    final String query = health.term.trim().toLowerCase();
    final List<String> rows = <String>[
      for (final String file in files)
        if ('$file ${called(file)}'.toLowerCase().contains(query)) file,
    ];
    return _healthList(
      (double h) => rows.isEmpty
          ? hint('No matches.')
          : ListView.builder(
              key: ValueKey<String>(query),
              height: h,
              itemCount: rows.length,
              itemExtent: _issueRow,
              itemBuilder: (_, int i) => part((index, rows[i]), () => _unusedRow(rows[i])),
            ),
      h,
    );
  }

  Widget _unusedRow(String file) => ArcaneContextMenu(
    trigger: _Press(
      'Open ${called(file)}',
      () => openResource(file),
      fill: true,
      height: _issueRow - 2,
      padding: 8,
      child: Row(spacing: 9, children: <Widget>[
        filePicture(file, 32),
        Expanded(child: stack(<Widget>[nameLabel(file), label(nameOf(file).what, size: 11, muted: true)], gap: 1)),
      ]),
    ),
    items: fileMenu(file),
  );
}

/// The issues of the project, and the rows that open the place of each.
extension _Issues on _Studio {
  ({int errors, int warnings}) get issues {
    final List<IssueGroup> engine = engineIssues;
    return (
      errors: engine.length + index.errorGroups.length,
      warnings: _warningsBeside(engine).where((IssueGroup group) => !_ignored(group)).length,
    );
  }

  /// The warnings of the checks, without the places where Iris itself has an error.
  List<IssueGroup> _warningsBeside(List<IssueGroup> engine) {
    final Set<String> files = <String>{for (final IssueGroup group in engine) ...group.files};
    if (files.isEmpty) return index.warningGroups;
    String placed(String issue) => switch (index.placeOf(issue)) {
      null => issue,
      final SettingLocation at => '${at.file} ${trailLabel(at.trail)}',
    };
    final Set<String> refused = <String>{for (final IssueGroup group in engine) ...group.issues.map(placed)};
    return <IssueGroup>[
      for (final IssueGroup group in index.warningGroups)
        if (!group.files.any(files.contains))
          group
        else
          ...groupIssues(group.issues.where((String issue) => !refused.contains(placed(issue))), index.placeOf, error: false),
    ];
  }

  bool _ignored(IssueGroup group) => group.issues.every(ignoredWarnings.contains);

  Widget issueIndicator() {
    final (:int errors, warnings: int count) = issues;
    if (errors == 0 && count == 0) return const SizedBox.shrink();
    return _Press('Project issues', showIssues,
      tip: '${counted(errors, 'error')} · ${counted(count, 'warning')}',
      padding: 6,
      child: issueIcon(errors != 0),
    );
  }

  Widget issueIcon(bool error) => Icon.catalogue(
    error ? ArcaneIcon.octagonAlert : ArcaneIcon.triangleAlert,
    size: IconSize.sm,
    tint: error ? paint.problem : paint.warning,
  );

  /// What an issue says, with names for files. A setting in front keeps its letters.
  String sentence(String text) {
    final String named = readable(text);
    return named.startsWith(RegExp(r'[a-z]+[A-Z.\[]')) ? named : capital(named);
  }

  /// The place that [issue] is about and what is wrong there, with names for files.
  ({String place, String text}) _issueText(String issue) {
    final SettingLocation? at = index.placeOf(issue);
    if (at == null) return (place: '', text: sentence(issue));
    final ({String text, List<Object> trail}) parts = issueParts(issue, at.file, at.trail);
    return (
      place: <String>[nameOf(at.file).full, if (parts.trail.isNotEmpty) settingTitle(parts.trail)].join('   ·   '),
      text: sentence(parts.text),
    );
  }

  /// What [groups] have of [term], with the places that match it.
  List<IssueGroup> _matching(List<IssueGroup> groups, String term) {
    final String query = term.trim().toLowerCase();
    if (query.isEmpty) return groups;
    final List<IssueGroup> found = <IssueGroup>[];
    for (final IssueGroup group in groups) {
      if ('${group.text} ${readable(group.text)}'.toLowerCase().contains(query)) {
        found.add(group);
        continue;
      }
      final List<String> places = <String>[
        for (final String issue in group.issues)
          if ('$issue ${_issueText(issue).place}'.toLowerCase().contains(query)) issue,
      ];
      if (places.isNotEmpty) found.add((text: group.text, error: group.error, issues: places, files: <String>{for (final String issue in places) ?index.placeOf(issue)?.file}));
    }
    return found;
  }

  /// [groups] as rows. One of several places shows them below when it is open.
  Widget _issueList(Key key, List<IssueGroup> groups, double height, {Widget Function(IssueGroup group, Widget row)? beside}) {
    final Set<String> open = health.open;
    final List<(IssueGroup, String?)> rows = <(IssueGroup, String?)>[
      for (final IssueGroup group in groups) ...<(IssueGroup, String?)>[
        (group, null),
        if (group.issues.length > 1 && open.contains(group.text))
          for (final String issue in group.issues) (group, issue),
      ],
    ];
    return ListView.builder(
      key: key,
      height: height,
      itemCount: rows.length,
      itemExtent: _issueRow,
      itemBuilder: (_, int i) {
        final (IssueGroup group, String? issue) = rows[i];
        if (issue != null) return Padding(padding: const EdgeInsets.only(left: 30), child: _placeRow(issue));
        final Widget row = issueRow(group, open: open.contains(group.text), toggle: () => setState(() {
          if (!open.remove(group.text)) open.add(group.text);
        }));
        return beside?.call(group, row) ?? row;
      },
    );
  }

  /// What [group] says. Several places open below it, or on the page of the issues.
  Widget issueRow(IssueGroup group, {bool open = false, void Function()? toggle}) {
    if (group.issues.length == 1) return healthRow(group.issues.single);
    final String text = sentence(group.text), places = counted(group.issues.length, 'place');
    final String where = group.files.length == 1 ? '$places in ${called(group.files.single)}' : '$places in ${group.files.length} files';
    return _repairable(group.issues.first, _Press(
      'All places of $text',
      toggle ?? () => showIssues(group.text),
      tip: '$text\n$where',
      fill: true,
      height: _issueRow - 2,
      padding: 8,
      child: Row(spacing: 9, children: <Widget>[
        toggle != null && open ? ArcaneIcon.chevronDown(size: IconSize.sm) : ArcaneIcon.chevronRight(size: IconSize.sm),
        Expanded(child: stack(<Widget>[label(text), label(where, size: 11, muted: true)], gap: 1)),
      ]),
    ));
  }

  /// One place of an issue that others share.
  Widget _placeRow(String issue) {
    final SettingLocation at = index.placeOf(issue)!;
    final String setting = settingTitle(issueParts(issue, at.file, at.trail).trail);
    return _Press(
      '${called(at.file)}. $setting',
      () => _openIssue(issue),
      fill: true,
      height: _issueRow - 2,
      padding: 8,
      child: Row(spacing: 9, children: <Widget>[
        fileIcon(at.file),
        Expanded(child: stack(<Widget>[nameLabel(at.file), if (setting.isNotEmpty) label(setting, size: 11, muted: true)], gap: 1)),
      ]),
    );
  }

  void _openIssue(String issue) {
    final SettingLocation? at = index.placeOf(issue);
    if (at == null) {
      panel('Issue', (double w, double h) => label(_issueText(issue).text, wrap: true, selectable: true), fits: true);
      return;
    }
    closePanel();
    if (index.heightIssues[issue] case final String dimension) {
      editBuildLimits(dimension);
    } else {
      locate(at.file, at.trail);
    }
  }

  Widget healthRow(String issue) {
    final SettingLocation? at = index.placeOf(issue);
    final (:String place, :String text) = _issueText(issue);
    final String whole = place.isEmpty ? text : '$place\n$text';
    return _repairable(issue, _Press(
      whole.replaceFirst('\n', '. '),
      () => _openIssue(issue),
      tip: whole,
      fill: true,
      height: _issueRow - 2,
      padding: 8,
      child: Row(spacing: 9, children: <Widget>[
        if (at == null) ArcaneIcon.info(size: IconSize.sm) else fileIcon(at.file),
        Expanded(
          child: stack(<Widget>[
            label(text),
            if (place.isNotEmpty) label(place, size: 11, muted: true),
          ], gap: 1),
        ),
      ]),
    ));
  }

  Widget _repairable(String issue, Widget row) => switch (index.broken[issue]) {
    null => row,
    final Link link => Row(
      children: <Widget>[
        Expanded(child: row),
        tool('Repair', () => repairReference(link), tip: 'Repair ${called(link.to)}'),
      ],
    ),
  };

  void repairReference(Link issue) {
    final source = index;
    final matches = source.matchingIssues(issue);
    final targets = source.targets(issue.type).toList();
    var all = false;
    String? replacement;
    void review() => panel('Repair reference', (w, h) {
      final edits = all ? matches : [issue];
      return form(h, <Widget>[
        heading('Missing ${typeNoun(Schemas.forPath(issue.to))}'),
        Row(spacing: 8, children: <Widget>[fileIcon(issue.to), Expanded(child: nameLabel(issue.to))]),
        if (matches.length > 1)
          Checkbox(
            label: 'Update all ${matches.length} matching references',
            value: all,
            onChanged: (v) => setState(() => all = v),
          ),
        group('Used by', flush: true),
        for (final Link link in edits.take(12))
          label('${called(link.from)}   ·   ${settingTitle(link.trail)}', wrap: true),
        if (edits.length > 12)
          hint('And ${counted(edits.length - 12, 'more reference')}'),
        rule(),
        if (replacement != null) ...[
          group('Replacement', flush: true),
          Row(spacing: 8, children: <Widget>[filePicture(replacement!, 32), Expanded(child: nameLabel(replacement!))]),
        ],
      ], <Widget>[
        if (replacement != null)
          action('Apply replacement', () {
            closePanel();
            if (pack != source.pack) {
              setState(
                () => message =
                    'The draft changed. Review the current issues.',
              );
              return;
            }
            final next = source.repair(issue, replacement!, all: all);
            change(() => history!.edit(next));
          }, primary: true),
        if (targets.isNotEmpty)
          action(
            'Choose replacement',
            () => selectAsset(
              'Replacement resource',
              targets,
              replacement ?? '',
              (file) {
                replacement = file;
                review();
              },
            ),
            primary: replacement == null,
          ),
        action(
          'Create missing resource',
          () => restoreFile(issue.to),
        ),
        action('Cancel', closePanel),
      ], gap: 9);
    }, fits: true);
    review();
  }
}
