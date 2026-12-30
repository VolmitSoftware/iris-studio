// The MCP adapter compiles this file without packages, so it imports nothing.

/// Ids by registry, all with their namespace. Iris writes this format into
/// the app data and answers it for a running server.
class Registries {
  static final Registries none = Registries(<String, dynamic>{});
  final Map<String, dynamic> _lists;

  /// The plugins whose blocks can be missing here.
  final Set<String> incomplete;

  /// The mods whose blocks can have more states than listed here.
  final Set<String> _partial;
  Registries(this._lists, {this.incomplete = const <String>{}, this._partial = const <String>{}});

  /// These lists with the blocks of incomplete plugins that [own] has.
  Registries completed(Registries own) => Registries(<String, dynamic>{
    ..._lists,
    'block': <String, dynamic>{
      for (final MapEntry<String, dynamic> block in ((own._lists['block'] ?? const <String, dynamic>{}) as Map<String, dynamic>).entries)
        if (incomplete.contains(_scope(block.key))) block.key: block.value,
      ...?_lists['block'] as Map<String, dynamic>?,
    },
  }, incomplete: incomplete);

  /// These lists with the ids of [mods] that they do not have. Files of a mod do not tell every state of its blocks.
  Registries joined(Iterable<({Map<String, Map<String, List<String>>> blocks, Map<String, Iterable<String>> ids})> mods) {
    final Map<String, dynamic> blocks = <String, dynamic>{...?_lists['block'] as Map<String, dynamic>?};
    final Set<String> whole = blocks.keys.map(_scope).toSet(), partial = <String>{};
    final Map<String, Set<String>> lists = <String, Set<String>>{};
    for (final ({Map<String, Map<String, List<String>>> blocks, Map<String, Iterable<String>> ids}) mod in mods) {
      mod.blocks.forEach((String block, Map<String, List<String>> states) {
        blocks.putIfAbsent(block, () => states);
        if (!whole.contains(_scope(block))) partial.add(_scope(block));
      });
      mod.ids.forEach((String key, Iterable<String> added) => (lists[key] ??= ids(key).toSet()).addAll(added));
    }
    return Registries(<String, dynamic>{
      ..._lists,
      for (final MapEntry<String, Set<String>>(:String key, :Set<String> value) in lists.entries)
        if (value.isNotEmpty) key: value.toList(),
      'block': blocks,
    }, incomplete: incomplete, partial: partial);
  }

  Iterable<String> get keys => _lists.keys;

  Iterable<String> ids(String key) => switch (_lists[key]) {
    final Map<String, dynamic> blocks => blocks.keys,
    final List<dynamic> list => list.cast<String>(),
    _ => const <String>[],
  };

  final Map<String, Set<String>> _known = <String, Set<String>>{};

  bool has(String key, String id) =>
      (_known[key] ??= ids(key).toSet()).contains(_full(id));

  late final Set<String> _judged = <String>{for (final String block in ids('block')) _scope(block)}..removeAll(incomplete);

  /// Whether all blocks of the mod of [block] are here.
  bool judges(String block) => _judged.contains(_scope(_full(block)));

  /// Whether a state of [block] that is not listed is a mistake.
  bool tellsStates(String block) => !_partial.contains(_scope(_full(block)));

  static String _scope(String id) => id.split(':').first;

  /// Whether [start] is the front of a key, up to a separator.
  bool begins(String key, String start) {
    final String front = _full(start);
    final bool whole = front.endsWith(':') || front.endsWith('/') || front.endsWith('_');
    return ids(key).any((String id) =>
        id.length > front.length && id.startsWith(front) && (whole || id[front.length] == '/' || id[front.length] == '_'));
  }

  /// The values of each property of [block]. Null for an unknown block.
  Map<String, List<String>>? states(String block) => _states.putIfAbsent(_full(block), () {
    final Object? properties = (_lists['block'] as Map<String, dynamic>?)?[_full(block)];
    return properties is! Map<String, dynamic>
        ? null
        : <String, List<String>>{
            for (final MapEntry<String, dynamic> entry in properties.entries)
              entry.key: List<String>.from(entry.value as List<dynamic>),
          };
  });

  final Map<String, Map<String, List<String>>?> _states = <String, Map<String, List<String>>?>{};

  static String _full(String id) => id.contains(':') ? id : 'minecraft:$id';
}

/// What a connected server offers: its own registries, with everything mods
/// and datapacks add, and the providers of its plugins.
class LiveCatalog {
  final String version, minecraft, digest;
  final Registries registries;
  final List<String> specialEntities;

  /// The versions of each terrain transform.
  final Map<String, List<String>> terrainTransforms;

  const LiveCatalog({
    required this.version,
    required this.minecraft,
    required this.digest,
    required this.registries,
    required this.specialEntities,
    required this.terrainTransforms,
  });

  factory LiveCatalog.read(Map<String, dynamic> answer) {
    if (answer case {
      'version': final String version,
      'minecraft': final String minecraft,
      'digest': final String digest,
      'registries': final Map<String, dynamic> registries,
      'providers': {
        'special-entity': final List<dynamic> entities,
        'terrain-transform': final Map<String, dynamic> transforms,
      },
      'incompleteBlocks': final List<dynamic> incomplete,
    }) {
      return LiveCatalog(
        version: version,
        minecraft: minecraft,
        digest: digest,
        registries: Registries(registries, incomplete: Set<String>.from(incomplete)),
        specialEntities: List<String>.from(entities),
        terrainTransforms: <String, List<String>>{
          for (final MapEntry<String, dynamic> entry in transforms.entries)
            entry.key: List<String>.from(entry.value as List<dynamic>),
        },
      );
    }
    throw const FormatException('Iris returned an unreadable catalog.');
  }
}

/// A way that Iris fills an area with numbers.
class NoiseStyle {
  final String id, description, family;
  const NoiseStyle(this.id, this.description, this.family);
}

class MapTile {
  final String id, label, description, group;
  const MapTile(this.id, this.label, this.description, this.group);
}

class HydrologyFeature {
  final String id;
  final int code, color;
  const HydrologyFeature(this.id, this.code, this.color);
}

class NoisePalette {
  final String label;
  final double minimum, maximum;
  final List<int> stops;
  final int invalid;
  const NoisePalette(this.label, this.minimum, this.maximum, this.stops, this.invalid);
}

class IrisDirection {
  final String id;
  final int x, y, z;
  const IrisDirection(this.id, this.x, this.y, this.z);
}

class CurveShape {
  final String id;
  final Map<String, double> parameters;
  const CurveShape(this.id, this.parameters);
}

/// A shape of a procedural part. A [built] one follows the block grid and
/// paints with [roles] of its own.
class PartShape {
  final String id;
  final bool built;

  /// Whether it places copies of a part of its own, and is nothing without one.
  final bool copies, needsCopy;
  final List<String> roles;
  const PartShape(this.id, {required this.built, required this.copies, required this.needsCopy, required this.roles});
}

/// The numbers of a pose, one for each of four fingers or a single one. Hands
/// held like this come as a [pair], the other one held like [partner].
class HandPose {
  final String id, pair, partner;
  final Map<String, List<num>> numbers;
  const HandPose(this.id, {required this.pair, required this.partner, required this.numbers});
}

/// A role of built parts. Without a material for it, [next] stands in, or the
/// block [block].
class BuildRole {
  final String id;
  final String? next, block;
  final bool protectsAccess;
  const BuildRole(this.id, {this.next, this.block, required this.protectsAccess});
}

/// The roles of a theme that a layout with [setting] paints with. A setting
/// that is a name starts the name of each.
class LayoutRoles {
  final String setting;
  final List<String> roles;
  const LayoutRoles(this.setting, this.roles);
}

/// Blocks that are whole on some sides only.
class PartlyWhole {
  /// The states that decide which sides, with the values of a block that names none.
  final Map<String, String> usual;

  /// The whole sides by the values of those states.
  final Map<String, List<String>> sides;
  final List<String> blocks;
  const PartlyWhole(this.usual, this.sides, this.blocks);

  List<String> of(Map<String, String> states) =>
      sides[<String>[for (final MapEntry<String, String> state in usual.entries) states[state.key] ?? state.value].join(' ')] ??
      const <String>[];
}

/// Blocks that can take [states] to turn toward what they rest on: the sides
/// they are open to, and the directions they can face.
class RestingBlocks {
  final Set<String> states;
  final List<String> blocks;
  const RestingBlocks(this.states, this.blocks);
}

class ResourceType {
  final String folder, extension;
  const ResourceType(this.folder, this.extension);
}
