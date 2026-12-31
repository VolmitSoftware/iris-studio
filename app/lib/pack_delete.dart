part of 'studio.dart';

extension _Deletion on _Studio {
  /// What the Delete key takes: the selected objects or part, or the open file.
  bool deleteSelected() {
    if (tab == 'Resources' && removeSelectedPart()) return true;
    if (tab == 'Resources' && path.startsWith(_modTab)) return deleteMod();
    final List<String> files = wallShown
        ? wallUI.wall(index).filesOf(wallUI.selected)
        : <String>[if (tab == 'Resources' && file != null && path != pack.dimension) path];
    if (files.isEmpty) return false;
    deleteFiles(files);
    return true;
  }

  /// Takes [files] out of the pack, with everything that is a part of them, once the panel
  /// that names them is confirmed.
  void deleteFiles(List<String> files) {
    final List<String> gone = index.names.withParts(files).toList();
    // Doors that go alone leave nothing behind.
    final List<Link> links = outsideLinks(index, gone).where((Link link) => link.type != doorType).toList();
    void delete() {
      final String? next = _besides(gone);
      closePanel();
      change(() {
        history!.edit(index.without(gone));
        if (wallShown) wallUI.stopSelecting();
      });
      if (next != null) openResource(next);
    }

    panel('Delete ${gone.length == 1 ? nameOf(gone.single).kind.noun : counted(gone.length, 'file')}', (double w, double h) {
      final double room = math.max(_entryRow, h - 96);
      final double rows = math.min(gone.length * _entryRow, links.isEmpty ? room : math.max(_entryRow, room * .5));
      return stack(<Widget>[
        ListView.builder(
          height: rows,
          itemCount: gone.length,
          itemExtent: _entryRow,
          itemBuilder: (_, int i) => _goneRow(gone[i]),
        ),
        if (links.isNotEmpty) hint('This will leave ${counted(links.length, 'broken reference')}.'),
        bar(<Widget>[
          startControl(action('Delete', delete, primary: true)),
          action('Cancel', closePanel, quiet: true),
        ]),
        if (links.isNotEmpty) ...<Widget>[
          group('Used by', flush: true),
          ListView.builder(
            height: math.max(_entryRow, math.min(links.length * _entryRow, room - rows - 24)),
            itemCount: links.length,
            itemExtent: _entryRow,
            itemBuilder: (_, int i) => linkRow(links[i]),
          ),
        ],
      ], gap: 8);
    }, fits: true);
  }

  Widget _goneRow(String file) {
    final int variants = index.variantsOf(file);
    return Row(spacing: 9, children: <Widget>[
      filePicture(file, 32),
      Expanded(child: stack(<Widget>[
        nameLabel(file),
        label(<String>[file, if (variants > 1) counted(variants, 'variant')].join('   ·   '), size: 11, muted: true),
      ], gap: 1)),
    ]);
  }

  /// What the editor shows once [gone] is deleted: what the open file was a part of, or the
  /// next entry of the list. Null when the open file stays.
  String? _besides(List<String> gone) {
    if (tab != 'Resources' || !gone.contains(path)) return null;
    final PackNames names = index.names;
    final String entry = names.entryOf(path);
    if (!gone.contains(entry)) return entry;
    final List<String> shown = _listed(nameOf(entry).kind) ?? const <String>[];
    final List<String> files = shown.contains(entry) ? shown : names.sorted(nameOf(entry).kind);
    final int at = files.indexOf(entry);
    return files.skip(at + 1).followedBy(files.take(math.max(0, at)).toList().reversed).where((String file) => !gone.contains(file)).firstOrNull ??
        pack.dimension;
  }

  /// All that can be done with a file as a whole.
  List<ArcaneMenuItem> fileMenu(String file) {
    if (file.startsWith(_modTab)) return modMenu(file.substring(_modTab.length));
    final String type = Schemas.forPath(file);
    return <ArcaneMenuItem>[
      MenuItemAction(label: 'Rename', onSelect: () => renameResource(file)),
      MenuItemAction(label: 'Duplicate', onSelect: () => duplicateResource(file)),
      if (type != doorType && (widget.schemas.root(type).isNotEmpty || type == 'images' || type == 'objects'))
        MenuItemAction(label: 'Save as template', onSelect: () => saveTemplate(file)),
      MenuItemAction(label: 'Download', onSelect: () => run(() => host.save(file.split('/').last, pack.files[file]!))),
      if (type == 'dimensions' && file != pack.dimension) MenuItemAction(label: 'Use as world', onSelect: () => useAsWorld(file)),
      const MenuItemSeparator(),
      MenuItemAction(
        label: 'Delete',
        destructive: true,
        disabled: file == pack.dimension,
        onSelect: () => deleteFiles(wallShown && wallUI.selected.any((String key) => wallUI.wall(index)[key]?.path == file)
            ? wallUI.wall(index).filesOf(wallUI.selected)
            : <String>[file]),
      ),
    ];
  }
}
