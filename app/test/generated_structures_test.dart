import 'dart:typed_data';

import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/bundle_io.dart';
import 'package:iris_studio/iob.dart';
import 'package:iris_studio/object_doors.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/preview.dart' show Voxel;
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

/// A hold with a hall that a snippet names, a vault without objects and a village around a square.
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
    'structures/village.json': _layout('town', <String, dynamic>{
      'center': <Object>[_place('square')],
    }),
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
      'structures/realm/hold/moor.json', 'structures/realm/hold/snow.json', 'structures/vault.json', 'structures/village.json', //
    ];

    test('are told from those that have none yet, also after an edit', () {
      final PackInspector inspector = PackInspector(schemas);
      expect(inspector.index(pack).layouts, layouts);
      final Pack bare = pack.write('structures/village.json', <String, dynamic>{});
      expect(inspector.index(bare).layouts, layouts.take(3));
    });

    test('are known when another thread has read the pack', () async {
      final PackInspector inspector = PackInspector(schemas);
      final Parcel found = await surveyPack(pack, repositoryBundle('..', 'iris/editor'));
      // The documents themselves cannot be read here, so all facts come from the other thread.
      final Pack silent = Pack(pack.key, <String, Uint8List>{
        for (final String path in pack.files.keys) path: Uint8List(1),
      });
      await inspector.prepare(silent, SketchJob<Parcel?>(Future<Parcel?>.value(found), () {}));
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

  group('a new layout', () {
    test('has the kinds Iris has', () {
      expect(layoutKinds(schemas), unorderedEquals(<String>['site', 'town', 'compound', 'dungeon', 'assembly']));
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
        'assembly': <String, dynamic>{'start': placed},
      });
    });

    test('joins the first object that a door leads on from', () {
      Pack doors(Pack to, String key, List<ObjectDoor> of) => to.edit(<String, Uint8List?>{
        'objects/$key.iob': encodeFixedObject(5, 5, 5, <Voxel>[(x: 0, y: 0, z: 0, block: 'minecraft:stone')]),
      }).write('doors/$key.json', <String, dynamic>{'doors': <Json>[for (final ObjectDoor door in of) door.written]});
      const ObjectDoor west = ObjectDoor(side: 'WEST', z: 1), east = ObjectDoor(side: 'EAST', x: 4, z: 1);
      Json begin(Pack of) => startAssembly(of, of.files.keys.where((String file) => file.startsWith('doors/')));
      expect(begin(pack), isEmpty);

      Pack halls = doors(pack, 'cell', <ObjectDoor>[west]);
      final List<Json> cell = <Json>[_place('cell')];
      expect(begin(halls), <String, dynamic>{'start': cell, 'pieces': cell, 'count': 2, 'buried': true}, reason: 'on the surface its one door would be the way in');
      halls = doors(halls, 'broken', <ObjectDoor>[west, east.changed(x: 9)]);
      halls = doors(halls, 'gone', <ObjectDoor>[west, east]).remove('objects/gone.iob');
      expect(begin(halls)['start'], cell);
      halls = doors(halls, 'stairs', <ObjectDoor>[west, east.changed(y: 2)]);
      expect(begin(halls)['start'], <Json>[_place('stairs')]);
      expect(begin(halls)['buried'], isTrue);
      final Pack hall = doors(pack, 'hall', <ObjectDoor>[west, east]);
      expect(begin(hall).keys, <String>['start', 'pieces', 'count'], reason: 'it stands on the ground');

      const ObjectDoor up = ObjectDoor(side: 'UP', x: 2, y: 4, z: 2, height: 1), down = ObjectDoor(side: 'DOWN', x: 2, z: 2, height: 1);
      expect(begin(doors(pack, 'hall', <ObjectDoor>[west, east, up])).keys, <String>['start', 'pieces', 'count'], reason: 'its ways on one floor count');
      expect(begin(doors(pack, 'tower', <ObjectDoor>[up, down]))['buried'], isTrue);
      expect(begin(doors(pack, 'hut', <ObjectDoor>[up])), <String, dynamic>{'start': <Json>[_place('hut')]}, reason: 'nothing goes on from it');
      expect(begin(doors(pack, 'porch', <ObjectDoor>[west.changed(leadsTo: <String>['none'])])), <String, dynamic>{'start': <Json>[_place('porch')]});
      expect(begin(doors(pack, 'lane', <ObjectDoor>[west.changed(leadsTo: <String>['road']), east.changed(kind: 'road', leadsTo: <String>['none'])]))['count'], 2, reason: 'the second only lets in');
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
}
