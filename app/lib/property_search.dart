part of 'studio.dart';

/// The search of the settings page beyond the level that it shows.
class _SettingSearch {
  Object? _key, _asked;
  List<SettingPath> _inside = const <SettingPath>[], _outside = const <SettingPath>[], _found = const <SettingPath>[];

  /// Counts how often the keys asked for the search field, which takes the cursor once.
  int asked = 0;
  bool focuses = false;

  void focus() {
    asked++;
    focuses = true;
  }

  /// The settings of [document] with [query] that are not directly at [from], those inside of it first.
  List<SettingPath> find(Schemas schemas, String type, Object? document, List<dynamic> from, String query, {required bool setOnly}) {
    final Object key = (schemas, type, document, jsonEncode(from));
    if (_key != key) {
      _key = key;
      _asked = null;
      _inside = <SettingPath>[
        for (final SettingPath path in SettingPath.discover(schemas, type, document, from: from))
          if (path.steps.length > from.length + 1) path,
      ];
      _outside = from.isEmpty
          ? const <SettingPath>[]
          : <SettingPath>[
              for (final SettingPath path in SettingPath.discover(schemas, type, document))
                if (!path.isIn(from)) path,
            ];
    }
    final Object asked = (query, setOnly);
    if (_asked == asked) return _found;
    _asked = asked;
    return _found = <SettingPath>[
      ...SettingPath.search(_inside, query, setOnly: setOnly),
      ...SettingPath.search(_outside, query, setOnly: setOnly),
    ];
  }
}

extension _PropertySearch on _Studio {
  /// Puts the cursor into the search of the settings.
  void findSetting() => setState(() {
    pane = 'Settings';
    settingSearch.focus();
  });

  /// Shows the setting at [found], after making the ones around it that are not there yet.
  void _openFound(SettingPath found, dynamic document) {
    try {
      final List<dynamic> trail = <dynamic>[...found.steps]..removeLast();
      if (found.buildsParents) {
        final Object after = found.create(widget.schemas, fileType, document, index.firstKey) as Object;
        change(() => history!.edit(pack.write(path, after)));
      }
      setState(() {
        crumbs
          ..clear()
          ..addAll(trail);
        selectedKey = found.key;
        allKeys = revealBranch = true;
        filter = '';
        if (found.buildsParents) message = 'Created ${found.label} with its initial value. Undo removes the new branch.';
      });
    } on FormatException catch (e) {
      setState(() => message = e.message);
    }
  }

  /// A setting of another level. The page goes there.
  Widget foundRow(SettingPath found, dynamic document, {required bool tall}) => part((path, index, found, tall), () {
    final String text = found.exists ? describe(path, found.steps, found.value) : 'Available';
    final Widget name = label(found.label, mono: true, size: 12, muted: !found.exists);
    final Widget value = label(text, size: tall ? 11 : 12, muted: true);
    return inset(
      _Press(
        '${found.buildsParents ? 'Add path' : 'Locate'} ${found.label}',
        () => _openFound(found, document),
        fill: true,
        height: tall ? 64 : 34,
        padding: 8,
        tip: <String>[found.label, if (found.schema.doc.isNotEmpty) found.schema.doc].join('\n'),
        child: Row(spacing: 8, children: <Widget>[
          (found.exists ? ArcaneIcon.arrowRight : ArcaneIcon.plus)(size: IconSize.xs),
          Expanded(
            child: tall
                ? stack(<Widget>[name, value], gap: 4)
                : Row(spacing: 12, children: <Widget>[
                    Expanded(flex: 3, child: name),
                    Expanded(flex: 2, child: value),
                  ]),
          ),
        ]),
      ),
      x: 2,
      y: 1,
    );
  });
}
