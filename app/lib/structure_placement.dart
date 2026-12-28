import 'dart:math' as math;
import 'dart:typed_data';

import 'atlas.dart' show Json;
import 'iris_values.dart';
import 'navigation.dart' show trailLabel;
import 'pack.dart';
import 'resources.dart';

/// A structure that is one of the saved [objects], by their keys. The lowest layer of an object takes the place of the ground.
Json standingStructure(Map<String, Uint8List> objects) {
  final int widest = objects.values.map(_longSide).reduce(math.max);
  final ({num min, num max}) chunks = IrisStructure.maxSizeChunksRange;
  return <String, dynamic>{
    // One more chunk than the object reaches holds the ground that Iris softens around it.
    'maxSizeChunks': (1 + (widest / 32).ceil()).clamp(chunks.min, chunks.max),
    'layout': <String, dynamic>{
      'site': <String, dynamic>{
        'center': <Json>[
          for (final String key in objects.keys) <String, dynamic>{'place': <String>[key], 'sink': 1},
        ],
      },
    },
  };
}

/// The longer side of a saved object, which starts with its width, height and depth.
int _longSide(Uint8List object) {
  final ByteData header = ByteData.sublistView(object);
  return math.max(header.getInt32(0), header.getInt32(8));
}

extension StructurePlacing on Pack {
  /// Places the structure [key] in the dimension, region or biome [host].
  Pack placeStructure(String key, String host, {int spacing = IrisStructurePlacement.spacing, bool underground = false, int? above}) {
    final Json owner = read(host);
    final Object? placed = owner.putIfAbsent('structures', () => <dynamic>[]);
    if (placed is! List<dynamic>) throw const FormatException('Expected a structure list.');
    final Set<Object?> used = <Object?>{for (final Json entry in placed.whereType<Json>()) entry['placementId']};
    final String label = key.replaceAll('/', '-');
    String id = label;
    for (int i = 2; used.contains(id); i++) {
      id = '$label-$i';
    }
    placed.add(<String, dynamic>{
      'placementId': id,
      'structures': <String>[key],
      'spacing': spacing,
      'separation': IrisStructurePlacement.separation,
      'anchor': underground ? _underground : 'SURFACE',
      'minHeight': ?above,
    });
    return write(host, owner);
  }
}

const String _underground = 'HEIGHT_BAND';

/// The biomes that the regions of a pack lay on the surface and in caves, with their children.
class _BiomeLevels {
  static final Expando<_BiomeLevels> _known = Expando<_BiomeLevels>();
  final Set<String> surface = <String>{}, caves = <String>{};
  factory _BiomeLevels.of(ResourceIndex index) => _known[index] ??= _BiomeLevels._(index);

  _BiomeLevels._(ResourceIndex index) {
    void add(Set<String> level, String biome) {
      if (!level.add(biome)) return;
      for (final Link link in index.uses[biome] ?? const <Link>[]) {
        if (link.type == 'biomes' && link.trail.first == 'children') add(level, link.to);
      }
    }

    for (final String region in index.byType['regions'] ?? const <String>[]) {
      for (final Link link in index.uses[region] ?? const <Link>[]) {
        if (link.type == 'biomes') add(link.trail.first == 'caveBiomes' ? caves : surface, link.to);
      }
    }
  }
}

extension StructureHosts on ResourceIndex {
  /// The files in which Iris looks for the structures of a place. The biomes that a dimension or a cave carves hold
  /// only at some heights, and their structures never start.
  List<String> get structureHosts => <String>[
    for (final String type in const <String>['dimensions', 'regions', 'biomes'])
      for (final String host in byType[type] ?? const <String>[])
        if (!caveBiomes.contains(host) || _BiomeLevels.of(this).caves.contains(host)) host,
  ];

  /// Whether [host] places only what starts underground.
  bool startsUnderground(String host) {
    final _BiomeLevels levels = _BiomeLevels.of(this);
    return levels.caves.contains(host) && !levels.surface.contains(host);
  }

  /// The structures for the surface that never start, because their biome lies only in caves.
  Map<String, Link> get strandedStructures {
    final Map<String, Link> found = <String, Link>{};
    for (final String biome in _BiomeLevels.of(this).caves) {
      final bool places = uses[biome]?.any((Link link) => link.trail.first == 'structures') ?? false;
      if (!places || !reachable.contains(biome) || !startsUnderground(biome)) continue;
      if (pack.read(biome)['structures'] case final List<dynamic> placed) {
        for (final (int i, Object? placement) in placed.indexed) {
          if (placement is! Json || (placement['anchor'] ?? IrisStructurePlacement.anchor) == _underground) continue;
          final List<dynamic> trail = <dynamic>['structures', i, 'anchor'];
          found['$biome  /  ${trailLabel(trail)}   is SURFACE, and the biome lies only in caves'] = Link(biome, biome, 'biomes', loadKey(biome), trail);
        }
      }
    }
    return found;
  }
}
