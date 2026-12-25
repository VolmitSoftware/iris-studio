import 'dart:math' as math;
import 'dart:typed_data';

import 'atlas.dart' show Json;
import 'iris_values.dart';
import 'pack.dart';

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
  Pack placeStructure(String key, String host, {int spacing = IrisStructurePlacement.spacing}) {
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
      'anchor': 'SURFACE',
    });
    return write(host, owner);
  }
}
