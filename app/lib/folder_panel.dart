part of 'studio.dart';

/// The folder that the open draft is the same as, with what its page shows.
class _FolderLink extends _Review {
  final FolderSync sync;
  FolderPlan? plan;
  String problem = '';
  Timer? _next;
  Future<void>? _running;
  bool _again = false;

  /// The news that the plan knows, by [FolderSync.heard].
  int heard = 0;
  // What the page was last told about, so that it says so once.
  Set<String> _known = const <String>{};
  _FolderLink(this.sync);

  List<FolderConflict> get conflicts => plan?.conflicts ?? const <FolderConflict>[];
  Map<String, String> get unsaved => plan == null ? const <String, String>{} : sync.unsaved(plan!);
  bool get waiting => plan == null || plan!.outgoing.isNotEmpty;
}

extension _Folder on _Studio {
  /// Files are written after a short rest, so that a drag does not reload a world with every step.
  static const Duration _rest = Duration(milliseconds: 600);

  /// More changes than this are read in turns before they are shown.
  static const int _readAtOnce = 64;

  /// Opens the pack in a folder. A folder with a draft opens that draft.
  void openFolder(FolderLinks folders) => run(() async {
    sketches.prepare();
    assets.editor().ignore();
    final String? path = await folders.pick();
    if (path == null) return;
    await folderClosed;
    final String? known = await folders.draftOf(path);
    if (known != null && recent.containsKey(known)) return reopenDraft(known, folder: path);
    final (LinkedFolder folder, PackFiles files) = await folders.open(path);
    try {
      final Pack input = packIn(files, folder.path);
      await preparePack(input);
      final FolderSync sync = await FolderSync.first(folder, input.files, files);
      if (!mounted) return folder.close();
      load(input);
      _useFolder(sync);
    } catch (_) {
      folder.close();
      rethrow;
    }
  });

  /// Continues the link of the open draft, if it has one. [path] is where its folder is now.
  Future<void> attachFolder({String? path}) async {
    final FolderLinks? folders = host.folders;
    if (folders == null) return;
    await folderClosed;
    final String draft = draftId;
    final ReopenedFolder? last = await folders.reopen(draft, pack.files, path: path);
    if (last == null) return;
    if (!mounted || history == null || draftId != draft) return last.folder.close();
    _useFolder(FolderSync.again(last)..receive(last.news));
  }

  /// Links the open draft to a folder with the same pack or to an empty one.
  void _chooseFolder(FolderLinks folders) => run(() async {
    final String? path = await folders.pick();
    if (path == null) return;
    final bool linked = folderLink != null;
    _releaseFolder();
    try {
      if (linked) {
        await attachFolder(path: path);
        final _FolderLink? next = folderLink;
        if (next == null || !next.plan!.paused) return;
        _releaseFolder(remember: false);
        if (!next.sync.empty) throw FormatException('This folder has no ${pack.dimension}');
      }
      await folderClosed;
      final (LinkedFolder folder, PackFiles files) = await folders.open(path);
      if (files.isNotEmpty && !files.containsKey(pack.dimension)) {
        folder.close();
        throw FormatException('This folder has no ${pack.dimension}');
      }
      _useFolder(await FolderSync.first(folder, pack.files, files));
    } catch (_) {
      if (linked && folderLink == null) await attachFolder();
      rethrow;
    }
  });

  void _useFolder(FolderSync sync) {
    final _FolderLink link = folderLink = _FolderLink(sync);
    link
      ..plan = sync.plan(journal, pack)
      ..heard = sync.heard;
    sync.folder.onNews = (FolderNews news) {
      if (folderLink != link) return;
      sync.receive(news);
      followFolder(Duration.zero);
    };
    host.folders?.beforeExit = () async {
      _releaseFolder();
      await folderClosed;
    };
    followFolder(Duration.zero);
  }

  /// Ends the link for now. What the folder still lacks is written first.
  void _releaseFolder({bool remember = true}) {
    final _FolderLink? link = folderLink;
    if (link == null) return;
    folderLink = null;
    link._next?.cancel();
    link.sync.folder.onNews = null;
    host.folders?.beforeExit = null;
    final RevisionJournal journal = this.journal;
    final Pack pack = this.pack;
    final String draft = draftId;
    final bool stored = remember && !dirty;
    folderClosed = () async {
      try {
        await link._running;
        final FolderPlan plan = link.sync.plan(journal, pack);
        if (remember && plan.outgoing.isNotEmpty) await link.sync.write(plan.outgoing);
        if (stored && !link.sync.missing) await link.sync.folder.remember(draft);
      } catch (_) {
        // The draft has everything, and the next session continues here.
      } finally {
        link.sync.folder.close();
      }
    }();
  }

  void _unlinkFolder(FolderLinks folders) => run(() async {
    _releaseFolder();
    await folderClosed;
    await folders.forget(draftId);
  });

  /// Brings the draft and its folder together again after [wait].
  void followFolder([Duration wait = _rest]) {
    final _FolderLink? link = folderLink;
    if (link == null) return;
    link._next?.cancel();
    link._next = Timer(wait, () {
      if (link._running != null) {
        link._again = true;
        return;
      }
      link._running = _exchange(link).whenComplete(() {
        link._running = null;
        if (link._again) {
          link._again = false;
          followFolder(Duration.zero);
        }
      });
    });
  }

  /// Whether a change of the pack would pull the ground from under something the user is doing.
  bool get _midway =>
      busy || draft != null || choose != null || dialog != null || drawer.isNotEmpty || invalid.isNotEmpty;

  Future<void> _exchange(_FolderLink link) async {
    bool open() => mounted && folderLink == link && history != null;
    if (!open()) return;
    final FolderSync sync = link.sync;
    try {
      FolderPlan plan = sync.plan(journal, pack);
      if (plan.incoming.isNotEmpty) {
        if (_midway) {
          followFolder();
        } else {
          packPictures.designs?.commit();
          await _takeIn(link, sync.plan(journal, pack).incoming);
          if (!open()) return;
        }
        plan = sync.plan(journal, pack);
      }
      sync.agree(plan.same);
      _showPlan(link, plan);
      // The draft goes first, so that a crash never leaves an older draft that looks newer than the folder.
      if (plan.paused || dirty && draftFailure == null) return;
      if (!dirty) await sync.folder.remember(draftId);
      if (open() && plan.outgoing.isNotEmpty) {
        await sync.write(sync.plan(journal, pack).outgoing);
        if (!open()) return;
        _showPlan(link, sync.plan(journal, pack));
        if (!dirty) await sync.folder.remember(draftId);
      }
      link.problem = '';
    } catch (error) {
      link.problem = problemText(error);
    }
    refresh();
  }

  void _showPlan(_FolderLink link, FolderPlan plan) {
    link
      ..plan = plan
      ..heard = link.sync.heard;
    final Set<String> files = <String>{for (final FolderConflict file in plan.conflicts) file.path};
    link.selected.retainAll(files);
    if (!files.contains(link.compared)) link.compared = files.firstOrNull;
    final int fresh = files.difference(link._known).length;
    link._known = files;
    setState(() {
      if (fresh > 0) message = '${counted(fresh, 'file')} changed in Studio and in the folder.';
    });
  }

  /// Puts what only the folder changed into the draft.
  Future<void> _takeIn(_FolderLink link, Map<String, Uint8List?> files) async {
    final History steps = history!;
    final Pack before = pack;
    final int heard = link.sync.heard;
    final (History next, Map<Pack, Pack> moved) = steps.adopt(files);
    if (files.length > _readAtOnce) {
      await inspector.prepare(next.current);
      if (!mounted || folderLink != link || history != steps || pack != before || link.sync.heard != heard || _midway) {
        link._again = true;
        return;
      }
    }
    change(() {
      journal.carry(moved);
      steps.follow(next);
      if (!files.containsKey(path)) return;
      numbers.clear();
      expandedSettings.remove(path);
      if (files[path] == null || !path.endsWith('.json') || document.problem != null) {
        crumbs.clear();
      } else {
        final List<dynamic> trail = validTrail(document.value, crumbs);
        crumbs
          ..clear()
          ..addAll(trail);
      }
    });
  }

  /// Takes the folder's version of the selected files and keeps Studio's version of the others.
  void _settleConflicts(_FolderLink link, List<FolderConflict> conflicts) {
    if (link.sync.heard != link.heard) return followFolder(Duration.zero);
    final Iterable<FolderConflict> chosen = conflicts.where((FolderConflict file) => link.selected.contains(file.path));
    final Pack next;
    try {
      next = pack.edit(link.sync.taken(chosen));
    } on FormatException catch (error) {
      setState(() => message = readable(error.message));
      return;
    }
    if (chosen.isNotEmpty) change(() => history!.edit(next));
    link.sync.agree(<String>[for (final FolderConflict file in conflicts) ...file.paths]);
    link.selected.clear();
    followFolder(Duration.zero);
  }

  void _writeEditorFiles(_FolderLink link) => run(() async {
    final LinkedFolder folder = link.sync.folder;
    final Map<String, String> settings = <String, String>{workspaceFile(pack.key): 'VSCode', zedFile: 'Zed'};
    final Map<String, Uint8List> present = await folder.readProject(settings.keys);
    final Map<String, Uint8List> files =
        await editorProject(index, widget.schemas, folder: folder.name, present: present);
    await folder.writeProject(files, present);
    message = <String>[
      'Wrote ${counted(files.length, 'file')}.',
      for (final MapEntry<String, String> file in settings.entries)
        if (!files.containsKey(file.key)) 'The settings of ${file.value} have comments or errors in them and stay as they are.',
    ].join(' ');
  });

  /// The state of the folder in a few words, and whether the user has to look at it.
  (String, bool) folderState(_FolderLink link) {
    String files(int count, String what) => '${counted(count, 'file')} $what';
    final FolderSync sync = link.sync;
    if (link.problem.isNotEmpty) return ('Folder not saved', true);
    if (sync.missing) return ('Folder not found', true);
    if (link.plan?.paused ?? false) return ('No ${pack.dimension}', true);
    if (link.conflicts.isNotEmpty) return (counted(link.conflicts.length, 'conflict'), true);
    if (link.unsaved.isNotEmpty) return (files(link.unsaved.length, 'not saved'), true);
    if (sync.unread.isNotEmpty) return (files(sync.unread.length, 'not read'), true);
    return (dirty || link.waiting ? 'Saving…' : 'Saved', false);
  }

  Widget folderPage(double w, double h) {
    final FolderLinks folders = host.folders!;
    final _FolderLink? link = folderLink;
    return scroll(
      inset(
        stack(<Widget>[
          heading('Linked folder'),
          if (link == null)
            bar(<Widget>[action('Choose folder', busy ? null : () => _chooseFolder(folders), primary: true)])
          else
            ..._linkedFolder(link, folders),
        ]),
        x: 16,
        y: 14,
      ),
      h,
      id: 'folder',
      name: 'Linked folder',
    );
  }

  List<Widget> _linkedFolder(_FolderLink link, FolderLinks folders) {
    final FolderSync sync = link.sync;
    final List<FolderConflict> conflicts = link.conflicts;
    final bool lost = sync.missing || (link.plan?.paused ?? false);
    return <Widget>[
      label(sync.folder.path, wrap: true, selectable: true),
      label(folderState(link).$1),
      if (link.problem.isNotEmpty) label(readable(link.problem), wrap: true, selectable: true),
      bar(<Widget>[
        action('Refresh', busy ? null : sync.folder.look),
        action('VSCode and Zed files', busy || lost ? null : () => _writeEditorFiles(link)),
        action('Choose folder', busy ? null : () => _chooseFolder(folders), primary: lost),
        action('Unlink', busy ? null : () => _unlinkFolder(folders)),
      ]),
      if (conflicts.isNotEmpty) ..._folderConflicts(link, conflicts),
      ..._folderNotes('Not saved', link.unsaved),
      ..._folderNotes('Not read', sync.unread),
    ];
  }

  List<Widget> _folderNotes(String name, Map<String, String> files) => <Widget>[
    if (files.isNotEmpty) ...<Widget>[
      rule(),
      group('$name   ·   ${files.length}', flush: true),
      ListView.builder(
        itemCount: files.length,
        itemExtent: _issueRow,
        height: math.min(_issueRow * 5, _issueRow * files.length),
        itemBuilder: (_, int i) {
          final MapEntry<String, String> file = files.entries.elementAt(i);
          return _Press(
            '${file.value}. ${file.key}',
            pack.files.containsKey(file.key) ? () => openResource(file.key) : null,
            fill: true,
            height: _issueRow - 2,
            padding: 8,
            child: Row(spacing: 9, children: <Widget>[
              fileIcon(file.key),
              Expanded(child: stack(<Widget>[label(file.value), label(file.key, size: 11, muted: true)], gap: 1)),
            ]),
          );
        },
      ),
    ],
  ];

  List<Widget> _folderConflicts(_FolderLink link, List<FolderConflict> conflicts) {
    final Map<String, FolderConflict> byPath = <String, FolderConflict>{
      for (final FolderConflict file in conflicts) file.path: file,
    };
    final int chosen = link.selected.length, kept = conflicts.length - chosen;
    Uint8List? bytes(String? file, Uint8List? Function(String) read) => file == null ? null : read(file);
    return <Widget>[
      rule(),
      group('Changed in Studio and in the folder   ·   ${conflicts.length}', flush: true),
      _changeList(byPath.keys.toList(), link, choose: true, (String file) => switch (byPath[file]!) {
        FolderConflict(theirs: null) => 'Deleted in the folder',
        FolderConflict(mine: null) => 'Deleted in Studio',
        _ => link.selected.contains(file) ? 'Folder' : 'Studio',
      }),
      if (byPath[link.compared] case final FolderConflict file?) ...<Widget>[
        hint('Studio → folder'),
        ...comparisonDetails(file.path, bytes(file.mine, (String name) => pack.files[name]),
            bytes(file.theirs, link.sync.onDisk), link.shown, () => setState(() => link.shown += 30)),
      ],
      bar(<Widget>[
        action(
          chosen == 0
              ? 'Keep Studio versions'
              : kept == 0 ? 'Import selected ($chosen)' : 'Import $chosen, keep $kept',
          busy ? null : () => _settleConflicts(link, conflicts),
          primary: true,
        ),
      ]),
    ];
  }
}
