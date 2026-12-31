part of 'studio.dart';

typedef _Location = ({
  List<dynamic> trail,
  String pane,
  String filter,
  String selected,
});

typedef _Visit = ({
  String tab,

  /// What opens a page that is no file.
  String place,
  String layer,
  String file,
  String pane,
  String part,
  String trail,
  String filter,
  String selected,
});

/// Navigation is independent of the pack's undo journal. Keep the last
/// selection for each visit without adding a stop per typed character.
class _Visits {
  final entries = <_Visit>[];
  int cursor = -1;
  void clear() {
    entries.clear();
    cursor = -1;
  }

  void record(_Studio app) {
    final resource = app.tab == 'Resources';
    final next = (
      tab: app.tab,
      place: resource ? '' : app.tab == 'Maps' && app.inRegion && app.regionCaves ? _caveWindow : app._shownPlace,
      layer: app.onMap ? app.layer : '',
      file: resource ? app.path : app.tab == 'Noise' ? app.atlasUI.style : '',
      pane: resource ? app.pane : '',
      part: resource ? app.shownPart : '',
      trail: resource ? jsonEncode(app.crumbs) : '',
      filter: resource ? app.filter : '',
      selected: resource ? app.selectedKey : '',
    );
    if (cursor >= 0) {
      final old = entries[cursor];
      if (old.tab == next.tab &&
          old.place == next.place &&
          old.layer == next.layer &&
          old.file == next.file &&
          old.pane == next.pane &&
          old.trail == next.trail) {
        entries[cursor] = next;
        return;
      }
    }
    entries.length = cursor + 1;
    entries.add(next);
    if (entries.length > 200) entries.removeAt(0);
    cursor = entries.length - 1;
  }

  bool move(_Studio app, int step) {
    if (app.history == null ||
        app.busy ||
        app.dialog != null ||
        app.drawer.isNotEmpty ||
        app.choose != null ||
        app.draft != null) {
      return false;
    }
    for (int i = cursor + step; i >= 0 && i < entries.length; i += step) {
      final next = entries[i];
      if (next.tab == 'Resources' && !app.opens(next.file)) {
        continue;
      }
      cursor = i;
      if (next.tab == 'Resources') {
        app.openResource(
          next.file,
          trail: jsonDecode(next.trail),
          section: next.pane,
          part: next.part,
        );
        app.setState(() {
          app.filter = next.filter;
          app.selectedKey = next.selected;
          app.revealBranch = true;
        });
      } else if (next.layer.isNotEmpty) {
        app.showLayer(next.layer);
      } else {
        app.goTo(next.place);
        if (next.tab == 'Noise') app.setState(() => app.atlasUI.style = next.file);
      }
      return true;
    }
    return false;
  }
}

class _FileTab extends StatefulWidget {
  final _Studio app;
  final String file;
  final bool active;

  /// The most that it takes. A shorter name makes it narrower.
  final double width;
  const _FileTab(this.app, this.file, this.active, this.width, {super.key});

  static const double _least = 122, _around = 74;
  @override
  State<_FileTab> createState() => _FileTabState();
}

class _FileTabState extends State<_FileTab> {
  bool hovered = false;
  @override
  Widget build(BuildContext context) {
    final app = widget.app, file = widget.file, active = widget.active;
    final paint = StudioColors(context.isDark);
    void close() => app.closeEditor(file);
    final face = Container(
      color: active
          ? paint.editor
          : hovered
          ? paint.hover
          : paint.panel,
      child: Stack(
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _Press(
                'Switch to ${app.called(file)}',
                () => app.returnToEditor(file),
                flat: true,
                height: _editorHeader,
                padding: 10,
                tip: app.called(file),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 7,
                  children: [
                    app.fileIcon(file),
                    Container(
                      constraints: BoxConstraints(minWidth: _FileTab._least - _FileTab._around, maxWidth: widget.width - _FileTab._around),
                      child: label(app.nameOf(file).full, muted: !active && !hovered),
                    ),
                  ],
                ),
              ),
              tool(
                'Close ${app.called(file)}',
                close,
                icon: ArcaneIcon.x,
                padding: 4,
                height: 22,
              ),
              const SizedBox(width: 6),
              Container(width: 1, height: _editorHeader, color: paint.divider),
            ],
          ),
          if (active)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: 2,
              child: Container(color: paint.accent),
            ),
        ],
      ),
    );
    final trigger = PlatformSlot(
      editorTabSlot,
      EditorTabSurface(face, close, (value) {
        if (mounted && value != hovered) setState(() => hovered = value);
      }),
      fallback: face,
    );
    final files = app.editors.keys.toList();
    final at = files.indexOf(file);
    if (at < 0) return trigger;
    MenuItemAction closeGroup(String title, Iterable<String> group) {
      final targets = group.toSet();
      return MenuItemAction(
        label: title,
        disabled: targets.isEmpty,
        onSelect: () => app.closeEditors(targets, keep: file),
      );
    }
    return ArcaneContextMenu(
      trigger: trigger,
      items: [
        MenuItemAction(label: 'Close tab', onSelect: close),
        const MenuItemSeparator(),
        closeGroup('Close other tabs', files.where((name) => name != file)),
        closeGroup('Close tabs to the left', files.take(at)),
        closeGroup('Close tabs to the right', files.skip(at + 1)),
      ],
    );
  }
}

extension _WorkspaceTools on _Studio {
  void rememberEditor() {
    if (tab != 'Resources' || file == null) return;
    editors[openTab] = (
      trail: List.of(crumbs),
      pane: pane,
      filter: filter,
      selected: selectedKey,
    );
    recentEditors
      ..remove(openTab)
      ..add(openTab);
    trimEditors();
  }

  void trimEditors() {
    const limit = 15;
    if (editors.length <= limit) return;
    forgetEditors(recentEditors.take(editors.length - limit).toSet());
  }

  void forgetEditors(Set<String> files) {
    if (files.isEmpty) return;
    recentEditors.removeAll(files);
    for (final name in files) {
      editors.remove(name);
      expandedSettings.remove(name);
    }
  }

  /// Undo and redo of a rename take a file away and bring another one of its type.
  void followRename(Pack before) {
    final Set<String> changed = pack.files.difference(before.files);
    final List<String> gone = changed.where((String file) => !pack.files.containsKey(file)).toList();
    final List<String> added = changed.where((String file) => !before.files.containsKey(file)).toList();
    for (final String from in gone) {
      bool alike(String file) => Schemas.forPath(file) == Schemas.forPath(from);
      if (gone.where(alike).length > 1) continue;
      if (added.where(alike).toList() case <String>[final String to]) renameEditor(from, to);
    }
  }

  /// The page of [from] and its tab stay as they are when the file is called [to].
  void renameEditor(String from, String to) {
    if (from == to) return;
    if (path == from) {
      path = to;
      if (tab == 'Resources') leadToFile();
    }
    if (picked == from) picked = to;
    if (doorUI.object == from) doorUI.object = to;
    pictures.rename(from, to);
    final Map<String, _Location> tabs = <String, _Location>{
      for (final MapEntry<String, _Location> tab in editors.entries) tab.key == from ? to : tab.key: tab.value,
    };
    final List<String> order = <String>[for (final String file in recentEditors) file == from ? to : file];
    editors
      ..clear()
      ..addAll(tabs);
    recentEditors
      ..clear()
      ..addAll(order);
    if (expandedSettings.remove(from) case final Set<String> open?) expandedSettings[to] = open;
    if (resourceCameras.remove(from) case final SliceCamera camera?) resourceCameras[to] = camera;
  }

  void returnToEditor(String target) {
    if (tab == 'Resources' && target == openTab) return setState(leadToFile);
    if (target == _waterTab) return openKind(PackKind.water);
    final saved = editors[target];
    if (saved == null) {
      openResource(target);
      return;
    }
    openResource(
      target,
      trail: saved.trail,
      section: saved.pane,
    );
    if (crumbs.length == saved.trail.length) {
      setState(() {
        filter = saved.filter;
        selectedKey = saved.selected;
        revealBranch = true;
      });
    }
  }

  void closeEditor(String target) {
    final files = editors.keys.where(opens).toList();
    final at = files.indexOf(target);
    if (at < 0) return;
    final next = files.length == 1 ? null : files[at > 0 ? at - 1 : 1];
    closeEditors({target}, keep: next);
  }

  void closeEditors(Set<String> targets, {required String? keep}) {
    if (keep != null && !editors.containsKey(keep)) return;
    if (targets.contains(openTab)) {
      if (keep == null) {
        goTo(mapView);
      } else {
        returnToEditor(keep);
      }
    }
    setState(() => forgetEditors(targets));
  }

  Widget editorTabs(double width) {
    final files = editors.keys.where(opens).toList();
    final slots = math.max(1, (width - 34) ~/ 142);
    final start = (files.indexOf(openTab) - slots + 1).clamp(0, files.length);
    final visible = files.skip(start).take(slots);
    final tabWidth = math.min(240.0, (width - 34) / visible.length);
    return part((width, openTab, index.names, mods.all, files.join('\n')), () => Container(
      color: paint.panel,
      height: _editorHeader,
      child: Row(
        children: [
          for (final file in visible)
            _FileTab(
              this,
              file,
              file == openTab,
              tabWidth,
              key: ValueKey(file),
            ),
          const Spacer(),
          if (visible.length < files.length) tool(
            'Open editors',
            () => pickChoice(
              'Open editors',
              openTab,
              Choices.of(<Choice>[
                for (final String file in files) Choice(file, nameOf(file).what, file, nameOf(file).full),
              ]),
              returnToEditor,
            ),
            icon: ArcaneIcon.chevronDown,
          ),
        ],
      ),
    ));
  }
}
