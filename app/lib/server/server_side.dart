part of '../studio.dart';

/// The paired servers as Studio shows them, and the one that the open draft follows.
class _Servers {
  final _Studio app;
  final ServerHub hub;
  _Servers(this.app) : hub = app.host.servers;

  /// Where the list of linked drafts is stored, and the link of each draft.
  static const String _listKey = 'server-drafts';
  static String linkKey(String draft) => 'server-$draft';

  /// The drafts that come from a server, by the id of the draft.
  Map<String, LinkedDraft> drafts = <String, LinkedDraft>{};
  final Map<String, ServerFiles> _files = <String, ServerFiles>{};
  ServerFollow? follow;

  /// The pack that is read for the first time, and those that were begun.
  ServerOpening? opening;
  final Map<(String, String), ServerOpening> _begun =
      <(String, String), ServerOpening>{};

  /// Why a pack did not open, by the id of its server.
  final Map<String, String> problems = <String, String>{};

  /// The server whose page is open.
  String? page;
  bool details = false;
  _Pairing? pairing;
  PregenLink? watching;
  Widget Function(double, double)? watchView;

  /// What is chosen on the page of the changes.
  _Review conflicts = _Review(), outgoing = _Review();

  /// A new pairing without a pack in its link. An only pack opens once the server has named it.
  String? _paired;

  ForgottenServer? _forgotten;
  String _notice = '';
  Timer? _farewell;
  bool _online = false;
  Set<String> _kept = const <String>{};

  /// Ends when the link of the last draft is stored.
  Future<void> closed = Future<void>.value();

  ServerFiles filesOf(String id) => _files[id] ??= ServerFiles(hub, id);

  /// What the server of the open draft has beside its packs.
  ServerFiles? get files => switch (follow) {
    final ServerFollow follow? => filesOf(follow.id),
    null => null,
  };

  String nameOf(String id) =>
      hub.server(id)?.name ??
      drafts.values
          .where((LinkedDraft draft) => draft.id == id)
          .firstOrNull
          ?.name ??
      'Server';

  /// The draft of [pack] on a server. The one that was saved last counts.
  String? draftOf(ServerProfile server, String pack) => app.recent.keys
      .toList()
      .reversed
      .where((String id) => drafts[id]?.isOf(server.fingerprint, pack) ?? false)
      .firstOrNull;

  Future<void> restore() async {
    drafts = LinkedDraft.read(await app.host.read(_listKey));
    hub.addListener(_heard);
  }

  void close() {
    hub.removeListener(_heard);
    _farewell?.cancel();
    pairing?.close();
    leave();
    hub.keep(const <String>{});
  }

  /// Holds the connections open that something on screen needs.
  void keep() {
    final bool all =
        app.history == null ||
        app.side == Side.iris && app.irisPage == connectionPage;
    final Set<String> wanted = <String>{
      if (all)
        for (final ServerProfile server in hub.servers) server.id,
      if (app.history != null) ?drafts[app.draftId]?.id,
      ?follow?.id,
      ?opening?.id,
      if (app.dialog != null && identical(app.dialog, watchView) && watching != null)
        if (hub.server(watching!.server) != null) watching!.server,
    };
    if (wanted.length == _kept.length && wanted.containsAll(_kept)) return;
    _kept = wanted;
    scheduleMicrotask(() {
      if (app.mounted) hub.keep(wanted);
    });
  }

  void _heard() {
    if (!app.mounted) return;
    final bool online = files?.online ?? false;
    if (online && !_online) app._serverAnswers(files!);
    _online = online;
    if (_paired case final String id) {
      switch ((hub.state(id), hub.named(id))) {
        case (ServerState.checking, _) || (ServerState.online, null):
          break;
        case (ServerState.online, [final ServerPack only]):
          _paired = null;
          open(id, only.pack);
        default:
          _paired = null;
      }
    }
    app.refresh();
  }

  /// Starts to follow the pack that [link] names. [held] are contents that came with it.
  void start(ServerLink link, {Map<String, Uint8List>? held}) {
    leave();
    final _ServerSide side = _ServerSide(app, app.draftId);
    final ServerFollow next = side.follow = follow = ServerFollow(
      hub: hub,
      draft: ServerDraft(link, held: held),
      side: side,
      read: app.host.readArchive,
    );
    conflicts = _Review();
    outgoing = _Review();
    // Following asks a server that is there already.
    _online = files!.online;
    app.serverCatalog.follow(files);
    next.start();
  }

  /// Ends the work on the open draft.
  void leave() {
    opening?.cancel();
    opening = null;
    _paired = null;
    page = null;
    _online = false;
    final ServerFollow? last = follow;
    if (last == null) return;
    follow = null;
    closed = last.stop();
    app._leaveServer();
    app.serverCatalog.follow(null);
  }

  /// Goes on with the link of the open draft, if it has one.
  Future<void> attach() async {
    final String draft = app.draftId;
    await closed;
    final LinkedDraft? known = drafts[draft];
    if (known == null) return;
    final ServerLink? link = ServerLink.read(
      await app.host.read(linkKey(draft)),
    );
    if (!app.mounted || app.history == null || app.draftId != draft) return;
    // Without a common state every difference is a conflict, and nothing gets lost.
    start(
      link ??
          ServerLink(
            server: known.server,
            pack: known.pack,
            base: const <String, String>{},
          ),
    );
    app.refresh();
  }

  Future<void> list(String draft, LinkedDraft? entry) async {
    if (drafts[draft] == entry) return;
    drafts = <String, LinkedDraft>{...drafts, draft: ?entry};
    if (entry == null) drafts.remove(draft);
    await app.host.write(_listKey, LinkedDraft.encode(drafts));
  }

  Future<void> forgetDraft(String draft) async {
    await closed;
    await list(draft, null);
    await app.host.erase(linkKey(draft));
  }

  /// Opens a pack: the draft that follows it, or a new one with its files.
  void open(String id, String pack) {
    final ServerProfile? server = hub.server(id);
    if (server == null || follow?.id == id && follow!.draft.pack == pack) {
      return;
    }
    problems.remove(id);
    _paired = null;
    if (draftOf(server, pack) case final String draft?) {
      unawaited(app.leaveFor(() => app.reopenDraft(draft)));
      return;
    }
    if (hub.state(id) == ServerState.ended) return app.pairAgain(id);
    if (opening case final ServerOpening now?
        when now.id == id && now.pack == pack) {
      return;
    }
    opening?.cancel();
    final ServerOpening next = opening = _begun[(id, pack)] ??= ServerOpening(
      hub,
      id,
      pack,
      read: app.host.readArchive,
      changed: app.refresh,
    );
    unawaited(_open(next, server));
    app.refresh();
  }

  Future<void> _open(ServerOpening next, ServerProfile server) async {
    bool wanted() => app.mounted && identical(opening, next);
    try {
      app.sketches.prepare();
      final (PackFiles files, Map<String, String> base) = await next.run();
      final Pack input = packIn(files, next.pack);
      await app.preparePack(input);
      while (wanted() && app._midway) {
        await Future<void>.delayed(_Folder._rest);
      }
      if (!wanted()) return;
      await app.leaveFor(() async {
        if (!wanted()) return;
        _begun.remove((next.id, next.pack));
        app.load(input);
        start(
          ServerLink(server: server.fingerprint, pack: next.pack, base: base),
          held: next.held,
        );
      });
      if (wanted()) opening = null;
    } on NotWanted {
      return;
    } on Object catch (error) {
      if (!wanted()) return;
      opening = null;
      problems[next.id] = problemText(error);
      app.showServer(next.id);
    }
  }

  void paired(String id, String? pack) {
    problems.remove(id);
    if (follow case final ServerFollow now?
        when now.id == id && (pack == null || pack == now.draft.pack)) {
      return app.refresh();
    }
    final String? named =
        pack ??
        switch (hub.token(id)?.packs) {
          [final String only] => only,
          _ => null,
        };
    if (named != null) return open(id, named);
    app.showServer(id);
    _paired = id;
    _heard();
  }

  /// Whether the notice on screen can be taken back.
  bool get canRestore => _forgotten != null && app.message == _notice;

  void forget(String id) {
    final String name = nameOf(id);
    final ForgottenServer? gone = hub.forget(id);
    if (gone == null) return;
    if (page == id) page = null;
    if (opening?.id == id) {
      opening!.cancel();
      opening = null;
    }
    app.message = _notice = 'Forgot $name.';
    _forgotten = gone;
    _farewell = Timer(const Duration(seconds: 10), () {
      if (app.mounted) app.setState(() => app.message = '');
    });
    app.refresh();
  }

  void restoreForgotten() {
    final ForgottenServer gone = _forgotten!;
    _forgotten = null;
    _farewell?.cancel();
    app.message = '';
    hub.restore(gone);
    app.refresh();
  }

  /// Another notice is on screen, or none. A server that was forgotten under the last one stays forgotten.
  void noticed(String text) {
    final ForgottenServer? gone = _forgotten;
    if (gone == null || text == _notice) return;
    _forgotten = null;
    _farewell?.cancel();
    unawaited(hub.end(gone));
    final String id = gone.profile.id;
    if (hub.server(id) != null) return;
    _files.remove(id);
    if (follow?.id == id) app.serverCatalog.follow(null);
    unawaited(app.host.erase(catalogKey(id)));
  }
}

/// The open draft as [ServerFollow] works with it.
class _ServerSide implements DraftSide {
  final _Studio app;
  final String draft;
  _ServerSide(this.app, this.draft);

  late final ServerFollow follow;

  bool get _open => app.mounted && app.history != null && app.draftId == draft;
  LinkedDraft get _entry => LinkedDraft(
    server: follow.draft.server,
    pack: follow.draft.pack,
    name: app.servers.nameOf(follow.id),
    changed: follow.draft.edited || !follow.draft.knows(files),
  );

  @override
  PackFiles get files => app.pack.files;

  @override
  bool get midway => app._midway;

  @override
  Future<bool> take(Map<String, Uint8List?> files) async {
    if (!_open) return false;
    final Pack before = app.pack;
    app.packPictures.designs?.commit();
    if (app.pack != before) return false;
    final Pack next = before.edit(files);
    if (files.length > _Folder._readAtOnce) {
      await app.inspector.prepare(next);
      if (!_open || app.pack != before || app._midway) return false;
    }
    app.changeBelow(files, () {
      app.history!.edit(next);
      app.journal.named[next] = app.servers.nameOf(follow.id);
    });
    return true;
  }

  @override
  Future<bool> keep(ServerLink link) async {
    if (!_open || app.dirty) return false;
    final LinkedDraft entry = _entry;
    try {
      await app.host.write(_Servers.linkKey(draft), link.encode());
      await app.servers.list(draft, entry);
    } on Object {
      // The next exchange writes it again.
      return false;
    }
    return true;
  }

  @override
  void changed() {
    if (!_open) return;
    if (!app.dirty && app.servers.drafts.containsKey(draft)) {
      app.servers.list(draft, _entry).ignore();
    }
    app.refresh();
  }
}

extension _ServerSteps on _Studio {
  /// Goes on with [next] once the open project is saved.
  Future<void> leaveFor(Future<void> Function() next) async {
    if (history != null) {
      await saving;
      if (!mounted) return;
      if (history != null && dirty) return recoverDraft(leaving: true);
      if (history != null) saveWorkspace();
    }
    await run(next);
  }

  /// Opens the page of a server, beside the projects or in the open one.
  void showServer(String id) {
    if (history != null) showIris(connectionPage);
    setState(() {
      servers
        ..page = id
        ..details = false;
    });
  }

  /// The server of the open draft is there again. It may have other ids, and what failed can work now.
  void _serverAnswers(ServerFiles files) {
    serverCatalog.answers(files);
    if (mods.problem.isNotEmpty) mods.asked = null;
    if (mods.lands.problem.isNotEmpty) mods.lands.source = null;
  }
}
