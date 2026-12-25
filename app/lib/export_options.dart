part of 'studio.dart';

/// Rows that a long list shows at first, and adds each time.
const int _moreRows = 24;

/// Opens and closes a list that is below it, and says how much is in there.
Widget _listButton(String name, String text, bool open, void Function() onTap) => _Press(
  name,
  onTap,
  active: open,
  height: 24,
  padding: 6,
  child: Row(mainAxisSize: MainAxisSize.min, spacing: 5, children: <Widget>[
    label(text, size: 12, muted: true),
    (open ? ArcaneIcon.chevronDown : ArcaneIcon.chevronRight)(size: IconSize.xs),
  ]),
);

/// The option to leave out what [unusedFiles] finds, with the list of it.
class _UnusedOption extends StatefulWidget {
  final _Studio app;
  final ResourceIndex index;
  final bool value;
  const _UnusedOption(this.app, this.index, this.value);
  @override
  State<_UnusedOption> createState() => _UnusedOptionState();
}

class _UnusedOptionState extends State<_UnusedOption> {
  UnusedFiles? _found;
  bool _open = false;

  @override
  void initState() {
    super.initState();
    if (widget.value) unawaited(_find());
  }

  @override
  void didUpdateWidget(_UnusedOption old) {
    super.didUpdateWidget(old);
    if (widget.value && !(old.value && identical(old.index, widget.index))) unawaited(_find());
  }

  Future<void> _find() async {
    final ResourceIndex index = widget.index;
    final UnusedFiles found = await unusedFiles(index);
    if (mounted && identical(index, widget.index)) setState(() => _found = found);
  }

  @override
  Widget build(BuildContext context) {
    final _Studio app = widget.app;
    final UnusedFiles? found = widget.value ? _found : null;
    return stack(<Widget>[
      bar(<Widget>[
        _switch(
          label: 'Remove unused files',
          value: widget.value,
          onChanged: (bool value) => app.setExport(app.exportOptions.copyWith(removeUnused: value)),
        ),
        if (found != null)
          if (found.paths.isEmpty)
            hint('No unused files')
          else
            _listButton(
              'Unused files',
              '${counted(found.paths.length, 'file')}  ·  ${fileSize(found.bytes)}',
              _open,
              () => setState(() => _open = !_open),
            ),
      ]),
      if (_open && found != null)
        _MoreRows(found.paths.length, (int row) => _fileRow(app, found.paths[row])),
    ], gap: 4);
  }
}

/// A file of the pack by name. A click opens it.
Widget _fileRow(_Studio app, String file) => _Press(
  'Open ${app.called(file)}',
  () {
    app.closePanel();
    app.openResource(file);
  },
  fill: true,
  tip: app.readable(file),
  padding: 8,
  child: Row(spacing: 8, children: <Widget>[app.fileIcon(file), Expanded(child: app.nameLabel(file))]),
);

/// The [first] of [count] rows, with a button for more.
class _MoreRows extends StatefulWidget {
  final int count, first;
  final double indent;
  final Widget Function(int row) row;
  const _MoreRows(this.count, this.row, {this.first = _moreRows, this.indent = 12});
  @override
  State<_MoreRows> createState() => _MoreRowsState();
}

class _MoreRowsState extends State<_MoreRows> {
  late int _shown = widget.first;

  @override
  Widget build(BuildContext context) {
    final int left = widget.count - _shown;
    return Padding(
      padding: EdgeInsets.only(left: widget.indent),
      child: stack(<Widget>[
        for (int row = 0; row < math.min(_shown, widget.count); row++) widget.row(row),
        if (left > 0)
          Align(
            alignment: Alignment.centerLeft,
            child: action('Show ${math.min(left, _moreRows)} more', () => setState(() => _shown += _moreRows), quiet: true),
          ),
      ], gap: 0),
    );
  }
}

/// What a datapack does differently, by topic. Each limit opens what Iris says about it, file by file.
class _Limits extends StatefulWidget {
  final _Studio app;
  final Map<String, List<ExportLimit>> limits;
  const _Limits(this.app, this.limits);
  @override
  State<_Limits> createState() => _LimitsState();
}

class _LimitsState extends State<_Limits> {
  final Set<ExportLimit> _open = <ExportLimit>{};
  final Map<ExportLimit, LimitNotes> _notes = <ExportLimit, LimitNotes>{};

  @override
  Widget build(BuildContext context) => stack(<Widget>[
    for (final MapEntry<String, List<ExportLimit>> topic in widget.limits.entries)
      stack(<Widget>[
        label(topic.key, bold: true),
        for (final ExportLimit limit in topic.value) _limit(limit),
      ], gap: 2),
  ], gap: 14);

  Widget _limit(ExportLimit limit) {
    final (:List<String> shared, :List<LimitNote> notes) = _notes[limit] ??= limitNotes(
      limit.places,
      widget.app.pack.files.containsKey,
    );
    final int files = notes.where((LimitNote note) => note.file).length;
    final int messages = notes.fold(shared.length, (int sum, LimitNote note) => sum + note.messages.length);
    final bool open = _open.contains(limit);
    return stack(<Widget>[
      Row(spacing: 8, children: <Widget>[
        Expanded(child: label(limit.text, wrap: true, selectable: true)),
        if (notes.isEmpty)
          const SizedBox(height: 24)
        else
          _listButton(
            'Details of ${limit.text}',
            <String>[
              if (files > 0) counted(files, 'file'),
              if (messages > files) counted(messages, 'message'),
            ].join('  ·  '),
            open,
            () => setState(() => open ? _open.remove(limit) : _open.add(limit)),
          ),
      ]),
      if (open) ...<Widget>[
        if (shared.isNotEmpty) _messages(shared, 20),
        _MoreRows(notes.length, (int row) => _note(notes[row])),
      ],
    ], gap: 2);
  }

  Widget _note(LimitNote note) => stack(<Widget>[
    if (note.file)
      _fileRow(widget.app, note.place)
    else if (note.place.isNotEmpty)
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        child: label(note.place, wrap: true, selectable: true),
      ),
    if (note.messages.isNotEmpty) _messages(note.messages, note.place.isEmpty ? 8 : 32),
  ], gap: 0);

  Widget _messages(List<String> messages, double indent) => _MoreRows(
    messages.length,
    (int row) => Padding(
      padding: const EdgeInsets.only(right: 8, bottom: 5),
      child: label(widget.app.readable(messages[row]), size: 12, muted: true, wrap: true, selectable: true),
    ),
    first: 4,
    indent: indent,
  );
}

extension _ExportOptions on _Studio {
  void setExport(ExportOptions next) => setState(() => exportOptions = next);

  /// The files of an export as the options change them. Without a [kind] it is a folder to go on editing.
  Future<Pack> exported([ExportKind? kind]) => exportFiles(
    index,
    exportOptions,
    schemas: kind == null ? widget.schemas : null,
    compiled: kind == ExportKind.package,
  );

  Widget unusedOption() => _UnusedOption(this, index, exportOptions.removeUnused);

  Widget folderOptions() => stack(<Widget>[
    _switch(
      label: 'VSCode and Zed files',
      value: exportOptions.editorFiles,
      onChanged: (bool value) => setExport(exportOptions.copyWith(editorFiles: value)),
    ),
    unusedOption(),
  ], gap: 8);

  Object get _limitKey => (exportOptions.version, exportOptions.mode, exportOptions.objects);

  /// What Iris said about the datapack with these options, if it was asked.
  ExportResult? get knownLimits => limitChecks[pack]?[_limitKey];

  /// Asks Iris what the datapack will do differently, once for a pack and its options.
  void checkLimits() {
    if (generating) cancelGeneration();
    if (knownLimits != null) return;
    final Pack source = pack;
    final Object key = _limitKey;
    final ExportRequest request = ExportRequest(
      ExportKind.limits,
      exportOptions.copyWith(namespace: const ExportOptions().namespace),
    );
    unawaited(generateView<ExportResult>(
      (Report report) {
        report('Checking the datapack');
        return host.prepareExport(source, request, report: report);
      },
      (ExportResult result) => (limitChecks[source] ??= <Object, ExportResult>{})[key] = result,
    ));
  }

  Widget limitsReport() {
    final ExportResult? known = knownLimits;
    return stack(<Widget>[
      heading('Different from Iris'),
      if (known == null)
        if (generating)
          hint('$activity   ·   ${watch.elapsed.inSeconds}s')
        else ...<Widget>[
          if (viewError.isNotEmpty) label(viewError, color: paint.problem, wrap: true, selectable: true),
          bar(<Widget>[action('Check again', checkLimits)]),
        ]
      else ...<Widget>[
        for (final String error in known.errors) label(readable(error), color: paint.problem, wrap: true, selectable: true),
        if (known.errors.isEmpty && known.limits.isEmpty) hint('None'),
        if (known.limits.isNotEmpty) _Limits(this, known.limits),
        if (known.errors.isEmpty) hint('Objects and loot are checked during the build.'),
      ],
    ], gap: 9);
  }
}
