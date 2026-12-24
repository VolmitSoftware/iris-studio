import 'dart:typed_data';

import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/bundle_io.dart';
import 'package:iris_studio/file_groups.dart';
import 'package:iris_studio/noise.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/resources.dart';
import 'package:iris_studio/schema.dart';
import 'package:iris_studio/sketch_codec.dart';
import 'package:iris_studio/sketches.dart' show SketchJob;
import 'package:iris_studio/structure_layouts.dart';
import 'package:test/test.dart';

Json _place(String key) => <String, dynamic>{
  'place': <String>[key],
};

Json _layout(String kind, Json settings) => <String, dynamic>{
  'layout': <String, dynamic>{kind: settings},
};

/// A hold with a hall that a snippet names, a vault without objects and a village of pieces.
final Pack pack = Pack('realm', <String, Uint8List>{
  for (final MapEntry<String, Object> file in <String, Object>{
    'dimensions/realm.json': <String, dynamic>{
      'regions': <String>['moor'],
      'water': 1,
    },
    'regions/moor.json': <String, dynamic>{'landBiomes': <String>['heath']},
    'biomes/heath.json': <String, dynamic>{'name': 'Heath'},
    'caves/tube.json': <String, dynamic>{'tunnel': <String, dynamic>{}},
    'caves/holes.json': <String, dynamic>{},
    'structures/realm/hold/moor.json': _layout('compound', <String, dynamic>{
      'main': <Object>['snippet/layout-piece/halls'],
    }),
    'structures/realm/hold/snow.json': _layout('compound', <String, dynamic>{
      'main': <Object>[_place('procedural/houses/hall')],
    }),
    'structures/vault.json': _layout('dungeon', <String, dynamic>{}),
    'structures/village.json': <String, dynamic>{'startPool': 'village/start'},
    'jigsaw-pools/village/start.json': <String, dynamic>{
      'pieces': <Object>[
        <String, dynamic>{'piece': 'village/square'},
      ],
    },
    'jigsaw-pieces/village/square.json': <String, dynamic>{'object': 'square'},
    'snippet/layout-piece/halls.json': _place('procedural/houses/hall'),
    'procedural/houses/hall.json': <String, dynamic>{
      'parts': <Object>[
        <String, dynamic>{
          'object': _place('procedural/well'),
        },
      ],
    },
    'procedural/well.json': <String, dynamic>{},
    'procedural/shed.json': <String, dynamic>{},
  }.entries)
    file.key: encodeDocument(file.value),
  'objects/square.iob': Uint8List(12),
});

void main() {
  final Schemas schemas = Schemas(repositoryBundle('..', 'iris/editor'));

  group('structures with a layout', () {
    const List<String> layouts = <String>[
      'structures/realm/hold/moor.json', 'structures/realm/hold/snow.json', 'structures/vault.json', //
    ];

    test('are told from those made of pieces, also after an edit', () {
      final PackInspector inspector = PackInspector(schemas);
      expect(inspector.index(pack).layouts, layouts);
      final Pack pieces = pack.write('structures/vault.json', <String, dynamic>{'startPool': 'village/start'});
      expect(inspector.index(pieces).layouts, layouts.take(2));
    });

    test('are known when another thread has read the pack', () async {
      final PackInspector inspector = PackInspector(schemas);
      final Parcel found = await surveyPack(pack, repositoryBundle('..', 'iris/editor'));
      // The documents themselves cannot be read here, so all facts come from the other thread.
      final Pack silent = Pack(pack.key, <String, Uint8List>{
        for (final String path in pack.files.keys) path: Uint8List(1),
      });
      final NoiseAtlas noise = NoiseAtlas()..names = schemas.values.noiseNames;
      await inspector.prepare(silent, SketchJob<Parcel?>(Future<Parcel?>.value(found), () {}), noise);
      expect(inspector.index(silent).layouts, layouts);
      expect(inspector.index(silent).passages, <String>{'caves/tube.json'});
    });
  });

  test('a building leads to every structure that stands it up, through snippets and other recipes', () {
    final ResourceIndex index = PackInspector(schemas).index(pack);
    const List<String> holds = <String>['structures/realm/hold/moor.json', 'structures/realm/hold/snow.json'];
    expect(index.structuresWith('procedural/houses/hall.json'), holds);
    expect(index.structuresWith('procedural/well.json'), holds);
    expect(index.structuresWith('objects/square.iob'), <String>['structures/village.json']);
    expect(index.structuresWith('procedural/shed.json'), isEmpty);
  });

  group('groups of a list', () {
    List<String> named(List<String> files) => <String>[
      for (final FileGroup group in fileGroups(files)) '${group.name}: ${group.files.map(group.short).join(' ')}',
    ];

    test('take a structure by the folder it is in and a recipe by its first folder', () {
      expect(
        named(<String>[
          'procedural/houses/hall.json',
          'procedural/houses/yard/shed.json',
          'procedural/well.json',
          'structures/realm/hold/moor.json',
          'structures/realm/hold/snow.json',
          'structures/realm/worn-hold/moor.json',
          'structures/vault.json',
        ]),
        <String>[
          ': well', ': vault', 'hold: moor snow', 'houses: hall yard/shed', 'worn-hold: moor', //
        ],
      );
    });

    test('get the folder above when two have the same name', () {
      expect(
        named(<String>['structures/moor/hold/a.json', 'structures/snow/hold/a.json', 'structures/snow/inn/a.json']),
        <String>['inn: a', 'moor/hold: a', 'snow/hold: a'],
      );
    });

    test('have a title to read', () {
      expect(
        <String>[
          for (final FileGroup group in fileGroups(<String>['structures/a/worn-hold/b.json', 'structures/c/worn-hold/b.json', 'procedural/old_trees/oak.json'])) group.title,
        ],
        <String>['A / Worn hold', 'C / Worn hold', 'Old trees'],
      );
    });
  });

  group('a new layout', () {
    test('has the kinds Iris has', () {
      expect(layoutKinds(schemas), unorderedEquals(<String>['site', 'town', 'compound', 'dungeon']));
    });

    test('begins with something to place where Iris needs it', () {
      final Json layouts = <String, dynamic>{
        for (final String kind in layoutKinds(schemas)) kind: startLayout(schemas, kind, (String folder) => 'first/$folder'),
      };
      final List<Json> placed = <Json>[_place('first/objects')];
      expect(layouts, <String, dynamic>{
        'site': <String, dynamic>{'center': placed},
        'town': <String, dynamic>{'buildings': placed},
        'compound': <String, dynamic>{'main': placed},
        'dungeon': <String, dynamic>{},
      });
    });

    test('takes the first recipe that builds a house, past the ones that cannot be read', () {
      final Pack houses = pack
          .write('procedural/broken.json', Uint8List.fromList(<int>[123]))
          .write('procedural/houses/barn.json', <String, dynamic>{
            'parts': <Object>[
              <String, dynamic>{
                'children': <Object>[<String, dynamic>{'building': <String, dynamic>{}}],
              },
            ],
          });
      expect(firstBuilding(pack, pack.files.keys), isNull);
      expect(firstBuilding(houses, houses.files.keys.toList()..sort()), 'procedural/houses/barn');
    });
  });

  test('a list is searched by the names it shows', () {
    expect(matchesPath('structures/realm/hold/moor.json', 'holds'), isTrue);
    expect(matchesPath('structures/realm/worn-hold/moor.json', 'Worn hold'), isTrue);
    expect(matchesPath('structures/realm/worn-hold/moor.json', ' worn-hold/m'), isTrue);
    expect(matchesPath('structures/realm/worn-hold/moor.json', 'snow'), isFalse);
    expect(matchesPath('structures/realm/worn-hold/moor.json', ''), isTrue);
  });
}
