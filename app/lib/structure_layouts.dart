import 'atlas.dart';
import 'pack.dart';
import 'recipes.dart';
import 'resources.dart';
import 'schema.dart';
import 'setting_options.dart';

const List<dynamic> _layout = <dynamic>['layout'];

/// The kinds of layout Iris has: the settings of a layout that are only an object.
List<String> layoutKinds(Schemas schemas) {
  final Setting layout = schemas.resolve(schemas.at('structures', null, _layout));
  return <String>[
    for (final MapEntry<String, dynamic> setting in (layout['properties'] as Json).entries)
      if (schemas.forms(setting.value as Json) case <Setting>[final Setting only] when only['type'] == 'object') setting.key,
  ];
}

/// What a new layout of [kind] begins with, so that Iris can plan it at once.
Json startLayout(Schemas schemas, String kind, String? Function(String folder) reference) {
  Object? start(List<dynamic> trail) => schemas.initial(
    schemas.at('structures', null, <dynamic>[..._layout, kind, ...trail]),
    reference: reference,
  );
  final Json layout = start(const <dynamic>[])! as Json;
  // The schema cannot say that a site needs an object or a center.
  if (kind == 'site') layout['center'] = <dynamic>[start(const <dynamic>['center', 0])];
  return layout;
}

/// The key of the first of the [files] that builds a house.
String? firstBuilding(Pack pack, Iterable<String> files) {
  for (final String file in files) {
    if (!file.startsWith('procedural/')) continue;
    try {
      if (Recipe(pack.read(file)).nodes.any((RecipePart part) => part.kind == 'building')) {
        return referenceKey('objects', file);
      }
    } on FormatException {
      continue;
    }
  }
  return null;
}
