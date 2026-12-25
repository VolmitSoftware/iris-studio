/// The structures of a mod that are joined from templates, with their pools.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'atlas.dart' show Json;
import 'land_files.dart';
import 'mod_jar.dart';
import 'mod_json.dart';
import 'mod_structure_template.dart';
import 'mod_values.dart' show rollWeighted, typeOf, wholeOf;

/// One template of a pool element, and the processors that change it.
class ElementPart {
  final String key;

  /// A key of the mod or of Minecraft, or the list itself.
  final Object? processors;

  /// Null for a template that the jar does not have.
  final StructureTemplate? template;

  /// Whether the air of the template clears what stands in its place.
  final bool clears;
  const ElementPart(this.key, this.template, {this.processors, this.clears = true});

  bool get borrowed => template == null && namespaceOf(key) == 'minecraft';
}

class PoolElement {
  /// Tells it from the others in its structure.
  final String id;
  final List<ElementPart> parts;
  final String? feature;
  final int weight;

  /// Whether each of its columns follows the ground.
  final bool follows;

  /// Whether it wants rock or a cave at its corners.
  final bool asksCorners;

  /// How often it may occur in a structure, where 0 is any number, and at which steps from the start.
  final int most, from, to;
  const PoolElement(this.id, {
    this.parts = const <ElementPart>[],
    this.feature,
    this.weight = 1,
    this.follows = false,
    this.asksCorners = false,
    this.most = 0,
    this.from = 0,
    this.to = 1 << 20,
  });

  /// The same piece as it counts among others.
  PoolElement weighing(int weight) => weight == this.weight
      ? this
      : PoolElement(id, parts: parts, feature: feature, weight: weight, follows: follows, asksCorners: asksCorners, most: most, from: from, to: to);

  /// It ends the search for something that fits.
  bool get empty => parts.isEmpty && feature == null;

  /// The game takes something here that a pack cannot have. Nothing else gets the place.
  bool get leftOut => feature != null || parts.isNotEmpty && parts.first.borrowed;

  /// Null for a file that is missing. The game puts nothing there and looks on.
  StructureTemplate? get template => parts.firstOrNull?.template;
  List<TemplateJigsaw> get jigsaws => template?.jigsaws ?? const <TemplateJigsaw>[];
}

class StructurePool {
  final String key, fallback;
  final List<PoolElement> elements;
  const StructurePool(this.key, this.elements, {this.fallback = noPool});

  /// How much of it is of Minecraft's own templates, between 0 and 1.
  double get borrowed {
    int all = 0, theirs = 0;
    for (final PoolElement element in elements) {
      all += element.weight;
      if (element.parts.any((ElementPart part) => part.borrowed)) theirs += element.weight;
    }
    return all == 0 ? 0 : theirs / all;
  }
}

/// How many of the four lowest corners of a structure lie in a cave.
typedef OpenCorners = ({int least, int most});

/// Reads the pools and templates of one jar, each once.
class StructureFiles {
  final Map<String, Uint8List> _data;
  final LandFiles land;
  final Map<String, StructureTemplate?> _templates = <String, StructureTemplate?>{};
  final Map<String, StructurePool?> _pools = <String, StructurePool?>{};
  StructureFiles(ModJar jar, {Map<String, Uint8List> vanilla = const <String, Uint8List>{}})
    : _data = jar.data,
      land = LandFiles(<Map<String, Uint8List>>[vanilla, jar.data]);

  bool hasTemplate(String key) => _file(key) != null;

  Uint8List? _file(String key) {
    final String id = fullId(key), space = namespaceOf(id), path = id.substring(space.length + 1);
    return _data['data/$space/structure/$path.nbt'] ?? _data['data/$space/structures/$path.nbt'];
  }

  StructureTemplate? template(String key) => _templates.putIfAbsent(fullId(key), () {
    final Uint8List? file = _file(key);
    return file == null ? null : StructureTemplate.read(file);
  });

  /// What each piece that [structure] can start with asks for. Null when one stands without a cave.
  OpenCorners? openCorners(Json structure) {
    final Object? start = structure['start_pool'];
    if (start is! String) return null;
    final Set<OpenCorners?> asked = <OpenCorners?>{
      for (final Object? entry in asList(land.entry('template_pool', fullId(start))?['elements']))
        _openCorners(asList(asJson(asJson(entry)?['element'])?['corner_constraint'])),
    };
    return asked.length == 1 ? asked.single : null;
  }

  /// A density of 0 or less is where the land has no rock.
  static OpenCorners? _openCorners(List<Object?> rules) {
    final Json? rule = rules.length == 1 ? asJson(rules.single) : null;
    if (rule == null || rule['corners'] != 'bottom' || (_range(rule['acceptable_density'])?.$2 ?? 1) > 0) return null;
    return switch (_range(rule['required_corners'])) {
      (final double least, final double most) when least >= 1 => (least: least.round(), most: math.min(most.round(), 4)),
      _ => null,
    };
  }

  /// One number stands for both ends.
  static (double, double)? _range(Object? value) {
    final (Object? low, Object? high) = switch (value) {
      <Object?>[final Object? low, final Object? high] => (low, high),
      final Json json => (json['min_inclusive'], json['max_inclusive']),
      _ => (value, value),
    };
    return low is num && high is num ? (low.toDouble(), high.toDouble()) : null;
  }

  /// Null for a pool that nobody describes.
  StructurePool? pool(String key) => _pools.putIfAbsent(key, () {
    if (key == noPool) return const StructurePool(noPool, <PoolElement>[]);
    final Json? json = land.entry('template_pool', key);
    if (json == null) return null;
    return StructurePool(key, <PoolElement>[
      for (final Object? entry in asList(json['elements']))
        if (asJson(entry) case final Json entry)
          if (asJson(entry['element']) case final Json element) _element(element, math.max(1, wholeOf(entry['weight'], 1))),
    ], fallback: json['fallback'] is String ? fullId(json['fallback'] as String) : noPool);
  });

  PoolElement _element(Json json, int weight) {
    final String type = typeOf(json, 'element_type');
    if (type == 'feature_pool_element') return PoolElement('$type ${json['feature']}', feature: '${json['feature']}', weight: weight);
    final List<ElementPart> parts = type == 'list_pool_element'
        ? <ElementPart>[
            for (final Object? inner in asList(json['elements']))
              if (asJson(inner) case final Json inner) ?_part(inner),
          ]
        : <ElementPart>[?_part(json)];
    final Object? name = json['name'];
    return PoolElement(
      parts.isEmpty ? type : <String>[
        for (final ElementPart part in parts) '${part.key} ${part.processors} ${part.clears}',
        '${json['projection']}',
        '${json['max_count']}',
        if (name is String) name,
      ].join(' '),
      parts: parts,
      weight: weight,
      follows: json['projection'] == 'terrain_matching',
      most: wholeOf(json['max_count'], 0),
      asksCorners: asList(json['corner_constraint']).isNotEmpty,
      from: wholeOf(json['min_required_depth'], 0),
      to: wholeOf(json['max_possible_depth'], 1 << 20),
    );
  }

  /// Any element with a template is read, so that those of mods work as far as they are data.
  ElementPart? _part(Json json) {
    final Object? location = json['location'];
    if (location is! String) return null;
    final Object? processors = json['processors'];
    return ElementPart(
      fullId(location),
      template(location),
      processors: processors is String ? fullId(processors) : processors,
      clears: typeOf(json, 'element_type') != 'legacy_single_pool_element',
    );
  }
}

/// Every text in the description of a structure that can be the name of a template.
Set<String> templateNames(Json structure) {
  final Set<String> found = <String>{};
  void walk(Object? value) {
    switch (value) {
      case final String text when RegExp(r'^[a-z0-9_.\-]+(?::[a-z0-9_./\-]+|/[a-z0-9_./\-]+)$').hasMatch(text):
        found.add(fullId(text));
      case final List<dynamic> list:
        list.forEach(walk);
      case final Json json:
        json.values.forEach(walk);
    }
  }

  structure.forEach((String name, Object? value) {
    if (!const <String>{'type', 'biomes', 'step', 'spawn_overrides', 'terrain_adaptation', 'project_start_to_heightmap', 'start_height'}.contains(name)) walk(value);
  });
  return found;
}

/// A structure that starts with a piece from a pool and goes on at its jigsaws.
class JigsawStructure {
  final String key, type;
  final StructureFiles files;
  final Json json;
  final String startPool;

  /// The jigsaw of the first piece that stands at the place of the structure.
  final String? anchor;

  /// How many steps it goes from the first piece, and how far its blocks may be from the middle.
  final int size, reach, reachUp;

  /// Whether low pieces keep the height free that their own pools need.
  final bool stretched;
  JigsawStructure._(this.key, this.type, this.files, this.json, this.startPool, this.anchor, this.size, this.reach, this.reachUp, this.stretched);

  /// Null for a structure that names neither pools nor templates.
  static JigsawStructure? read(String key, StructureFiles files) {
    final Json? json = files.land.entry('structure', key);
    if (json == null) return null;
    final Object? start = json['start_pool'];
    if (start is! String) {
      final List<PoolElement> templates = <PoolElement>[
        for (final String id in templateNames(json))
          if (files.template(id) case final StructureTemplate template) PoolElement(id, parts: <ElementPart>[ElementPart(id, template)]),
      ];
      if (templates.isEmpty) return null;
      files._pools[key] = StructurePool(key, templates);
      return JigsawStructure._(key, typeOf(json), files, json, key, null, 0, 80, 80, false);
    }
    final Object? reach = json['max_distance_from_center'], anchor = json['start_jigsaw_name'];
    final int wide = wholeOf(reach is Json ? reach['horizontal'] : reach, 80);
    return JigsawStructure._(
      key,
      typeOf(json),
      files,
      json,
      fullId(start),
      anchor is String ? fullId(anchor) : null,
      wholeOf(json['size'], 1),
      wide,
      reach is Json ? wholeOf(reach['vertical'], 4096) : wide,
      json['use_expansion_hack'] == true,
    );
  }

  /// Whether it stands on the ground, and how far above it.
  bool get follows => json['project_start_to_heightmap'] is String;
  int get lift => switch (json['start_height']) {
    {'absolute': final num y} || {'value': {'absolute': final num y}} => y.round(),
    {'min_inclusive': {'absolute': final num low}, 'max_inclusive': {'absolute': final num high}} => (low + high) ~/ 2,
    _ => 0,
  };

  /// Whether pools change their names at random.
  bool get hasDraws => asList(json['pool_aliases']).any((Object? alias) => typeOf(alias) != 'direct');

  /// The pools that take the place of others, as the game draws them for each structure.
  Map<String, String> aliases(math.Random random) {
    final Map<String, String> found = <String, String>{};
    void add(Object? binding, int depth) {
      final Json alias = asJson(binding) ?? const <String, dynamic>{};
      if (depth > 4) return;
      switch (typeOf(alias)) {
        case 'direct':
          found[fullId('${alias['alias']}')] = fullId('${alias['target']}');
        case 'random':
          if (asList(alias['targets']).isNotEmpty) found[fullId('${alias['alias']}')] = fullId('${rollWeighted(asList(alias['targets']), random)['data']}');
        case 'random_group':
          if (asList(alias['groups']).isEmpty) return;
          for (final Object? each in asList(rollWeighted(asList(alias['groups']), random)['data'])) {
            add(each, depth + 1);
          }
      }
    }

    for (final Object? alias in asList(json['pool_aliases'])) {
      add(alias, 0);
    }
    return found;
  }

  /// Every pool that its pieces can come from, the start first.
  Iterable<StructurePool> pools([Map<String, String> aliases = const <String, String>{}]) sync* {
    final List<String> open = <String>[aliases[startPool] ?? startPool];
    final Set<String> seen = open.toSet();
    for (int i = 0; i < open.length; i++) {
      final StructurePool? pool = files.pool(open[i]);
      if (pool == null) continue;
      yield pool;
      for (final String next in <String>[
        pool.fallback,
        for (final PoolElement element in pool.elements)
          for (final TemplateJigsaw jigsaw in element.jigsaws) aliases[jigsaw.pool] ?? jigsaw.pool,
      ]) {
        if (seen.add(next)) open.add(next);
      }
    }
  }
}
