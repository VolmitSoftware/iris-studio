/// The dimensions that a region can take its land from, and what happens to its other settings.
library;

import 'dart:typed_data';

import 'atlas.dart' show Json;
import 'choices.dart';
import 'iris_options.dart' show refusedBesideLand, replacedByLand;
import 'iris_values.dart' show IrisDimension;
import 'land_files.dart';
import 'map_colours.dart' show readOrEmpty;
import 'mod_captured.dart';
import 'mod_ground_land.dart' show dimensionsOf;
import 'mod_jar.dart';
import 'mod_json.dart' show asJson, titleOf;
import 'pack.dart';
import 'vanilla_land.dart';

/// Stands for the biomes of the pack in the list of dimensions, whose ids have a colon.
const String packLand = 'iris';

class LandChoice {
  final String id;

  /// The mods that keep a part of the dimension in their code.
  final List<String> gaps;
  const LandChoice(this.id, [this.gaps = const <String>[]]);

  static int _order(LandChoice a, LandChoice b) {
    int rank(LandChoice each) => each.id.startsWith('minecraft:') ? 0 : 1;
    final int first = rank(a).compareTo(rank(b));
    return first != 0 ? first : a.id.compareTo(b.id);
  }
}

/// The dimensions that a server hands over, out of its [list].
List<LandChoice> landsOn(Json list) {
  final CapturedLand land = CapturedLand(list, const {});
  return <LandChoice>[
    for (final String id in CapturedLand.dimensionsIn(list)) LandChoice(id, land.obstaclesOf(id)),
  ]..sort(LandChoice._order);
}

/// The dimensions that Studio knows without a server: those of Minecraft and of the [mods] in the project.
List<LandChoice> landsIn(VanillaLand vanilla, Iterable<ModJar> mods) => <String, LandChoice>{
  for (final String id in <String>{
    ...dimensionsOf(vanilla.land).keys,
    for (final ModJar mod in mods) ...LandFiles(<Map<String, Uint8List>>[mod.data]).keys('dimension'),
  })
    id: LandChoice(id),
  for (final ModJar mod in mods)
    if (mod.server case final CapturedLand server)
      for (final LandChoice each in landsOn(server.list)) each.id: each,
}.values.toList()..sort(LandChoice._order);

String landTitle(String id) => titleOf(id.substring(id.indexOf(':') + 1));

Choices landChoices(List<LandChoice> lands) => Choices(() => <Choice>[
  const Choice(packLand, '', null, 'Iris'),
  for (final LandChoice each in lands)
    Choice(
      each.id,
      <String>[each.id, if (each.gaps.isNotEmpty) 'Incomplete: ${each.gaps.join(', ')}'].join('  ·  '),
      null,
      landTitle(each.id),
    ),
], open: true, ids: true);

bool _empty(Object? value) => switch (value) {
  null => true,
  final List<dynamic> list => list.isEmpty,
  final Map<dynamic, dynamic> map => map.isEmpty,
  _ => false,
};

/// The settings of [region] that Iris refuses beside land from elsewhere.
List<String> besideLand(Json region) => <String>[
  for (final String key in region.keys)
    if (replacedByLand.contains(key) && !_empty(region[key])) key,
];

/// The settings of [dimension] that Iris refuses where one of its regions has land from elsewhere.
List<String> withoutLand(Json dimension) => <String>[
  for (final String key in refusedBesideLand)
    if (switch (dimension[key]) {
      null => false,
      final String layer => layer.isNotEmpty && layer.toLowerCase() != IrisDimension.upperDimension,
      _ => true,
    })
      key,
];

/// Whether [key] is a setting that the land of the [document] ends, which is a file of [type].
bool endedByLand(String type, Object? document, Object? key) =>
    type == 'regions' && document is Json && document.containsKey('land') && replacedByLand.contains(key);

/// Whether the region at [file] takes its land from a dimension.
bool hasLand(Pack pack, String file) => readOrEmpty(pack, file).containsKey('land');

/// The dimension that the region at [file] takes its land from.
Object? landOf(Pack pack, String file) => switch (readOrEmpty(pack, file)['land']) {
  final Json land => land['dimension'],
  _ => null,
};

final RegExp _id = RegExp(r'^[a-z0-9_.-]+:[a-z0-9_./-]+$');

/// What Iris refuses in the land of [region], with the setting it is about.
List<(List<Object>, String)> landProblems(Json region) {
  final Object? land = region['land'];
  if (land == null) return const <(List<Object>, String)>[];
  if (land is! Json) {
    return const <(List<Object>, String)>[(<Object>['land'], 'must be an object')];
  }
  final Object? dimension = land['dimension'];
  if (dimension is! String || !_id.hasMatch(dimension)) {
    return const <(List<Object>, String)>[(<Object>['land', 'dimension'], 'needs an id such as minecraft:overworld')];
  }
  return <(List<Object>, String)>[
    for (final String key in besideLand(region)) (<Object>[key], 'does not go with land from $dimension'),
  ];
}

/// Gives [region] the land of [dimension] and answers with the settings that had to go.
List<String> takeLand(Json region, String dimension) {
  final List<String> gone = besideLand(region);
  region.removeWhere((String key, _) => replacedByLand.contains(key));
  region['land'] = <String, dynamic>{...?asJson(region['land']), 'dimension': dimension};
  return gone;
}

/// Gives [region] biomes of the pack again, with the settings that it had [before].
void leaveLand(Json region, Json? before) {
  region.remove('land');
  if (before == null) return;
  for (final String key in besideLand(before)) {
    region.putIfAbsent(key, () => before[key]);
  }
}

/// The region at [file] as it was before it took its land from elsewhere.
Json? regionBefore(History history, String file) {
  for (int i = history.index - 1; i >= 0; i--) {
    final Pack version = history.versions[i];
    if (!version.files.containsKey(file)) return null;
    final Json region = version.read(file);
    if (!region.containsKey('land')) return region;
  }
  return null;
}
