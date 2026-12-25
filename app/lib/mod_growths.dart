/// Growth on the faces of blocks, such as glow lichen, as decorators of the walls, floors and ceilings of caves.
library;

import 'dart:math' as math;

import 'atlas.dart' show Json;
import 'mod_build.dart';
import 'mod_content.dart';
import 'mod_json.dart';
import 'mod_placement.dart';
import 'mod_values.dart';

/// How far a cave usually is open from one side to the other.
const int _open = 8;

ModBuild modGrowth(ModFeature feature, ModLand land, HeightLimits limits, {double share = 1}) {
  final Json config = feature.config;
  final bool floor = config['can_place_on_floor'] == true, ceiling = config['can_place_on_ceiling'] == true, wall = config['can_place_on_wall'] == true;
  final int ways = (floor ? 1 : 0) + (ceiling ? 1 : 0) + (wall ? 4 : 0);
  if (ways == 0) throw const Refusal('It never appears');
  final ModPlacement place = ModPlacement.read(feature.placement, limits, blockTags: land.blockTags, share: share);
  final double grown = place.perChunk * (1 + numberOf(config['chance_of_spreading'], 0.5));
  final Object block = irisBlock(config['block'])['block']! as String;
  final List<String> hosts = <String>{
    for (final Object? each in asList(config['can_be_placed_on']))
      if (each is! String)
        '${irisBlock(each)['block']}'
      else if (each.startsWith('#'))
        ...?land.blockTags[fullId(each.substring(1))]
      else
        fullId(each),
  }.toList()..sort();
  Json at(String part, String? face, double chance) => <String, dynamic>{
    if (part != 'NONE') 'partOf': part,
    'chance': rounded(1 - math.exp(-chance)),
    'palette': <Json>[<String, dynamic>{'block': block, if (face != null) 'data': <String, String>{face: 'true'}}],
    if (hosts.isNotEmpty) 'whitelist': <Json>[for (final String host in hosts) <String, dynamic>{'block': host}],
  };

  if (place.spot == ModSpot.ground) {
    if (!floor) throw const Refusal('It looks for walls outside of caves');
    return ModBuild(list: 'decorators', entries: <Json>[at('NONE', 'down', grown / ModPlacement.columns)], notes: place.notes);
  }
  // Each open block that a search can come from sends every sixth one or so to the same face.
  final int reach = math.min(_open, wholeOf(config['search_range'], 10));
  final double heights = place.spot != ModSpot.anywhere ? _open.toDouble() : place.band!.most - place.band!.least + 1.0;
  final double chance = grown / ModPlacement.columns / heights * reach / ways;
  return ModBuild(
    list: 'decorators',
    entries: <Json>[if (wall) at('WALL', null, chance), if (ceiling) at('CEILING', 'up', chance), if (floor) at('NONE', 'down', chance)],
    notes: <String>[...place.notes, 'How often it appears is an estimate'],
  );
}
