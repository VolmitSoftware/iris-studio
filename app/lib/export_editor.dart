part of 'studio.dart';

const double _issueRow = 46;

extension _ExportEditor on _Studio {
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
    return _Press('Project issues', reviewIssues,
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

  void reviewIssues([String term = '']) {
    var showIgnored = false;
    final Set<String> open = <String>{term};
    panel('Project issues', (w, h) {
      final List<IssueGroup> engine = engineIssues, warnings = _warningsBeside(engine);
      final int errors = engine.length + index.errorGroups.length;
      final int ignored = warnings.where(_ignored).length;
      final List<IssueGroup> rows = _matching(<IssueGroup>[
        ...engine,
        ...index.errorGroups,
        ...warnings.where((IssueGroup group) => showIgnored || !_ignored(group)),
      ], term);
      return stack([
        searchBox('Filter results', term, (s) => setPanel(() => term = s)),
        bar([
          label('${counted(errors, 'error')} · ${counted(warnings.length - ignored, 'warning')}'),
          if (ignored > 0)
            tool(showIgnored ? 'Hide ignored' : 'Show ignored ($ignored)',
              () => setPanel(() => showIgnored = !showIgnored)),
        ]),
        if (rows.isEmpty)
          hint(term.isEmpty ? 'No active issues.' : 'No matching issues.')
        else
          _issueList(ValueKey((term, showIgnored, ignored)), rows, open, math.max(32, h - 112), beside: (IssueGroup group, Widget row) {
            final bool ignored = _ignored(group);
            return Row(spacing: 5, children: [
              issueIcon(group.error),
              Expanded(child: row),
              if (!group.error)
                tool(ignored ? 'Restore warning' : 'Ignore warning', () => setState(() {
                  ignored ? ignoredWarnings.removeAll(group.issues) : ignoredWarnings.addAll(group.issues);
                }), icon: ignored ? ArcaneIcon.undo2 : ArcaneIcon.eyeOff,
                  tip: ignored ? 'Restore warning' : 'Ignore warning for this session'),
            ]);
          }),
      ]);
    });
  }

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

  /// [groups] as rows. One of several places shows them below when it is in [open].
  Widget _issueList(Key key, List<IssueGroup> groups, Set<String> open, double height, {Widget Function(IssueGroup group, Widget row)? beside}) {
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
        final Widget row = issueRow(group, open: open.contains(group.text), toggle: () => setPanel(() {
          if (!open.remove(group.text)) open.add(group.text);
        }));
        return beside?.call(group, row) ?? row;
      },
    );
  }

  /// What [group] says. Several places open below it, or in the issues of the project.
  Widget issueRow(IssueGroup group, {bool open = false, void Function()? toggle}) {
    if (group.issues.length == 1) return healthRow(group.issues.single);
    final String text = sentence(group.text), places = counted(group.issues.length, 'place');
    final String where = group.files.length == 1 ? '$places in ${called(group.files.single)}' : '$places in ${group.files.length} files';
    return _repairable(group.issues.first, _Press(
      'All places of $text',
      toggle ?? () => reviewIssues(group.text),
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
      panel('Issue', (double w, double h) => scroll(label(_issueText(issue).text, wrap: true, selectable: true), h));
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
      return scroll(
        stack([
          heading('Missing ${typeNoun(Schemas.forPath(issue.to))}'),
          Row(spacing: 8, children: <Widget>[fileIcon(issue.to), Expanded(child: nameLabel(issue.to))]),
          if (matches.length > 1)
            Checkbox(
              label: 'Update all ${matches.length} matching references',
              value: all,
              onChanged: (v) => setState(() => all = v),
            ),
          group('Used by'),
          for (final Link link in edits.take(12))
            label('${called(link.from)}   ·   ${settingTitle(link.trail)}', wrap: true),
          if (edits.length > 12)
            hint('And ${counted(edits.length - 12, 'more reference')}'),
          rule(),
          if (replacement != null) ...[
            group('Replacement'),
            Row(spacing: 8, children: <Widget>[filePicture(replacement!, 32), Expanded(child: nameLabel(replacement!))]),
          ],
          bar([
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
          ]),
        ], gap: 9),
        h,
      );
    });
    review();
  }

  void reviewHealth(String title, Iterable<String> entries) {
    String term = '';
    final Set<String> open = <String>{};
    final List<IssueGroup> groups = groupIssues(entries, index.placeOf, error: false);
    panel(title, (w, h) {
      final List<IssueGroup> matches = _matching(groups, term);
      return stack([
        searchBox('Filter results', term, (s) => setPanel(() => term = s)),
        hint(matches.isEmpty ? 'No matching issues.' : counted(matches.length, 'result')),
        if (matches.isNotEmpty) _issueList(ValueKey('health-$term'), matches, open, math.max(32, h - 103)),
      ]);
    });
  }

  void gitExport() => run(() async {
    final Pack source = await exported();
    if (!mounted) return;
    panel(
      'Git handoff',
      (w, h) => scroll(
        stack([
          heading('${source.key}.bundle'),
          hint(
            'Create a local Git bundle with ${counted(source.files.length, 'file')} at the repository root. It contains one snapshot on main, committed as Iris Studio <studio@localhost>. Draft history stays on this device.',
          ),
          label(
            'git clone ${source.key}.bundle ${source.key}',
            mono: true,
            selectable: true,
            wrap: true,
          ),
          hint(
            'Run this command in the download folder to create a new working copy. No remote service is contacted.',
          ),
          bar([
            action(
              'Save Git bundle',
              busy
                  ? null
                  : () => run(() async {
                      final bytes = gitHandoff(source);
                      if (await host.save('${source.key}.bundle', bytes) &&
                          mounted) {
                        closePanel();
                      }
                    }),
              primary: true,
            ),
            action('Cancel', closePanel),
          ]),
        ]),
        h,
      ),
    );
  });

  Widget nativeExports(bool ready) => stack([
    rule(),
    heading('Build with Iris'),
    bar([
      action(
        'Validate with Iris',
        generating
            ? null
            : () => buildExport(const ExportRequest(ExportKind.validate)),
      ),
      action(
        'Compile .iris',
        !ready || generating ? null : compilePanel,
      ),
      action(
        'Minecraft datapack',
        !ready || generating ? null : datapackPanel,
      ),
    ]),
    if (viewError.isNotEmpty) problemLine(viewError, viewProblem),
  ]);

  void regionScreenshot() {
    final session = explorer ??= LiveRegion(host, refresh, sketches);
    panel('Region screenshot', (width, height) {
      session.follow(pack, seed, cx, cz, link: previewLink);
      final input = session.input!;
      final region = 'r.${input.x ~/ 32}.${input.z ~/ 32}';
      final area = session.area;
      final String? error = session.error;
      final double trouble = error == null || area == null ? 0 : problemHeight(error, session.problem, height - 132) + 12;
      final size = math.max(96.0, height - 132 - trouble);
      return stack([
        bar([
          label(region, bold: true),
          hint('Seed ${input.seed}   ·   512 × 512 blocks'),
          hint(session.status),
          if (error != null)
            action('Retry', () => setState(() => session.follow(
              pack, seed, cx, cz, link: previewLink, force: true,
            ))),
        ]),
        if (error != null) problemLine(error, session.problem, room: area == null ? size : trouble - 12),
        if (area == null && error == null)
          _RegionLoader(session.status, size)
        else if (area != null)
          _TerrainView(
            area: area,
            atlas: widget.atlas,
            height: size,
            caption: '',
            live: session,
            example: false,
            close: closePanel,
            save: saveAs('${input.pack.key}-${input.seed}-$region'),
          ),
      ]);
    });
  }

  /// A build panel with its [options] above the buttons that start the build.
  void buildPanel(String name, ExportKind kind, List<Widget> Function() options, {double? height}) => panel(name, (double w, double h) {
    final bool ready = kind == ExportKind.package || exportOptions.valid;
    return stack(<Widget>[
      scroll(stack(options()), math.max(1, h - 40), id: 'build-options'),
      bar(<Widget>[
        action('Build and review', ready ? () => buildExport(ExportRequest(kind, exportOptions)) : null, primary: true),
        action('Cancel', closePanel),
      ]),
    ]);
  }, height: height);

  void compilePanel() => buildPanel('Compile .iris', ExportKind.package, height: 340, () => <Widget>[
    _switch(
      label: 'Minify JSON',
      value: exportOptions.minify,
      onChanged: (bool value) => setExport(exportOptions.copyWith(minify: value)),
    ),
    _switch(
      label: 'Hide object names',
      value: exportOptions.hideObjects,
      onChanged: (bool value) => setExport(exportOptions.copyWith(hideObjects: value)),
    ),
    unusedOption(),
  ]);

  void datapackPanel() {
    void choose(ExportOptions next) {
      setExport(next);
      checkLimits();
    }

    buildPanel('Minecraft datapack', ExportKind.datapack, () => <Widget>[
      group('Target version', flush: true),
      bar(<Widget>[
        for (final String version in exportTargets.reversed)
          tool(
            version,
            () => choose(exportOptions.copyWith(version: version)),
            active: version == exportOptions.version,
          ),
      ]),
      group('World type', flush: true),
      bar(<Widget>[
        for (final String mode in exportModes)
          tool(
            words(mode),
            () => choose(exportOptions.copyWith(mode: mode)),
            active: mode == exportOptions.mode,
          ),
      ]),
      TextInput(
        label: 'Namespace',
        value: exportOptions.namespace,
        onChanged: (String name) => setExport(exportOptions.copyWith(namespace: name)),
      ),
      if (!identifier.hasMatch(exportOptions.namespace))
        label('Use lowercase letters, numbers, underscores or hyphens.', color: paint.problem, size: 12, wrap: true),
      _switch(
        label: 'Include objects',
        value: exportOptions.objects,
        onChanged: (bool value) => choose(exportOptions.copyWith(objects: value)),
      ),
      unusedOption(),
      rule(),
      limitsReport(),
    ]);
    checkLimits();
  }

  void buildExport(ExportRequest request) {
    closePanel();
    final String key = pack.key, name = request.filename(key);
    generateView<ExportResult>((Report report) async {
      final Pack input = request.kind == ExportKind.validate ? pack : await exported(request.kind);
      return host.prepareExport(input, request, report: report);
    }, (ExportResult result) {
      final Uint8List? product = result.product;
      final List<String> errors = result.errors, warnings = result.warnings;
      final List<String> messages = <String>[...errors, ...warnings];
      int limit = _moreRows;
      panel('Iris report', (double w, double h) {
        final double foot = w < 430 ? 62 : 28;
        return stack(<Widget>[
          scroll(
            stack(<Widget>[
              heading(
                errors.isNotEmpty
                    ? 'Build stopped'
                    : product == null
                    ? 'Iris validation passed'
                    : name,
              ),
              if (product != null)
                hint('${counted(result.report['entries'] as int, 'archive entry', 'archive entries')}   ·   ${fileSize(product.length)}'),
              if (messages.isNotEmpty)
                hint('${counted(errors.length, 'error')}   ·   ${counted(warnings.length, 'warning')}'),
              for (final (int i, String line) in messages.take(limit).indexed)
                label(
                  readable(line),
                  color: i < errors.length ? paint.problem : null,
                  wrap: true,
                  selectable: true,
                  size: 12,
                ),
              if (messages.length > limit)
                action('Show more messages', () => setState(() => limit += _moreRows)),
              if (result.limits.isNotEmpty) ...<Widget>[
                rule(),
                heading('Different from Iris'),
                _Limits(this, result.limits),
              ],
            ]),
            math.max(1, h - foot - 12),
            id: 'export-review',
          ),
          bar(<Widget>[
            if (product != null)
              action(
                'Save $name',
                busy
                    ? null
                    : () => run(() async {
                        if (await host.save(name, product) && mounted) {
                          closePanel();
                        }
                      }),
                primary: true,
              ),
            action(
              'Save report',
              () => run(() async {
                await host.save('$key-report.json', encodeDocument(result.report));
              }),
            ),
            action('Close', closePanel),
          ]),
        ]);
      });
    });
  }
}
