import 'atlas.dart' show Json;
import 'iris_options.dart' show laidOnLand;
import 'iris_values.dart' show IrisDimension;
import 'land_choice.dart' show endedByLand;
import 'water_config.dart' show objectOrEmpty;

/// The ground of a site that leaves the land as it is.
const String keptGround = 'KEEP';

/// The environment of a world with the dragon fight.
const String dragonWorld = 'THE_END';

/// What only shapes the land, clears it or keeps the paths and the water off.
const List<String> _shaping = <String>['maxCut', 'shore', 'terraces', 'clearance'];

Json _siteOf(Object? document) => objectOrEmpty(objectOrEmpty(objectOrEmpty(document)['layout'])['site']);
bool keepsLand(Json site) => site['ground'] == keptGround;

/// Whether the piece of a layout at [trail] may follow the ground.
bool mayFollowGround(List<dynamic> trail) => switch (trail) {
  ['layout', 'assembly', ...] || ['layout', 'town', 'buildings', ...] => true,
  _ => false,
};

/// Whether [dimension] can have the dragon fight. A borrowed type can bring it along.
bool _hasDragon(Json dimension) =>
    dimension['environment'] == dragonWorld || (dimension['borrowedDimensionType'] ?? IrisDimension.borrowedDimensionType) != '';

/// Whether [key] does nothing in the object at [trail] of a [document], because of what else is written there.
bool hasNoEffect(String type, Object? document, List<dynamic> trail, Object? key) {
  if (trail.isEmpty) {
    return endedByLand(type, document, key) || type == 'dimensions' && (key == 'dragonCrystals' || key == 'dragonGateways') && !_hasDragon(objectOrEmpty(document));
  }
  // Iris sets the mode of these to FLOATING.
  if (trail case [..., 'floatingObjects', int _] when key == 'mode') return true;
  // A landmark chooses its objects with its variants, and Iris refuses regions there.
  if (trail case ['landmarks', int _, 'variants', int _, 'objects', int _] when key == 'regions') return true;
  if (type != 'structures') return false;
  if (key == 'followGround') return !mayFollowGround(trail);
  if (trail case ['layout', 'site']) {
    final Json site = _siteOf(document);
    if (key == 'shore' && site['objects'] is List && (site['objects'] as List<dynamic>).isNotEmpty) return true;
    // The avenue of an AXIS keeps its width without a path.
    return keepsLand(site) && (laidOnLand.contains(key) || _shaping.contains(key) || key == 'pathWidth' && site['pattern'] != 'AXIS');
  }
  return false;
}
