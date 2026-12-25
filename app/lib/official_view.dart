part of 'studio.dart';

extension _Official on _Studio {
  /// The commit that the open project continues.
  PackCommit? get official => history == null ? null : journal.commitOf(pack);

  /// The newest commit, when the open project continues an older one.
  PackCommit? get newerCommit => switch (official) {
    final PackCommit now? when newest[now.pack] != now => newest[now.pack],
    _ => null,
  };

  Future<void> _askNewest(OfficialPack asked) async {
    final PackCommit commit = await asked.newest(host);
    if (mounted) setState(() => newest[asked] = commit);
  }

  /// A project that just opened says nothing when GitHub does not answer.
  void lookForCommit() {
    if (official case final PackCommit now?) unawaited(_askNewest(now.pack).catchError((Object _) {}));
  }

  Widget officialRow(String title, OfficialPack each) => rowItem(
    'Open $title from GitHub',
    busy ? null : () => openOfficial(each),
    text: title,
    leading: ArcaneIcon.download(size: IconSize.sm),
    trailing: switch (downloading) {
      (final OfficialPack pack, final String size) when pack == each => hint(size),
      _ => null,
    },
    tip: 'github.com/IrisDimensions/${each.name}',
  );

  void openOfficial(OfficialPack asked) => _fetch(asked, (Pack input, PackCommit commit) async {
    sketches.prepare();
    await preparePack(input);
    if (!mounted) return;
    load(input);
    journal.start(input, input, commit);
  });

  /// Hands the newest commit of [asked] to [use]. A page may not read it from GitHub, so there
  /// the user downloads it.
  void _fetch(OfficialPack asked, Future<void> Function(Pack input, PackCommit commit) use) {
    if (host.readsArchives) {
      run(() async {
        final (Pack input, PackCommit commit) = await _download(asked);
        newest[asked] = commit;
        await use(input, commit);
      });
      return;
    }
    panel(asked.title, (double w, double h) => bar(<Widget>[
      ArcaneItem(href: '${asked.archive}', external: true, child: const Text('Download ZIP')),
      action('Open ZIP', busy ? null : () => run(() async {
        final Uint8List? zip = await host.pick('zip');
        if (zip == null) return;
        final (Pack input, PackCommit commit) = await asked.read(host, zip);
        if (!mounted) return;
        closePanel();
        // An unknown commit may be older or newer than the known one. Only GitHub can tell.
        if (commit != official && commit != newest[asked]) newest.remove(asked);
        await use(input, commit);
        if (newest[asked] == null) lookForCommit();
      })),
    ], gap: 14), fits: true);
  }

  Future<(Pack, PackCommit)> _download(OfficialPack asked) async {
    void show(int bytes) {
      final (OfficialPack, String) next = (asked, bytes == 0 ? '' : fileSize(bytes));
      if (mounted && next != downloading) setState(() => downloading = next);
    }

    show(0);
    try {
      return await asked.download(host, report: show);
    } finally {
      downloading = null;
    }
  }

  /// Looks for a newer commit, or takes the one that is known.
  void updateOfficial() {
    final OfficialPack asked = official!.pack;
    if (newerCommit != null) return _fetch(asked, _takeCommit);
    run(() async {
      await _askNewest(asked);
      if (newerCommit == null) message = '${official!.title} is the newest commit.';
    });
  }

  Future<void> _takeCommit(Pack incoming, PackCommit commit) async {
    if (official == commit) {
      message = 'The project is at ${commit.title} already.';
      return;
    }
    packPictures.designs?.commit();
    final History steps = history!;
    await inspector.prepare(incoming);
    if (!mounted || history != steps || official == null) return;
    if (_updateTo(incoming).own.isEmpty) return restoreRevision(incoming, incoming, commit);
    panel('Update ${commit.pack.title}', (double w, double h) {
      final PackUpdate update = _updateTo(incoming);
      return stack(<Widget>[
        label('${official!.title}  →  ${commit.short}'),
        group(counted(update.own.length, 'own change'), flush: true),
        ListView.builder(
          height: math.min(update.own.length * _entryRow, math.max(_entryRow, h - 130)),
          itemCount: update.own.length,
          itemExtent: _entryRow,
          itemBuilder: (_, int i) => _ownRow(update, update.own[i]),
        ),
        bar(<Widget>[
          startControl(action('Keep my changes', () => restoreRevision(_updateTo(incoming).kept, incoming, commit), primary: true)),
          action('Discard my changes', () => restoreRevision(incoming, incoming, commit)),
          action('Cancel', closePanel, quiet: true),
        ]),
      ], gap: 8);
    }, fits: true);
  }

  PackUpdate _updateTo(Pack incoming) => PackUpdate(journal, journal.baseOf(pack)!, pack, incoming);

  Widget _ownRow(PackUpdate update, String file) => Row(spacing: 9, children: <Widget>[
    fileIcon(file),
    Expanded(child: stack(<Widget>[nameLabel(file), label(file, size: 11, muted: true)], gap: 1)),
    hint(
      update.both.contains(file)
          ? 'Changed in both'
          : !update.base.files.containsKey(file)
          ? 'Added'
          : !update.local.files.containsKey(file)
          ? 'Removed'
          : 'Changed',
    ),
  ]);

  /// The commit of the project, or the newer one that it can take.
  Widget commitControl({bool footer = false}) {
    final PackCommit? newer = newerCommit;
    final String name = newer == null ? official!.title : 'Update ${newer.pack.title} to ${newer.short}';
    return footer
        ? tool(name, updateOfficial, height: 22, active: newer != null)
        : action(name, busy ? null : updateOfficial, primary: newer != null);
  }
}
