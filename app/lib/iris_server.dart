part of 'studio.dart';

/// What is chosen in a list of files that another place changed.
abstract class _Review {
  final Set<String> selected = <String>{};
  String? compared;
  int shown = 10;
}

/// The changes on both sides of one server connection, for one revision of the draft.
class _ServerChanges extends _Review {
  final DirectSession client;
  final ServerCopy base;
  final Pack draft;
  final List<String> outgoing;
  ServerCopy? latest;
  ServerReview? review;
  bool applying = false, confirmed = false;
  _ServerChanges(this.client, this.base, this.draft, this.outgoing);
}

extension _Server on _Studio {
  _ServerChanges get _changes {
    final _ServerChanges? known = serverReview;
    if (known != null && known.client == session && known.base == serverCopy && known.draft == pack) return known;
    return serverReview = _ServerChanges(session!, serverCopy!, pack, journal.changed(serverCopy!.source, pack));
  }

  void _checkServer(_ServerChanges changes) => run(() async {
    unawaited(serverCatalog.refresh());
    final ServerCopy incoming = await changes.client.fetch();
    if (!mounted || serverReview != changes || pack != changes.draft) return;
    final ServerReview review = ServerReview(journal, changes.base.source, changes.draft, incoming.source);
    setState(() => changes
      ..applying = false
      ..latest = incoming
      ..review = review
      ..compared = review.conflicts.firstOrNull ?? review.paths.firstOrNull
      ..shown = 10
      ..selected.clear()
      ..selected.addAll(review.paths.where((String file) => !review.conflicts.contains(file))));
  });

  Widget serverChanges() {
    if (session == null || serverCopy == null) return _noServer(changesPage);
    final _ServerChanges changes = _changes;
    final DirectSession client = changes.client;
    final int count = changes.outgoing.length;
    final bool stale = changes.latest != null && changes.latest!.revision != changes.base.revision;
    return stack(<Widget>[
      heading(changesPage),
      label('${client.key}   ·   ${client.address}', wrap: true),
      label('Revision ${changes.base.revision.substring(0, 12)}   ·   ${counted(count, 'local change')}', wrap: true),
      if (!client.sameVersion)
        label('Iris ${client.version ?? "unknown"}   /   Studio $irisVersion', bold: true, wrap: true),
      if (client.writable && !client.sameVersion) hint('Apply needs the same version of Iris and Studio.'),
      if (assets.server?.registries.incomplete.join(', ') case final String plugins when plugins.isNotEmpty)
        label('Blocks not read   $plugins', wrap: true),
      bar(<Widget>[
        action(busy ? 'Checking…' : 'Check for updates', busy ? null : () => _checkServer(changes)),
        if (client.writable && count > 0)
          action('Review Apply', busy || !client.canApply || stale
              ? null
              : () => setState(() => changes
                  ..applying = true
                  ..confirmed = false
                  ..compared = changes.outgoing.first
                  ..shown = 12)),
      ]),
      if (serverReload case (final DirectSession last, final List<ReloadProblem> problems)
          when last == client && problems.isNotEmpty)
        ..._notReloaded(problems),
      if (changes.applying) ..._outgoing(changes) else if (changes.review != null) ..._incoming(changes),
    ]);
  }

  Widget _changeList(List<String> files, _Review changes, String Function(String file) what, {bool choose = false}) =>
      ListView.builder(
        itemCount: files.length,
        itemExtent: 32,
        height: math.min(224, 32.0 * files.length),
        itemBuilder: (_, int i) {
          final String file = files[i];
          void compare() => setState(() => changes
            ..compared = file
            ..shown = 10);
          final bool chosen = changes.selected.contains(file);
          final Widget row = rowItem(
            called(file),
            choose ? () => setState(() => chosen ? changes.selected.remove(file) : changes.selected.add(file)) : compare,
            text: nameOf(file).full,
            active: choose ? chosen : changes.compared == file,
            leading: choose && chosen ? ArcaneIcon.check(size: IconSize.sm) : fileIcon(file),
            trailing: label(what(file), size: 11),
          );
          return choose
              ? Row(children: <Widget>[
                  Expanded(child: row),
                  tool('Compare ${called(file)}', compare, icon: ArcaneIcon.gitCompare),
                ])
              : row;
        },
      );

  List<Widget> _outgoing(_ServerChanges changes) {
    final Pack draft = changes.draft, base = changes.base.source;
    final List<IssueGroup> issues = index.errorGroups;
    return <Widget>[
      rule(),
      group('Outgoing changes   ·   ${changes.outgoing.length}'),
      _changeList(changes.outgoing, changes, (String file) => !draft.files.containsKey(file)
          ? 'Delete'
          : base.files.containsKey(file) ? 'Replace' : 'Add'),
      if (changes.compared case final String file?) ...<Widget>[
        hint('Server → local draft'),
        ...comparisonDetails(file, base.files[file], draft.files[file], changes.shown,
            () => setState(() => changes.shown += 30)),
      ],
      rule(),
      if (issues.isNotEmpty || invalid.isNotEmpty) ...<Widget>[
        hint('Fix the project errors before applying.'),
        for (final IssueGroup issue in issues.take(6)) issueRow(issue),
      ] else ...<Widget>[
        hint('Iris keeps the previous pack in packs/.backups. An open studio world reloads.'),
        Checkbox(
          label: 'Replace these files on the server',
          value: changes.confirmed,
          onChanged: (bool value) {
            if (!busy) setState(() => changes.confirmed = value);
          },
        ),
      ],
      bar(<Widget>[
        action(
          busy ? 'Applying…' : 'Apply to server',
          busy || !changes.confirmed || issues.isNotEmpty || invalid.isNotEmpty ? null : () => _apply(changes),
          primary: true,
        ),
        action('Back', busy ? null : () => setState(() => changes.applying = false)),
      ]),
    ];
  }

  void _apply(_ServerChanges changes) => run(() async {
    final DirectSession client = changes.client;
    if (serverReview != changes || pack != changes.draft || client != session || changes.base != serverCopy) {
      throw const FormatException('The draft changed. Review it again.');
    }
    final (:ServerCopy copy, :String backup, :List<String>? hotload) =
        await client.apply(changes.base, changes.draft, journal);
    if (!mounted || session != client) return;
    setState(() {
      serverCopy = copy;
      serverReview = null;
      serverReload = (
        client,
        <ReloadProblem>[for (final String problem in hotload ?? const <String>[]) reloadProblem(problem, copy.source.files)],
      );
      message = <String>[
        'Iris verified ${copy.revision.substring(0, 12)}. Backup saved in packs/.backups/$backup.',
        if (hotload != null) hotload.isEmpty ? 'Studio world reloaded.' : 'Studio world not reloaded.',
      ].join(' ');
    });
  });

  /// Why the studio worlds on the server still have the files from before the last Apply.
  List<Widget> _notReloaded(List<ReloadProblem> problems) => <Widget>[
    rule(),
    group('Studio world not reloaded   ·   ${problems.length}', flush: true),
    for (final ReloadProblem problem in problems) ...<Widget>[
      label(capital(readable(problem.text)), wrap: true, selectable: true),
      for (final (:String file, :List<Object> trail) in problem.places)
        if (pack.files.containsKey(file))
          rowItem(
            'Edit ${called(file)} ${settingTitle(trail)}'.trim(),
            () => locate(file, trail),
            text: <String>[nameOf(file).full, if (trail.isNotEmpty) settingTitle(trail)].join('   ·   '),
            leading: fileIcon(file),
          ),
    ],
  ];

  List<Widget> _incoming(_ServerChanges changes) {
    final ServerReview review = changes.review!;
    final Pack before = changes.draft, incoming = changes.latest!.source;
    final Set<String> selected = changes.selected;
    return <Widget>[
      rule(),
      if (review.paths.isEmpty)
        hint('Your draft includes the latest server changes.')
      else ...<Widget>[
        group('Incoming changes   ·   ${review.paths.length}'),
        if (review.conflicts.isNotEmpty) hint('A conflict replaces your edits when you select it.'),
        _changeList(review.paths, changes, choose: true, (String file) =>
            '${review.conflicts.contains(file) ? "Conflict · " : ""}${!incoming.files.containsKey(file)
                ? "Delete"
                : before.files.containsKey(file) ? "Update" : "Add"}'),
        if (changes.compared case final String file?) ...<Widget>[
          hint('Local draft → server'),
          ...comparisonDetails(file, before.files[file], incoming.files[file], changes.shown,
              () => setState(() => changes.shown += 30)),
        ],
      ],
      bar(<Widget>[
        action(
          selected.isNotEmpty
              ? 'Import selected (${selected.length})'
              : review.paths.isEmpty ? 'Mark reviewed' : 'Keep local versions',
          busy ? null : () => _import(changes),
          primary: true,
        ),
      ]),
    ];
  }

  void _import(_ServerChanges changes) {
    if (serverReview != changes || pack != changes.draft) return;
    final Pack next;
    try {
      next = changes.review!.merge(changes.selected);
    } on FormatException catch (error) {
      setState(() => message = readable(error.message));
      return;
    }
    if (!next.files.containsKey(next.dimension)) return;
    change(() {
      if (changes.selected.isNotEmpty) history!.edit(next);
      serverCopy = changes.latest;
    });
  }
}

/// What the server does. It asks every three seconds, as long as it is on screen.
class _ServerMonitor extends StatefulWidget {
  final _Studio app;
  final DirectSession client;
  const _ServerMonitor(this.app, this.client, {super.key});
  @override
  State<_ServerMonitor> createState() => _ServerMonitorState();
}

class _ServerMonitorState extends State<_ServerMonitor> {
  ServerStatus? _status;
  String _error = '', _refused = '';
  bool _sending = false;
  Timer? _next;

  /// Counts the answers to a control. A status that was asked for before one is old.
  int _controls = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_refresh());
  }

  @override
  void dispose() {
    _next?.cancel();
    super.dispose();
  }

  Future<void> _refresh() async {
    final int sent = _controls;
    try {
      final ServerStatus status = await widget.client.status();
      if (!mounted) return;
      setState(() {
        _error = '';
        if (sent == _controls) _status = status;
      });
      _next = Timer(const Duration(seconds: 3), () => unawaited(_refresh()));
    } on FormatException catch (error) {
      if (mounted) setState(() => _error = error.message);
    }
  }

  Future<void> _control(String job, PregenAction action) async {
    setState(() {
      _sending = true;
      _refused = '';
    });
    try {
      _status = await widget.client.control(job, action);
    } on FormatException catch (error) {
      _refused = error.message;
    }
    _controls++;
    _sending = false;
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final _Studio app = widget.app;
    final ServerStatus? status = _status;
    if (_error.isNotEmpty) {
      return stack(<Widget>[
        heading(monitorPage),
        hint(_error),
        bar(<Widget>[action('Retry', () => unawaited(_refresh()))]),
      ]);
    }
    if (status == null) return stack(<Widget>[heading(monitorPage), hint('Reading server status…')]);
    return stack(<Widget>[
      heading(monitorPage),
      label('${widget.client.key}   ·   Iris ${status.version}'),
      app.group('Pack', flush: true),
      label(status.active ? 'In use by a running world' : 'Not in use', wrap: true),
      label(status.studio ? 'Studio world open' : 'No studio world open'),
      if (status.busy) label('Server operation in progress'),
      app.group('Last server validation', flush: true),
      label(switch (status.validated) {
        final DateTime checked? =>
          '${counted(status.errors, 'error')}   ·   ${counted(status.warnings, 'warning')}   ·   ${checked.toString().substring(0, 16)}',
        null => 'None',
      }),
      app.group('Pregeneration', flush: true),
      if (status.pregen case final PregenStatus task?) ..._task(task) else label('No job'),
      if (_refused.isNotEmpty) hint(_refused),
    ], gap: 8);
  }

  List<Widget> _task(PregenStatus task) => <Widget>[
    if (task.world case final String world?) label(world, wrap: true),
    label(
      '${task.stopping ? "Cancelling" : task.paused ? "Paused" : "Running"}   ·   ${(task.fraction * 100).toStringAsFixed(1)}%',
    ),
    label(
      '${task.generated} of ${counted(task.total, 'chunk')}   ·   ${task.pending} in flight   ·   ${task.failed} failed',
      wrap: true,
    ),
    label('${task.rate.toStringAsFixed(1)} chunks per second', wrap: true),
    if (!task.paused && task.eta > 0)
      label('Time remaining   ${Duration(milliseconds: task.eta).toString().split(".").first}'),
    if (task.job case final String job?)
      bar(<Widget>[
        action(
          task.paused ? 'Resume' : 'Pause',
          _sending || task.stopping
              ? null
              : () => unawaited(_control(job, task.paused ? PregenAction.resume : PregenAction.pause)),
        ),
        action(
          'Cancel pregeneration',
          _sending || task.stopping ? null : () => unawaited(_control(job, PregenAction.cancel)),
        ),
      ])
    else
      hint('Connect with pregen=true to pause or cancel this job.'),
  ];
}
