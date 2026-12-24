part of 'studio.dart';

/// A structure takes its objects from a start pool or from one kind of layout.
extension _LayoutEditor on _Studio {
  String layoutAbout(String kind) =>
      Setting(widget.schemas.at('structures', null, <dynamic>['layout', kind])).doc;

  /// A new structure with a layout of [kind] that Iris can plan at once.
  Json layoutStructure(String kind) => <String, dynamic>{
    'layout': <String, dynamic>{kind: _startLayout(kind)},
  };

  Json _startLayout(String kind) {
    final String? building = firstBuilding(pack, index.byType['procedural'] ?? const <String>[]);
    return startLayout(
      widget.schemas,
      kind,
      (String folder) => folder == 'objects' && building != null ? building : index.firstKey(folder),
    );
  }

  /// Builds the structure with a layout of [kind], or from a start pool without one.
  void buildStructure(String? kind) {
    final Json structure = pack.read(path);
    if (kind == null) {
      structure.remove('layout');
    } else {
      final List<String> kinds = layoutKinds(widget.schemas);
      structure.remove('startPool');
      final Json layout = <String, dynamic>{...?structure['layout'] as Json?}
        ..removeWhere((String key, _) => key != kind && kinds.contains(key));
      layout[kind] ??= _startLayout(kind);
      structure['layout'] = layout;
    }
    jigUI.tab = 'Structure';
    change(() => history!.edit(pack.write(path, structure)));
  }

  Widget structureSource(Json doc) => sourceTabs(
    switch (doc['layout']) {
      final Json layout => layoutKinds(widget.schemas).firstWhere(layout.containsKey, orElse: () => ''),
      _ => null,
    },
    buildStructure,
  );

  /// Where a structure takes its objects from: a [kind] of layout, or a start pool without one.
  Widget sourceTabs(String? kind, void Function(String?) choose) => bar(<Widget>[
    tool('Start pool', () => choose(null), active: kind == null, tab: true, padding: 7),
    for (final String name in layoutKinds(widget.schemas))
      tool(
        words(name),
        () => choose(name),
        active: name == kind,
        tab: true,
        padding: 7,
        tip: layoutAbout(name),
      ),
  ], gap: 2);

  Widget layoutSettings(Json doc) {
    final List<String> kinds = layoutKinds(widget.schemas);
    final Json layout = doc['layout'] as Json;
    return stack(<Widget>[
      for (final String kind in kinds)
        if (layout[kind] is Json) settingForm(doc, <dynamic>['layout', kind]),
      group('Layout'),
      settingForm(doc, <dynamic>['layout'], without: kinds.toSet()),
    ], gap: 6);
  }
}
