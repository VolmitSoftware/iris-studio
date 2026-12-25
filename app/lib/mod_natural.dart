/// Whether the conditions of a feature can hold on land that no other feature has been on yet. Iris cannot check
/// them where it places something, so what needs the blocks of another feature or a cliff stays with the game.
library;

import 'atlas.dart' show Json;
import 'mod_json.dart';
import 'mod_values.dart';

/// What is around a feature before others were there.
enum Natural {
  /// Ground below it and air above, on both sides as well.
  land,

  /// The same, but under water.
  sea,

  /// The floor of a cave, whose walls can be anywhere.
  floor,

  /// The ceiling of a cave, in the same way.
  ceiling,

  /// Solid on all sides.
  rock,

  /// Nobody knows.
  open,
}

/// A condition, and the heights over the ground at which it is asked.
typedef Condition = ({Json predicate, Set<int> heights});

/// Blocks that only features place.
final RegExp _made = RegExp(r'(_log|_wood|_stem|_hyphae|_leaves|_ore|mushroom_block)$|^bee_nest$|(^|[/_])(ores|logs|leaves)([/_]|$)');
bool _isMade(String block) => _made.hasMatch(block.split(':').last);

/// Why Iris cannot place something with these [conditions], or null.
String? unnatural(Iterable<Condition> conditions, Natural around) {
  for (final Condition each in conditions) {
    if (each.heights.any((int height) => _holds(each.predicate, height, around) != false)) continue;
    return _named(each.predicate).any(_isMade) ? 'It grows on what other features place' : 'It looks for an edge or a wall';
  }
  return null;
}

Iterable<String> _named(Json predicate) sync* {
  for (final Object? part in <Object?>[...asList(predicate['predicates']), predicate['predicate']]) {
    if (asJson(part) case final Json inner) yield* _named(inner);
  }
  yield* _blocks(predicate);
}

List<String> _blocks(Json predicate) => <String>[
  for (final Object? each in <Object?>[...asList(predicate['blocks']), ...asList(predicate['fluids']), ...asList(predicate['tag'])])
    if (each is String) each.replaceFirst('#', ''),
];

const Set<String> _airs = <String>{'air', 'cave_air', 'void_air'}, _waters = <String>{'water', 'flowing_water', 'lava', 'flowing_lava'};

/// True and false where it is certain, else null.
bool? _holds(Json predicate, int height, Natural around) {
  final List<Json> parts = <Json>[for (final Object? each in asList(predicate['predicates'])) ?asJson(each)];
  Iterable<bool?> all() => parts.map((Json each) => _holds(each, height, around));
  switch (typeOf(predicate)) {
    case 'true' || 'inside_world_bounds':
      return true;
    case 'all_of':
      return all().contains(false) ? false : all().contains(null) ? null : true;
    case 'any_of':
      return all().contains(true) ? true : all().contains(null) ? null : false;
    case 'not':
      final bool? inner = _holds(asJson(predicate['predicate']) ?? const <String, dynamic>{}, height, around);
      return inner == null ? null : !inner;
  }
  final List<Object?> offset = asList(predicate['offset']);
  int step(int axis) => offset.length == 3 ? asNumber(offset[axis])?.round() ?? 0 : 0;
  final bool? solid = _solid(height + step(1), step(0) != 0 || step(2) != 0, around);
  switch (typeOf(predicate)) {
    case 'solid' || 'has_sturdy_face':
      return solid;
    case 'replaceable':
      return solid == null ? null : !solid;
    case 'matching_blocks' || 'matching_block_tag':
      final Iterable<String> blocks = _blocks(predicate).map((String each) => each.split(':').last);
      if (blocks.isEmpty) return null;
      if (blocks.every(_isMade)) return false;
      if (blocks.any(_airs.contains)) return solid == null || around == Natural.sea && !solid ? null : !solid;
      // What stands on the ground can be there or not, but no ground is.
      return blocks.any((String each) => _waters.contains(each) || _light.hasMatch(each)) || solid != false ? null : false;
    default:
      return null;
  }
}

final RegExp _light = RegExp(r'snow$|grass$|fern$|flower|bush|carpet|roots|vine|sprouts|plant|coral|kelp|petals|leaf|lichen|sapling|mushroom$|fungus$|replaceable|#');

/// Whether the place [height] blocks over the free one at the ground is solid.
bool? _solid(int height, bool beside, Natural around) => switch (around) {
  Natural.open => null,
  Natural.rock => true,
  Natural.floor when beside => height < 0 ? true : null,
  Natural.ceiling when beside || height < 0 => height > 0 ? true : null,
  Natural.ceiling => height > 0,
  _ => height < 0,
};
