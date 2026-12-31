part of 'studio.dart';

extension _ExportEditor on _Studio {
  Widget exportContent(double w, double h) {
    final bool ready = index.errorGroups.isEmpty;
    return placePage(exportPage, stack(<Widget>[
      if (!ready)
        Row(spacing: 8, children: <Widget>[
          issueIcon(true),
          label(counted(index.errorGroups.length, 'error')),
          action('Show errors', showIssues),
        ]),
      bar(<Widget>[
        action('Save ZIP', ready ? saveZip : null, primary: true),
        if (host.canExportFolder) action('Export pack folder', ready ? saveFolder : null),
        action('Git handoff', ready ? gitExport : null),
      ]),
      folderOptions(),
      if (host.hasEngine)
        nativeExports(ready)
      else
        hint('Compile .iris files and Minecraft datapacks in Iris Studio desktop.'),
    ]), h);
  }

  void saveZip() => run(() async {
    final Pack source = await exported();
    final String name = '${source.key}.zip';
    if (await saveArchive(name, source)) message = 'Exported $name';
  });

  void saveFolder() => run(() async {
    final Pack source = await exported();
    if (await host.exportFolder(source)) message = 'Exported ${source.key}/';
  });

  void gitExport() => run(() async {
    final Pack source = await exported();
    if (!mounted) return;
    panel('Git handoff', (double w, double h) => stack(<Widget>[
      hint('${source.key}.bundle   ·   ${counted(source.files.length, 'file')}   ·   branch main'),
      label('git clone ${source.key}.bundle ${source.key}', mono: true, selectable: true, wrap: true),
      bar(<Widget>[
        action('Save Git bundle', busy ? null : () => run(() async {
          if (await host.save('${source.key}.bundle', gitHandoff(source)) && mounted) closePanel();
        }), primary: true),
        action('Cancel', closePanel),
      ]),
    ]), fits: true);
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
          ArcaneScrollArea(
            key: const ValueKey<String>('export-review'),
            maxHeight: math.max(1, h - foot - 12),
            child: stack(<Widget>[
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
      }, fits: true);
    });
  }
}
