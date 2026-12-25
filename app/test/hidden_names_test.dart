import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/bundle_io.dart';
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/distribution.dart';
import 'package:iris_studio/export_files.dart';
import 'package:iris_studio/hidden_names.dart';
import 'package:iris_studio/iob.dart';
import 'package:iris_studio/object_doors.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/preview.dart' show Voxel;
import 'package:iris_studio/resources.dart';
import 'package:iris_studio/schema.dart';
import 'package:test/test.dart';

/// Another block for each object, so that the test can tell them apart under any name.
Uint8List _object(int height) => encodeFixedObject(3, height, 3, <Voxel>[(x: 0, y: 0, z: 0, block: 'minecraft:stone')]);

const List<String> _names = <String>['trees/tall-oak', 'ruins/old-hall', 'ruins/old-gate', 'cellar-room', 'camp-fire', 'grave-stone', 'spare-rock'];

void main() {
  final PackInspector inspector = PackInspector(Schemas(repositoryBundle('..', 'iris/editor')));
  final Pack base =
      (Creation(Foundation.standard)
            ..name = 'Stone hills'
            ..key = 'hills')
          .build();
  final String biome = base.files.keys.firstWhere((String path) => path.startsWith('biomes/'));
  final Pack pack = base.edit(<String, Uint8List?>{
    for (final (int i, String name) in _names.indexed) 'objects/$name.iob': _object(i + 1),
    for (final MapEntry<String, Json> file in <String, Json>{
      biome: <String, dynamic>{
        ...base.read(biome),
        'objects': <Object>[
          <String, Object>{'place': <String>['trees/tall-oak', 'procedural/bush', 'trees/tall-oak'], 'allowedCollisions': <String>['grave-stone']},
          'snippet/object-placer/stones',
        ],
      },
      base.dimension: <String, dynamic>{
        ...base.read(base.dimension),
        'staticObjects': <Object>[<String, Object>{'object': 'camp-fire', 'x': 8, 'y': 80, 'z': 8}],
      },
      'snippet/object-placer/stones.json': <String, dynamic>{'place': <String>['grave-stone']},
      'procedural/bush.json': <String, dynamic>{
        'parts': <Object>[
          <String, Object>{'object': <String, Object>{'place': <String>['camp-fire']}},
        ],
      },
      'structures/camp.json': <String, dynamic>{
        'layout': <String, dynamic>{
          'site': <String, dynamic>{
            'objects': <Object>[
              <String, Object>{'place': <String>['ruins/old-hall', 'ruins/old-gate']},
            ],
          },
        },
      },
      'structures/deep.json': <String, dynamic>{
        'layout': <String, dynamic>{
          'dungeon': <String, dynamic>{
            'rooms': <Object>[
              <String, Object>{'place': <String>['cellar-room']},
            ],
          },
        },
      },
      'mods/quarry.json': <String, dynamic>{
        'removeObjects': <String>['spare-rock'],
        'objectReplacers': <Object>[
          <String, Object>{'find': <String>['ruins/old-gate'], 'replace': 'grave-stone'},
        ],
      },
      'doors/ruins/old-hall.json': <String, dynamic>{
        'doors': <Object>[
          <String, Object>{'side': 'SOUTH', 'position': <String, int>{'x': 1, 'y': 0, 'z': 2}},
        ],
      },
    }.entries)
      file.key: encodeDocument(file.value),
  });
  List<String> objects(Pack pack) => <String>[for (final String path in pack.files.keys) if (path.endsWith('.iob')) path];

  /// The objects that every document names, by their height.
  Map<String, Object> named(Pack pack) {
    final ResourceIndex index = PackInspector(inspector.schemas).index(pack);
    return <String, Object>{
      for (final String path in pack.files.keys)
        if (!path.startsWith('objects/') && !path.startsWith('doors/'))
          path: <Object>[
            for (final Link link in index.uses[path] ?? const <Link>[])
              if (link.to.endsWith('.iob')) (link.trail.join('/'), sizeOf(pack, link.to)?.height),
          ],
    };
  }

  test('the test pack names its objects in all the ways', () {
    expect(named(pack).values.expand((Object each) => each as List<Object>), hasLength(12));
  });

  test('every object gets a random name that all settings follow', () async {
    final Pack hidden = await hideObjectNames(inspector.index(pack), pack);
    expect(objects(hidden), hasLength(_names.length));
    expect(objects(hidden).where((String path) => path.startsWith('objects/trees/')), hasLength(1));
    for (final String path in objects(hidden)) {
      expect(path, matches(r'^objects/(trees/)?[0-9a-f]{32}\.iob$'));
    }
    for (final MapEntry<String, Uint8List> file in hidden.files.entries) {
      final String text = '${file.key} ${utf8.decode(file.value, allowMalformed: true)}';
      for (final String name in _names) {
        expect(text, isNot(contains(name)), reason: '$name in ${file.key}');
      }
    }
    expect(named(hidden), named(pack));
    final ResourceIndex before = inspector.index(pack), after = PackInspector(inspector.schemas).index(hidden);
    expect(after.broken, isEmpty);
    expect(after.exportErrors, before.exportErrors);
  });

  test('doors go with their object', () async {
    final Pack hidden = await hideObjectNames(inspector.index(pack), pack);
    final String doors = hidden.files.keys.singleWhere((String path) => path.startsWith('doors/'));
    expect(sizeOf(hidden, partnerOf(doors))?.height, 2);
    expect(hidden.files[doors], pack.files['doors/ruins/old-hall.json']);
  });

  test('two exports have different names, and the pack in the editor stays', () async {
    final Map<String, Uint8List> before = Map<String, Uint8List>.of(pack.files);
    final Pack one = await hideObjectNames(inspector.index(pack), pack), two = await hideObjectNames(inspector.index(pack), pack);
    expect(objects(one).toSet().intersection(objects(two).toSet()), isEmpty);
    expect(pack.files, before);
    final Pack again = await hideObjectNames(inspector.index(pack), pack, random: math.Random(4));
    expect(objects(await hideObjectNames(inspector.index(pack), pack, random: math.Random(4))), objects(again));
  });

  test('a file that names no object keeps its bytes', () async {
    final Pack hidden = await hideObjectNames(inspector.index(pack), pack);
    final String region = pack.files.keys.firstWhere((String path) => path.startsWith('regions/'));
    expect(hidden.files[region], same(pack.files[region]));
  });

  test('only a compiled pack hides them, and only when asked', () async {
    final ResourceIndex index = inspector.index(pack);
    const ExportOptions hide = ExportOptions(hideObjects: true);
    expect(identical(await exportFiles(index, const ExportOptions(), compiled: true), pack), isTrue);
    expect(identical(await exportFiles(index, hide), pack), isTrue);
    expect(objects(await exportFiles(index, hide, compiled: true)), isNot(contains('objects/camp-fire.iob')));
    final Pack least = await exportFiles(index, hide.copyWith(removeUnused: true), compiled: true);
    final Pack used = await exportFiles(index, const ExportOptions(removeUnused: true));
    expect(objects(used), hasLength(lessThan(_names.length)));
    expect(objects(least), hasLength(objects(used).length));
    expect(least.files, hasLength(used.files.length));
  });
}
