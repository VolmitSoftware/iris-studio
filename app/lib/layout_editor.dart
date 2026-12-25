part of 'studio.dart';

extension _LayoutEditor on _Studio {
  String layoutAbout(String kind) =>
      Setting(widget.schemas.at('structures', null, <dynamic>['layout', kind])).doc;

  /// A new structure with a layout of [kind] that Iris can plan at once.
  Json layoutStructure(String kind) => <String, dynamic>{
    'layout': <String, dynamic>{kind: _startLayout(kind)},
  };

  Json _startLayout(String kind) {
    final String? building = firstBuilding(pack, index.byType['procedural'] ?? const <String>[]);
    return <String, dynamic>{
      ...startLayout(
        widget.schemas,
        kind,
        (String folder) => folder == 'objects' && building != null ? building : index.firstKey(folder),
      ),
      if (kind == 'assembly') ...startAssembly(pack, index.byType[doorType] ?? const <String>[]),
    };
  }

  /// Builds the structure with a layout of [kind].
  void buildStructure(String kind) {
    final Json structure = pack.read(path);
    final List<String> kinds = layoutKinds(widget.schemas);
    final Json layout = <String, dynamic>{if (structure['layout'] case final Json old) ...old}
      ..removeWhere((String key, _) => key != kind && kinds.contains(key));
    layout[kind] ??= _startLayout(kind);
    structure['layout'] = layout;
    change(() => history!.edit(pack.write(path, structure)));
  }

  /// The kinds of layout, with the one of the structure [doc] marked.
  Widget layoutTabs(Json doc) => bar(<Widget>[
    for (final String kind in layoutKinds(widget.schemas))
      tool(
        words(kind),
        () => buildStructure(kind),
        active: doc['layout'] is Json && doc['layout'][kind] != null,
        tab: true,
        padding: 7,
        tip: layoutAbout(kind),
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
