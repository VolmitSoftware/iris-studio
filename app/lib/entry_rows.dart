part of 'studio.dart';

/// Lists whose entries open in place.
extension _EntryRows on _Studio {
  String _openKey(_Fields entry) => '${entry.file}/${entry.trail.join('/')}';

  /// The entries at [field] of [owner]. One that lives in a file of its own opens there.
  List<Widget> entryRows(_Fields owner, String field, String noun, Widget Function(_Fields own, Json row, int i) entry) {
    final Object? rows = owner.get(field);
    return <Widget>[
      if (rows is List)
        for (final (int i, Object? row) in rows.indexed)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 2,
            children: [
              Expanded(
                child: row is Json
                    ? entry(owner.child(field).child(i, prefix: '$noun ${i + 1}'), row, i)
                    : rowItem(
                        'Open ${called('$row.json')}',
                        () => pack.files.containsKey('$row.json') ? openResource('$row.json') : owner.child(field).open(i),
                        text: nameOf('$row.json').full,
                        leading: fileIcon('$row.json'),
                        trailing: ArcaneIcon.externalLink(size: IconSize.xs),
                        height: 32,
                      ),
              ),
              tool('Remove ${noun.toLowerCase()} ${i + 1}', () => owner.removeAt(field, i), icon: ArcaneIcon.x, height: 32),
            ],
          ),
    ];
  }

  Widget entryRow(
    _Fields own,
    String noun,
    int i, {
    required String text,
    required List<String> facts,
    required List<Widget> Function() settings,
    Widget? leading,
  }) {
    final String key = _openKey(own), name = '${noun.toLowerCase()} ${i + 1}';
    final bool open = openEntry == key;
    return stack([
      rowItem(
        'Settings of $name',
        () => setState(() => openEntry = open ? '' : key),
        text: text,
        leading: leading,
        active: open,
        height: 32,
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 6,
          children: [
            label(facts.join(' · '), size: 12, muted: true),
            (open ? ArcaneIcon.chevronDown : ArcaneIcon.chevronRight)(size: IconSize.xs),
          ],
        ),
      ),
      if (open)
        Padding(
          padding: const EdgeInsets.only(left: 12, bottom: 6),
          child: stack([
            ...settings(),
            bar([tool('All settings of $name', own.open, icon: ArcaneIcon.pencil, tip: 'All settings')]),
          ], gap: 6),
        ),
    ], gap: 4);
  }

  Widget headroom(_Fields own) =>
      own.child('headroom', prefix: '${own.prefix} headroom').ends('Headroom', const <(String, num, String)>[
        ('min', IrisHeadroom.min, 'Min'),
        ('max', IrisHeadroom.max, 'Max'),
      ]);
}
