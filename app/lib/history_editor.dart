part of 'studio.dart';

extension _HistoryEditor on _Studio {
  void nameRevision(Pack version) {
    var name = journal.named[version] ?? '';
    panel(
      'Name version',
      (w, h) => scroll(
        stack([
          TextInput(
            label: 'Version name',
            value: name,
            placeholder: 'Before changing the coast',
            onChanged: (v) => setState(() => name = v),
          ),
          hint(
            'Named versions remain available if you undo an edit and start a different revision.',
          ),
          bar([
            action(
              'Save version',
              name.trim().isEmpty
                  ? null
                  : () {
                      journal.named[version] = name.trim();
                      closePanel();
                      persist();
                    },
              primary: true,
            ),
            if (journal.named.containsKey(version) &&
                history!.versions.contains(version))
              action('Remove name', () {
                journal.named.remove(version);
                closePanel();
                persist();
              }),
            action('Cancel', closePanel),
          ]),
        ]),
        h,
      ),
    );
  }

  /// [base] and [commit] are what [value] continues, when it is a version of an official pack.
  void restoreRevision(Pack value, [Pack? base, PackCommit? commit]) {
    closePanel();
    change(() {
      history!.edit(value);
      if (base != null && commit != null) journal.start(value, base, commit);
      crumbs.clear();
      filter = selectedKey = '';
    });
  }

  Iterable<String> fileDifference(
    String selected,
    Uint8List? a,
    Uint8List? b,
  ) sync* {
    if (a == null) {
      yield 'Added   ·   ${counted(b!.length, 'byte')}';
      return;
    }
    if (b == null) {
      yield 'Removed   ·   ${counted(a.length, 'byte')}';
      return;
    }
    if (selected.endsWith('.json')) {
      try {
        final left = jsonDecode(utf8.decode(a)),
            right = jsonDecode(utf8.decode(b));
        final Iterable<String> rows = _changes(selected, (left, right), left, right, const <Object>[]);
        if (rows.isEmpty) {
          yield 'Formatting or key order changed.';
          return;
        }
        yield* rows;
        return;
      } on FormatException {
        /* A malformed document is still recoverable. */
      }
    }
    yield '${a.length} → ${counted(b.length, 'byte')}';
  }

  /// What is different between the values [a] and [b] at [trail] in the two documents of
  /// [file], with the settings in words and names for files.
  Iterable<String> _changes(String file, (Object?, Object?) docs, Object? a, Object? b, List<Object> trail) sync* {
    String text(Object? doc, Object? value, List<Object> at) => summary(
      value,
      named: (List<Object> inner, String text) {
        final Setting setting = widget.schemas.resolve(
          widget.schemas.at(Schemas.forPath(file), doc, <Object>[...at, ...inner]),
          text,
        );
        return switch (_linkedFile(setting, text)) {
          final String target => nameOf(target).full,
          null => null,
        };
      },
    );
    if (a is Json && b is Json) {
      for (final String key in <String>{...a.keys, ...b.keys}) {
        final List<Object> at = <Object>[...trail, key];
        if (!a.containsKey(key)) {
          yield '${settingTitle(at)}   Added   ${text(docs.$2, b[key], at)}';
        } else if (!b.containsKey(key)) {
          yield '${settingTitle(at)}   Removed   ${text(docs.$1, a[key], at)}';
        } else {
          yield* _changes(file, docs, a[key], b[key], at);
        }
      }
    } else if (a is List && b is List) {
      for (int i = 0; i < math.max(a.length, b.length); i++) {
        final List<Object> at = <Object>[...trail, i];
        if (i >= a.length) {
          yield '${settingTitle(at)}   Added   ${text(docs.$2, b[i], at)}';
        } else if (i >= b.length) {
          yield '${settingTitle(at)}   Removed   ${text(docs.$1, a[i], at)}';
        } else {
          yield* _changes(file, docs, a[i], b[i], at);
        }
      }
    } else if (a != b) {
      yield '${settingTitle(trail)}   ${text(docs.$1, a, trail)}  →  ${text(docs.$2, b, trail)}'.trim();
    }
  }

  List<Widget> comparisonDetails(
    String file,
    Uint8List? from,
    Uint8List? to,
    int shown,
    void Function() expand,
  ) {
    final changes = fileDifference(file, from, to).take(shown + 1).toList();
    return [
      nameLabel(file, bold: true),
      for (final line in changes.take(shown))
        label(line, size: 12, wrap: true),
      if (changes.length > shown) action('Show more changes', expand),
      if (file.endsWith('.iob') || file.endsWith('.png'))
        bar([
          for (final data in [from, to].nonNulls) revisionImage(file, data),
        ]),
    ];
  }

  void versionDetails(Pack version, String title) {
    final latest = pack;
    final same = latest == version;
    final i = history!.versions.indexOf(version);
    final before = same && i > 0 ? history!.versions[i - 1] : latest;
    final paths = journal.changed(before, version);
    String selected = paths.firstOrNull ?? '';
    String query = '';
    var shown = 60;
    panel(title, (w, h) {
      final matching = paths
          .where((s) => '$s ${called(s)}'.toLowerCase().contains(query.trim().toLowerCase()))
          .toList();
      final from = before.files[selected], to = version.files[selected];
      return scroll(
        stack([
          hint(
            same
                ? 'Previous revision → current revision'
                : 'Current revision → $title',
          ),
          if (before.key != version.key)
            label('Dimension   ${before.key} → ${version.key}', wrap: true),
          if (paths.isEmpty) hint('No file differences.'),
          if (paths.length > 6)
            searchBox(
              'Find change',
              query,
              (v) => setState(() => query = v),
            ),
          if (matching.isNotEmpty)
            ListView.builder(
              key: ValueKey('changed-$query'),
              itemCount: matching.length,
              itemExtent: 30,
              height: math.min(155.0, 30.0 * matching.length),
              itemBuilder: (_, n) {
                final file = matching[n];
                return rowItem(
                  'Compare ${called(file)}',
                  () => setState(() {
                    selected = file;
                    shown = 60;
                  }),
                  text: nameOf(file).full,
                  leading: fileIcon(file),
                  active: selected == file,
                  trailing: hint(
                    !before.files.containsKey(file)
                        ? 'Added'
                        : !version.files.containsKey(file)
                        ? 'Removed'
                        : 'Changed',
                  ),
                );
              },
            ),
          if (selected.isNotEmpty) ...[
            rule(),
            ...comparisonDetails(
              selected,
              from,
              to,
              shown,
              () => setState(() => shown += 60),
            ),
          ],
          rule(),
          bar([
            if (!same && paths.isNotEmpty)
              action(
                'Restore version',
                () => restoreRevision(version.edit(const {}), journal.baseOf(version), journal.commitOf(version)),
                primary: true,
              ),
            if (!same &&
                selected.isNotEmpty &&
                to != null &&
                version.key == latest.key)
              action(
                'Restore ${nameOf(selected).title}',
                () => restoreRevision(latest.write(selected, to)),
              ),
            action('Open as copy', () {
              closePanel();
              setState(() => load(version));
            }),
            action(
              'Save version ZIP',
              () => run(() async {
                await saveArchive('${version.key}-version.zip', version);
              }),
            ),
            action('Close', closePanel),
          ]),
          if (!same)
            hint(
              'Restore adds a revision. Undo returns to this draft. Restoring a single file leaves its dependencies unchanged.',
            ),
        ]),
        h,
        id: 'compare-$title',
      );
    });
  }

  Widget revisionImage(String file, Uint8List bytes) => file.endsWith('.iob')
      ? objectThumb(bytes, file, width: 135, height: 116)
      : _Drawn(
          bytes,
          null,
          () {
            Pixels.decode(bytes);
            return PngImage(bytes);
          },
          alt: nameOf(file).full,
          width: 135,
          height: 116,
        );

  Widget versions(double w, double h) {
    final session = history!;
    final all = session.versions;
    final saved = journal.named.entries.toList().reversed.toList();
    Widget row(
      Pack version,
      String title,
      String subtitle, {
      bool current = false,
    }) {
      return Row(
        children: [
          Expanded(
            child: _Press(
              'Compare $title',
              () => versionDetails(version, title),
              fill: true,
              height: 52,
              active: current,
              child: stack([
                label(title, bold: true),
                label(subtitle, size: 11, muted: true),
              ], gap: 3),
            ),
          ),
          tool(
            'Name $title',
            () => nameRevision(version),
            icon: ArcaneIcon.pencil,
          ),
          tool(
            'Review $title',
            () => versionDetails(version, title),
            icon: ArcaneIcon.gitCompare,
          ),
        ],
      );
    }

    return scroll(
      inset(
        stack([
          heading('Project history'),
          if (historyWarning.isNotEmpty) hint(historyWarning),
          hint(
            'Choose a revision to compare it with your draft. Version history stays on this device and is excluded from the pack.',
          ),
          bar([
            action('Name version', () => nameRevision(pack), primary: true),
            if (session.canUndo)
              action('Previous revision', () => revision(-1)),
            if (session.canRedo) action('Next revision', () => revision(1)),
          ]),
          if (saved.isNotEmpty) ...[
            group('Named versions'),
            ListView.builder(
              itemCount: saved.length,
              itemExtent: 56,
              height: math.min(math.max(112.0, h * .25), saved.length * 56.0),
              itemBuilder: (_, i) {
                final mark = saved[i];
                return row(
                  mark.key,
                  mark.value,
                  journal.timestamp(mark.key),
                  current: mark.key == pack,
                );
              },
            ),
          ],
          rule(),
          group('Revisions'),
          ListView.builder(
            key: ValueKey('revisions-${all.length}'),
            itemCount: all.length,
            itemExtent: 56,
            height: math.min(
              math.max(
                168.0,
                h -
                    205 -
                    math.min(math.max(112.0, h * .25), saved.length * 56.0),
              ),
              all.length * 56.0,
            ),
            itemBuilder: (_, n) {
              final i = all.length - 1 - n;
              final v = all[i];
              return row(
                v,
                'Revision ${session.dropped + i + 1}${journal.named.containsKey(v) ? "   ·   ${journal.named[v]}" : ""}',
                '${journal.timestamp(v)}    ${i > 0
                    ? revisionCaption(all[i - 1], v)
                    : session.dropped > 0
                    ? ""
                    : journal.commitOf(v)?.title ?? "Opened project"}',
                current: i == session.index,
              );
            },
          ),
        ], gap: 4),
        x: 16,
        y: 12,
      ),
      h,
      id: 'history',
    );
  }

  String revisionCaption(Pack a, Pack b) {
    if (journal.commitOf(b) case final PackCommit commit when commit != journal.commitOf(a)) return commit.title;
    final List<String> paths = journal.changed(a, b);
    if (paths.isEmpty) {
      return a.key == b.key ? 'No changes' : 'Pack renamed';
    }
    return paths.length == 1
        ? called(paths.first)
        : '${counted(paths.length, 'file')}   ·   ${called(paths.first)}';
  }
}
