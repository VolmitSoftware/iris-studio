import 'dart:math' as math;
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/cave_water.dart';
import 'package:iris_studio/host.dart';
import 'package:iris_studio/iris_noise.dart';
import 'package:iris_studio/iris_options.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/preview_inputs.dart';
import 'package:iris_studio/sketches.dart';

String regionDigest(RegionSketch value) {
  final CaveWater? pools = value.pools;
  return '${sha1.convert(value.volume.runs.buffer.asUint8List(value.volume.runs.offsetInBytes, value.volume.runs.lengthInBytes))}'
      '${sha1.convert(value.volume.offsets.buffer.asUint8List(value.volume.offsets.offsetInBytes, value.volume.offsets.lengthInBytes))}'
      '${value.volume.palette} ${value.volume.floor} ${value.volume.height} ${value.sampled}'
      ' ${pools?.x} ${pools?.z} ${sha1.convert('${pools?.columns}'.codeUnits)}';
}

String mapDigest(WorldMap value) => <Object?>[
  sha1.convert(value.image.pixels().rgba.buffer.asUint8List()),
  sha1.convert(value.labels.buffer.asUint8List()),
  value.heights == null ? null : sha1.convert(value.heights!.buffer.asUint8List()),
  value.waterMaterials == null ? null : sha1.convert(value.waterMaterials!.indices.buffer.asUint8List()),
  value.waterMaterials?.palette,
  for (final MapSubject s in value.subjects.values) <Object>[s.id, s.color, s.path, s.name],
].join(' ');

/// The fields that a preview read from each file, or null for all of a file.
Map<String, List<dynamic>?> _readsOf(Pack pack, PreviewInputs inputs) {
  final Json sent = inputs.toJson();
  final Map<String, List<dynamic>?> reads = (sent['reads'] as Json).cast<String, List<dynamic>?>();
  if (sent['land'] != true) return reads;
  return <String, List<dynamic>?>{
    ...reads,
    for (final String path in pack.files.keys)
      if (IrisNoise.reads(path))
        path: switch (worldReads[path.split('/').first]) {
          final Set<String> land when !reads.containsKey(path) || reads[path] != null => <dynamic>{...land, ...?reads[path]}.toList(),
          _ => null,
        },
  };
}

/// The same preview of a pack in which everything it did not read is different.
Pack scrambled(Pack pack, PreviewInputs inputs) {
  final Map<String, List<dynamic>?> reads = _readsOf(pack, inputs);
  return Pack(pack.key, <String, Uint8List>{
    'loot/scrambled.json': encodeDocument(<String, Object>{'tables': <Object>[]}),
    for (final MapEntry<String, List<dynamic>?> e in reads.entries)
      if (pack.files[e.key] case final Uint8List bytes)
        e.key: switch (e.value) {
          null => bytes,
          List<dynamic>(isEmpty: true) => Uint8List.fromList(<int>[1, 2, 3]),
          final List<dynamic> fields => _scramble(pack.read(e.key), fields),
        },
  });
}

Uint8List _scramble(Json doc, List<dynamic> fields) => encodeDocument(<String, dynamic>{
  'scrambled': true,
  for (final MapEntry<String, dynamic> e in doc.entries.toList().reversed)
    e.key: fields.contains(e.key)
        ? e.value
        : switch (e.value) {
            num() => <Object>['scrambled'],
            String() => 987654,
            List<dynamic>() => 'scrambled',
            _ => <int>[1],
          },
});

/// One change an author could make, half of them to a file the preview read.
class PackEdit {
  final Pack pack;
  final String text;
  const PackEdit(this.pack, this.text);

  factory PackEdit.random(Pack pack, PreviewInputs inputs, math.Random random) {
    final List<String> all = <String>[
      for (final String name in pack.files.keys)
        if (name.endsWith('.json')) name,
    ];
    // Files that gave more fields are hit more often, or most edits would
    // land in one of the hundreds of biomes that were only checked for links.
    final Map<String, List<dynamic>?> reads = _readsOf(pack, inputs);
    final List<String> read = <String>[
      for (final MapEntry<String, List<dynamic>?> e in reads.entries)
        if (e.key.endsWith('.json') && pack.files.containsKey(e.key))
          for (int i = 0; i < _weight(e.value); i++) e.key,
    ];
    final List<String> pool = random.nextInt(4) > 0 && read.isNotEmpty ? read : all;
    final String path = pool[random.nextInt(pool.length)];
    switch (random.nextInt(24)) {
      case 0:
        return PackEdit(pack.remove(path), 'remove $path');
      case 1:
        final String copy = '${path.substring(0, path.length - 5)}-copy.json';
        return PackEdit(pack.write(copy, pack.files[path]!), 'add $copy');
      case 2:
        final List<String> gone = <String>[
          for (final String name in inputs.paths)
            if (name.endsWith('.json') && !pack.files.containsKey(name)) name,
        ];
        if (gone.isNotEmpty) {
          final String name = gone[random.nextInt(gone.length)];
          return PackEdit(pack.write(name, pack.files[path]!), 'add $name from $path');
        }
    }
    final Json doc = pack.read(path);
    final String field = _change(doc, random);
    return PackEdit(pack.write(path, doc), '$path $field');
  }

  static int _weight(List<dynamic>? fields) {
    final int count = fields?.length ?? 12;
    return count * count * count ~/ 8 + 1;
  }

  static Object? _altered(Object? value, math.Random random) => switch (value) {
    final bool v => !v,
    final int v => v + random.nextInt(41) - 20,
    final double v => v * (.25 + random.nextDouble() * 2) + .01,
    final String v => random.nextBool() ? '$v-x' : 'minecraft:stone',
    _ => random.nextInt(9),
  };

  static String _change(Json doc, math.Random random) {
    Object node = doc;
    String at = '';
    while (true) {
      final List<Object> keys = <Object>[
        if (node is Json) ...node.keys,
        if (node is List<dynamic>)
          for (int i = 0; i < node.length; i++) i,
      ];
      if (keys.isEmpty) {
        if (node is Json) node['added'] = 1;
        return '$at added';
      }
      final Object key = keys[random.nextInt(keys.length)];
      final Object? value = node is Json ? node[key] : (node as List<dynamic>)[key as int];
      at = '$at/$key';
      if ((value is Json || value is List<dynamic>) && random.nextInt(5) > 0) {
        node = value!;
        continue;
      }
      if (random.nextInt(5) == 0) {
        if (node is Json) {
          node.remove(key);
        } else {
          (node as List<dynamic>).removeAt(key as int);
        }
        return '$at removed';
      }
      final Object? next = _altered(value, random);
      if (node is Json) {
        node[key as String] = next;
      } else {
        (node as List<dynamic>)[key as int] = next;
      }
      return '$at = $next';
    }
  }
}
