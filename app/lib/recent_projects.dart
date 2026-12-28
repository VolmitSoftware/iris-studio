part of 'studio.dart';

extension _RecentProjects on _Studio {
  /// Where the folders of the linked drafts are.
  Future<void> readPlaces() async {
    await folderClosed;
    final Map<String, String> found = <String, String>{...?await host.folders?.places()};
    if (mounted) setState(() => draftFolders = found);
  }

  /// When the draft was saved, and the server, the folder or the commit that it comes from.
  List<String> _draftNotes(String id) {
    final List<String> parts = recent[id]!.split('  ·  ');
    final List<String>? folder = draftFolders[id]?.split(RegExp(r'[/\\]'));
    return <String>[
      ...parts.skip(1).take(1),
      ?switch (servers.drafts[id]) {
        final LinkedDraft server? => servers.nameOf(server.id),
        null => folder == null ? parts.elementAtOrNull(2) : folder.skip(math.max(0, folder.length - 2)).join('/'),
      },
    ];
  }

  Widget recentProject(String id, String name) {
    final List<String> notes = _draftNotes(id);
    return Row(children: <Widget>[
      Expanded(
        child: _Press(
          <String>[name, ...notes].join('  ·  '),
          busy ? null : () => run(() => reopenDraft(id)),
          fill: true,
          height: 32 + notes.length * 16,
          padding: 8,
          tip: draftFolders[id],
          child: stack(<Widget>[
            label(name),
            for (final String note in notes) label(note, muted: true, size: 11),
          ], gap: 2),
        ),
      ),
      tool(
        'Duplicate $name',
        busy
            ? null
            : () => run(() async {
                sketches.prepare();
                final Pack copy = (await storedDraft(id)).pack;
                if (!mounted) return;
                load(copy);
                unawaited(copyMods(id));
              }),
        icon: ArcaneIcon.copy,
      ),
      tool('Remove $name', busy ? null : () => removeProject(id, name), icon: ArcaneIcon.trash2),
    ]);
  }

  void removeProject(String id, String name) => panel(
    'Remove project',
    (double w, double h) => stack(<Widget>[
      stack(<Widget>[
        label(name, bold: true),
        for (final String note in _draftNotes(id).take(draftFolders.containsKey(id) ? 1 : 2)) label(note, muted: true, size: 12),
      ], gap: 2),
      if (draftFolders[id] case final String folder?) label('The folder stays: $folder', wrap: true),
      bar(<Widget>[
        startControl(action('Remove', () {
          closePanel();
          run(() => _removeDraft(id));
        }, primary: true)),
        action('Cancel', closePanel, quiet: true),
      ]),
    ]),
    fits: true,
  );

  Future<void> _removeDraft(String id) async {
    await saving;
    await folderClosed;
    await servers.forgetDraft(id);
    await host.drafts.delete(id);
    recent.remove(id);
    draftFolders.remove(id);
    await Future.wait(<Future<void>>[?host.folders?.forget(id), host.erase('workspace-$id'), host.erase('speed-$id'), host.mods.forget(id)]);
  }
}
