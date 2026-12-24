part of 'studio.dart';

extension _PropertySearch on _Studio {
  void searchNested({String? initial}) {
    if (file == null || !path.endsWith('.json')) return;
    final schemas = widget.schemas;
    dynamic doc;
    try {
      doc = jsonDecode(utf8.decode(pack.files[path]!));
    } on FormatException {
      setState(() => message = 'Open a readable JSON resource first.');
      return;
    }
    var term = initial ?? filter.trim();
    var setOnly = false;
    final catalog = SettingPath.discover(schemas, fileType, doc, from: crumbs);
    final start = List.of(crumbs);
    final ListTop top = ListTop();
    late List<SettingPath> found;
    void find() => found = SettingPath.search(catalog, term, setOnly: setOnly);
    find();
    void open(SettingPath entry) {
      try {
        final trail = [...entry.steps]..removeLast();
        if (entry.buildsParents) {
          final after = entry.create(schemas, fileType, doc, index.firstKey);
          change(() => history!.edit(pack.write(path, after)));
        }
        closePanel();
        setState(() {
          crumbs
            ..clear()
            ..addAll(trail);
          selectedKey = entry.key;
          allKeys = revealBranch = true;
          filter = '';
          pane = 'Settings';
          if (entry.buildsParents) {
            message =
                'Created ${entry.label} with its initial value. Undo removes the new branch.';
          }
        });
      } on FormatException catch (e) {
        setState(() => message = e.message);
      }
    }

    panel('Find nested settings', (width, height) {
      return stack([
        searchBox(
          'Search keys, paths and values',
          term,
          (s) => setPanel(() {
            term = s;
            find();
          }),
          autofocus: true,
        ),
        Row(
          children: [
            Expanded(
              child: label(
                '${counted(found.length, 'match', 'matches')} in ${start.isEmpty ? nameOf(path).full : settingTitle(start)}',
                size: 12,
                muted: true,
              ),
            ),
            tool(
              'All keys',
              () => setPanel(() {
                setOnly = false;
                find();
              }),
              active: !setOnly,
            ),
            tool(
              'Set only',
              () => setPanel(() {
                setOnly = true;
                find();
              }),
              active: setOnly,
            ),
          ],
        ),
        rule(),
        if (found.isEmpty)
          hint(
            'No matching settings in this branch. Return to Root to search the whole resource.',
          )
        else
          ListView.builder(
            key: top.keyFor((term, setOnly)),
            onScroll: top.scrolled,
            itemExtent: 54,
            itemCount: found.length,
            height: math.max(24, height - 106),
            itemBuilder: (_, i) => part(found[i], () {
              final row = found[i];
              final short = row.exists
                  ? describe(path, row.steps, row.value)
                  : row.schema.doc;
              final action = row.buildsParents ? 'Add path' : 'Locate';
              return _Press(
                '$action ${row.label}',
                () => open(row),
                fill: true,
                height: 52,
                tip: row.label,
                padding: 6,
                child: Row(
                  spacing: 8,
                  children: [
                    if (row.exists)
                      fileIcon(path)
                    else
                      ArcaneIcon.plus(size: IconSize.sm),
                    Expanded(
                      child: stack([
                        label(row.label, mono: true, size: 12),
                        label(
                          '${row.schema.label}   ·   ${row.exists ? "Set" : "Available"}   $short',
                          muted: true,
                          size: 11,
                        ),
                      ], gap: 4),
                    ),
                    label(action, color: paint.link, size: 12),
                  ],
                ),
              );
            }),
          ),
      ], gap: 6);
    });
  }
}
