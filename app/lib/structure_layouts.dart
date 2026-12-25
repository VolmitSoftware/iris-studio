import 'atlas.dart';
import 'object_doors.dart';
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

/// What a new assembly begins with: the first object of the [doors] files that can go on from itself,
/// by another door if there is one, or alone the first with any door. Without one it is empty.
Json startAssembly(Pack pack, Iterable<String> doors) {
  final List<(String, List<ObjectDoor>)> found = <(String, List<ObjectDoor>)>[
    for (final String file in doors)
      if (sizeOf(pack, partnerOf(file)) case final ObjectSize size)
        if (_doorsOf(pack, file) case final List<ObjectDoor> doors when doors.isNotEmpty && doorProblems(doors, size).isEmpty)
          (referenceKey('objects', partnerOf(file)!), doors),
  ];
  if (found.isEmpty) return const <String, dynamic>{};
  bool goesOn((String, List<ObjectDoor>) each) => each.$2.any((ObjectDoor door) => each.$2.any(door.joins));
  final (String, List<ObjectDoor>) taken =
      found.where(((String, List<ObjectDoor>) each) => each.$2.length > 1 && goesOn(each)).firstOrNull ??
      found.where(goesOn).firstOrNull ??
      found.first;
  final (String key, List<ObjectDoor> own) = taken;
  final List<Json> place = <Json>[
    <String, dynamic>{'place': <String>[key]},
  ];
  if (!goesOn(taken)) return <String, dynamic>{'start': place};
  // On the surface one door is the way in, and a door on another floor has no ground to lead to.
  final List<ObjectDoor> ways = <ObjectDoor>[for (final ObjectDoor door in own) if (!door.flat && door.exits.isNotEmpty) door];
  final bool level = ways.length > 1 && ways.every((ObjectDoor door) => door.y == ways.first.y);
  return <String, dynamic>{'start': place, 'pieces': place, 'count': level ? <int>[2, 4] : 2, if (!level) 'buried': true};
}

List<ObjectDoor> _doorsOf(Pack pack, String file) {
  try {
    return <ObjectDoor>[for (final ListedDoor listed in listedDoors(pack, pack.read(file)[doorType])) listed.door];
  } on FormatException {
    return const <ObjectDoor>[];
  }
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
