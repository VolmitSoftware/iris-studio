part of 'studio.dart';

/// What is chosen in a list of files that another place changed.
class _Review {
  final Set<String> selected = <String>{};
  String? compared;
  int shown = 10;

  /// Lets go of files that are not in the list any more.
  void follow(Iterable<String> files) {
    selected.retainWhere(files.contains);
    if (!files.contains(compared)) compared = files.firstOrNull;
  }
}

/// Where the other version of a conflict lies, in the words of its list.
typedef _OtherSide = ({String title, String deleted, String chosen, String compared});

const _OtherSide _folderSide = (
  title: 'Changed in Studio and in the folder',
  deleted: 'Deleted in the folder',
  chosen: 'Folder',
  compared: 'Studio → folder',
);

extension _Server on _Studio {
  Widget serverChanges() {
    final ServerFollow? follow = servers.follow;
    if (follow == null) return _noServer(changesPage);
    final String name = servers.nameOf(follow.id);
    final ServerPlan plan = follow.plan;
    final ServerState state = servers.hub.server(follow.id) == null ? ServerState.ended : servers.hub.state(follow.id);
    final String? gone = follow.gone?.text ?? (plan.paused ? '${follow.draft.pack} is not on $name.' : null);
    return stack(<Widget>[
      heading(changesPage),
      label('$name   ·   ${follow.draft.pack}', wrap: true),
      if (state != ServerState.online)
        bar(<Widget>[label(state.word), action('Connection', () => showIris(connectionPage))])
      else if (gone != null)
        label(gone, wrap: true)
      else if (follow.fetching case (final int done, final int of))
        label('Reading ${grouped(done)} of ${grouped(of)}')
      else if (follow.draft.revision == null)
        label('Reading'),
      if (follow.problem.isNotEmpty) label(readable(follow.problem), wrap: true, selectable: true),
      if (follow.online && !follow.sameVersion) ...<Widget>[
        label('Iris ${follow.iris ?? 'unknown'}   /   Studio $irisVersion', bold: true, wrap: true),
        hint('Apply needs the same version of Iris and Studio.'),
      ],
      if (assets.server?.registries.incomplete.join(', ') case final String plugins when plugins.isNotEmpty)
        label('Blocks not read   $plugins', wrap: true),
      if (follow.applied case final ServerApply run?) ..._applied(follow, run),
      if (plan.conflicts.isNotEmpty) ..._serverConflicts(follow, name),
      ..._outgoing(follow),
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

  /// Files that changed in Studio and at [side]. [theirs] has the content there, null while it is read.
  List<Widget> conflictList(
    _Review review,
    List<FolderConflict> conflicts,
    _OtherSide side, {
    required String keep,
    required Uint8List? Function(String path) theirs,
    required bool Function(String path) reading,
    required void Function()? settle,
  }) {
    final Map<String, FolderConflict> byPath = <String, FolderConflict>{
      for (final FolderConflict file in conflicts) file.path: file,
    };
    review.follow(byPath.keys);
    final int chosen = review.selected.length, kept = conflicts.length - chosen;
    return <Widget>[
      rule(),
      group('${side.title}   ·   ${conflicts.length}', flush: true),
      _changeList(byPath.keys.toList(), review, choose: true, (String file) => switch (byPath[file]!) {
        FolderConflict(theirs: null) => side.deleted,
        FolderConflict(mine: null) => 'Deleted in Studio',
        _ => review.selected.contains(file) ? side.chosen : 'Studio',
      }),
      if (byPath[review.compared] case final FolderConflict file?) ...<Widget>[
        hint(side.compared),
        if (file.theirs case final String path when reading(path))
          label('Reading')
        else
          ...comparisonDetails(
            file.path,
            file.mine == null ? null : pack.files[file.mine],
            file.theirs == null ? null : theirs(file.theirs!),
            review.shown,
            () => setState(() => review.shown += 30),
          ),
      ],
      bar(<Widget>[
        action(
          chosen == 0
              ? keep
              : kept == 0 ? 'Import selected ($chosen)' : 'Import $chosen, keep $kept',
          settle,
          primary: true,
        ),
      ]),
    ];
  }

  List<Widget> _serverConflicts(ServerFollow follow, String name) {
    final List<FolderConflict> conflicts = follow.plan.conflicts;
    final String? revision = follow.draft.revision;
    return conflictList(
      servers.conflicts,
      conflicts,
      (
        title: 'Changed in Studio and on $name',
        deleted: 'Deleted on the server',
        chosen: 'Server',
        compared: 'Studio → server',
      ),
      keep: 'Keep local versions',
      theirs: follow.draft.there,
      reading: (String path) => _reads(follow, path),
      settle: busy
          ? null
          : () => run(() => follow.settle(conflicts, Set<String>.of(servers.conflicts.selected), revision)),
    );
  }

  /// Whether the content of [path] on the server still has to come. Asks for it.
  bool _reads(ServerFollow follow, String path) {
    if (follow.draft.missing(<String>[path]).isEmpty) return false;
    scheduleMicrotask(() => follow.need(path));
    return true;
  }

  List<Widget> _outgoing(ServerFollow follow) {
    final Map<String, String?> files = follow.plan.outgoing;
    if (files.isEmpty) return const <Widget>[];
    final ServerDraft draft = follow.draft;
    final List<String> paths = files.keys.toList()..sort();
    final _Review review = servers.outgoing..follow(paths);
    final List<IssueGroup> issues = index.errorGroups;
    final bool sound = issues.isEmpty && invalid.isEmpty;
    return <Widget>[
      rule(),
      group('Local changes   ·   ${paths.length}', flush: true),
      _changeList(paths, review, (String file) => files[file] == null ? 'Delete' : draft.has(file) ? 'Replace' : 'Add'),
      if (review.compared case final String file?) ...<Widget>[
        hint('Server → local draft'),
        if (_reads(follow, file))
          label('Reading')
        else
          ...comparisonDetails(
            file,
            draft.there(file),
            pack.files[file],
            review.shown,
            () => setState(() => review.shown += 30),
          ),
      ],
      if (!sound) ...<Widget>[
        rule(),
        hint('Fix the project errors before applying.'),
        for (final IssueGroup issue in issues.take(6)) issueRow(issue),
      ],
      if (servers.hub.allows(follow.id, 'apply'))
        bar(<Widget>[
          action('Apply to server', follow.ready && sound && !dirty ? () => unawaited(follow.apply()) : null, primary: true),
        ])
      else ...<Widget>[
        label('Not in this pairing: ${scopeWord('apply')}', wrap: true),
        _CopyLine(_wider(follow, const <String>['apply']), host.copy),
      ],
    ];
  }

  /// The command for a pairing like the one of [follow] that also allows [more].
  String _wider(ServerFollow follow, List<String> more) {
    final ServerProfile? server = servers.hub.server(follow.id);
    return pairCommand(
      scopes: <String>{...?server?.scopes, ...more},
      packs: server?.reach,
      pack: follow.draft.pack,
    );
  }

  /// How the last Apply goes or went.
  List<Widget> _applied(ServerFollow follow, ServerApply run) {
    final ChangeStatus? status = run.status;
    if (!run.over) {
      return <Widget>[
        rule(),
        label(switch (run.sent) {
          (final int done, final int of) => 'Sending ${grouped(done)} of ${grouped(of)}',
          null => run.state.word,
        }),
      ];
    }
    run.seen = true;
    final List<ReloadProblem> problems = <ReloadProblem>[
      for (final String text in run.done ? status?.hotload ?? const <String>[] : status?.named('problems') ?? const <String>[])
        reloadProblem(text, pack.files),
    ];
    final List<String> commands = status?.named('files') ?? const <String>[];
    return <Widget>[
      rule(),
      label(run.done ? 'Applied' : readable(run.problem), wrap: true, selectable: true),
      if (run.done && status?.backup != null) label('Backup   packs/.backups/${status!.backup}', wrap: true, selectable: true),
      if (run.done && status?.hotload != null)
        label(problems.isEmpty ? 'Studio world reloaded' : 'Studio world not reloaded   ·   ${problems.length}'),
      ..._named(problems),
      for (final String file in commands)
        rowItem(
          'Open ${called(file)}',
          pack.files.containsKey(file) ? () => openResource(file) : null,
          text: nameOf(file).full,
          leading: fileIcon(file),
        ),
      if (commands.isNotEmpty) _CopyLine(_wider(follow, const <String>['apply:commands']), host.copy),
    ];
  }

  /// What Iris has against files of the pack, each with the way to the setting that it names.
  List<Widget> _named(List<ReloadProblem> problems) => <Widget>[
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
}

/// What the server does.
class _ServerMonitor extends StatefulWidget {
  final _Studio app;
  final ServerFollow follow;
  const _ServerMonitor(this.app, this.follow, {super.key});
  @override
  State<_ServerMonitor> createState() => _ServerMonitorState();
}

class _ServerMonitorState extends State<_ServerMonitor> {
  String _refused = '';
  bool _sending = false;

  Future<void> _control(String job, PregenAction action) async {
    final ServerHub hub = widget.app.servers.hub;
    final String id = widget.follow.id;
    setState(() {
      _sending = true;
      _refused = '';
    });
    try {
      final PregenStatus? now = await PackTransfer(hub.connection(id)).pregen(job, action);
      hub.takePregen(id, now);
    } on NotConnected {
      _refused = '${widget.app.servers.nameOf(id)} not reachable';
    } on FormatException catch (error) {
      _refused = error.message;
    }
    _sending = false;
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final _Studio app = widget.app;
    final ServerFollow follow = widget.follow;
    final ServerHub hub = app.servers.hub;
    final String id = follow.id;
    final ServerState state = hub.server(id) == null ? ServerState.ended : hub.state(id);
    final ServerPack? pack = hub.packs(id).where((ServerPack each) => each.pack == follow.draft.pack).firstOrNull;
    final ServerMonitor? monitor = hub.monitor(id);
    return stack(<Widget>[
      heading(monitorPage),
      label(<String>[app.servers.nameOf(id), if (follow.iris case final String version) 'Iris $version'].join('   ·   '), wrap: true),
      if (state != ServerState.online)
        bar(<Widget>[label(state.word), action('Connection', () => app.showIris(connectionPage))])
      else ...<Widget>[
        if (pack != null) ...<Widget>[
          app.group('Pack', flush: true),
          label(pack.active ? 'In use by a running world' : 'Not in use', wrap: true),
          label(pack.studio ? 'Studio world open' : 'No studio world open'),
          app.group('Last server validation', flush: true),
          label(switch (pack.validated) {
            final DateTime checked? =>
              '${counted(pack.errors, 'error')}   ·   ${counted(pack.warnings, 'warning')}   ·   ${checked.toString().substring(0, 16)}',
            null => 'None',
          }),
        ],
        app.group('Pregeneration', flush: true),
        if (!hub.allows(id, 'monitor')) ...<Widget>[
          label('Not in this pairing'),
          _CopyLine(app._wider(follow, const <String>['monitor']), app.host.copy),
        ] else if (monitor == null)
          label('Reading')
        else ...<Widget>[
          if (monitor.busy) label('Server operation in progress'),
          if (monitor.pregen case final PregenStatus task?) ..._task(task) else label('No job'),
        ],
        if (_refused.isNotEmpty) hint(_refused),
      ],
    ], gap: 8);
  }

  List<Widget> _task(PregenStatus task) => <Widget>[
    if (task.world case final String world?) label(world, wrap: true),
    label(
      '${task.stopping ? "Cancelling" : task.paused ? "Paused" : "Running"}   ·   ${(task.fraction * 100).toStringAsFixed(1)}%',
    ),
    label(
      '${grouped(task.generated)} of ${grouped(task.total)} chunks   ·   ${task.pending} in flight   ·   ${task.failed} failed',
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
    else ...<Widget>[
      label('Not in this pairing: ${scopeWord('pregen')}', wrap: true),
      _CopyLine(widget.app._wider(widget.follow, const <String>['pregen']), widget.app.host.copy),
    ],
  ];
}
