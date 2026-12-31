part of 'studio.dart';

/// What a file says about chances and hours.
extension _RuleView on _Studio {
  Widget hourStrip(num start, num end) => stack([
    label(
      start == end
          ? (start == -1 ? 'Never active' : 'All day')
          : 'Active from $start to $end${start > end ? " across midnight" : ""}',
      bold: true,
    ),
    Row(
      spacing: 2,
      children: [
        for (int i = 0; i < 24; i++)
          Expanded(
            child: Tooltip(
              message: '$i:00',
              child: Container(
                height: 18,
                color: activeHour(start, end, i) ? paint.link : paint.border,
              ),
            ),
          ),
      ],
    ),
    Row(
      children: [
        for (final hour in ['00', '06', '12', '18'])
          Expanded(child: label(hour, mono: true, size: 11, muted: true)),
      ],
    ),
  ], gap: 3);

  /// Saves the table of chances of [doc], the open file, as a picture.
  Widget saveRules(Json doc) => tool(
    'Download',
    doc.isEmpty
        ? null
        : () => run(() => host.save(
            '${loadKey(path).split('/').last}-preview.png',
            RuleTable.of(pack, fileType, doc).picture(24, widget.atlas).png(),
          )),
    icon: ArcaneIcon.download,
  );

  /// The chances of the [files] that the open one refers to. They are in the window of the
  /// picture while it has one.
  List<Widget> linkedRules(String type, Object? keys) => <Widget>[
    if (keys is List && !previewDetached)
      for (final String file in <String?>[for (final Object? key in keys) if (key is String) targetPath(type, key)].nonNulls)
        if (pack.files.containsKey(file)) _linkedRules(file),
  ];

  Widget _linkedRules(String file) {
    RuleTable? table;
    try {
      final Json doc = pack.read(file);
      if (const <String>['loot', 'spawns', 'initialSpawns'].any((String key) => doc[key] is List)) {
        table = RuleTable.of(pack, Schemas.forPath(file), doc);
      }
    } on FormatException {
      // The file has a page of its own for what is wrong with it.
    }
    return stack(<Widget>[
      group(nameOf(file).full),
      if (table == null) inset(hint('No entries'), x: 8, y: 4) else ..._rules(table),
    ], gap: 0);
  }

  Widget ruleTable(RuleTable table, double height) => scroll(
    table.rows.isEmpty && table.hours == null ? hint('No settings') : stack(_rules(table), gap: 0),
    height,
    padding: 8,
  );

  List<Widget> _rules(RuleTable table) => <Widget>[
    if (table.hours case (:final num start, :final num end))
      Padding(padding: const EdgeInsets.fromLTRB(8, 0, 8, 6), child: hourStrip(start, end)),
    for (final RuleRow row in table.rows) _ruleRow(row),
  ];

  Widget _ruleRow(RuleRow row) => Container(
    height: 32,
    padding: const EdgeInsets.symmetric(horizontal: 8),
    child: stack([
      SizedBox(
        height: 28,
        child: Row(
          spacing: 12,
          children: <Widget>[
            if (row.item case final ItemFace item) itemPicture(item, 24),
            Expanded(child: label(row.name)),
            label(row.value, muted: true, size: 12),
          ],
        ),
      ),
      if (row.share case final double share) shareBar(share),
    ], gap: 0),
  );

  Widget shareBar(double share) => SizedBox(
    height: 2,
    child: LayoutBuilder(
      builder: (BuildContext _, BoxConstraints bounds) => Row(
        children: <Widget>[
          Container(width: math.max(1, bounds.maxWidth * math.min(1, share)), height: 2, color: paint.link),
        ],
      ),
    ),
  );
}
