part of 'studio.dart';

/// A structure takes its objects from a start pool or from one kind of layout.
extension _LayoutEditor on _Studio {
  /// The kinds of layout Iris has: the settings of a layout that are only an object.
  List<String> get layoutKinds {
    final Schemas schemas = widget.schemas;
    final Setting layout = schemas.resolve(schemas.at('structures', null, <dynamic>['layout']));
    return <String>[
      for (final MapEntry<String, dynamic> setting in (layout['properties'] as Json).entries)
        if (schemas.forms(setting.value as Json) case <Setting>[final Setting only] when only['type'] == 'object') setting.key,
    ];
  }

  /// Builds the structure with a layout of [kind], or from a start pool without one.
  void buildStructure(String? kind) {
    final Json structure = pack.read(path);
    if (kind == null) {
      structure.remove('layout');
    } else {
      structure.remove('startPool');
      final Json layout = <String, dynamic>{...?structure['layout'] as Json?}
        ..removeWhere((String key, _) => key != kind && layoutKinds.contains(key));
      layout[kind] ??= widget.schemas.initial(
        widget.schemas.at('structures', null, <dynamic>['layout', kind]),
        reference: index.firstKey,
      );
      structure['layout'] = layout;
    }
    jigUI.tab = 'Structure';
    change(() => history!.edit(pack.write(path, structure)));
  }

  Widget structureSource(Json doc) {
    final Json? layout = doc['layout'] as Json?;
    String about(String key) => Setting(widget.schemas.at('structures', null, <dynamic>['layout', key])).doc;
    return bar(<Widget>[
      tool('Start pool', () => buildStructure(null), active: layout == null, tab: true, padding: 7),
      for (final String kind in layoutKinds)
        tool(
          words(kind),
          () => buildStructure(kind),
          active: layout != null && layout.containsKey(kind),
          tab: true,
          padding: 7,
          tip: about(kind),
        ),
    ], gap: 2);
  }

  Widget layoutSettings(Json doc) {
    final List<String> kinds = layoutKinds;
    final Json layout = doc['layout'] as Json;
    return stack(<Widget>[
      for (final String kind in kinds)
        if (layout[kind] is Json) settingForm(doc, <dynamic>['layout', kind]),
      group('Layout'),
      settingForm(doc, <dynamic>['layout'], without: kinds.toSet()),
    ], gap: 6);
  }
}
