import 'dart:typed_data';

import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/bundle_io.dart';
import 'package:iris_studio/iob.dart';
import 'package:iris_studio/object_doors.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/pack_kinds.dart';
import 'package:iris_studio/preview.dart' show Voxel;
import 'package:iris_studio/resources.dart';
import 'package:iris_studio/schema.dart';
import 'package:iris_studio/templates.dart';
import 'package:test/test.dart';

import 'resource_index_test.dart' show describe;

/// A slab of stone, 5 wide, 4 high and 5 deep.
final Uint8List _object = encodeFixedObject(5, 4, 5, <Voxel>[
  for (int x = -2; x <= 2; x++)
    for (int z = -2; z <= 2; z++) (x: x, y: -2, z: z, block: 'minecraft:stone'),
]);

Json _doors([List<Object> doors = const <Object>[
  <String, Object>{'side': 'SOUTH', 'position': <String, int>{'x': 2, 'y': 1, 'z': 4}},
]]) => <String, dynamic>{'doors': doors};

Json _camp(List<String> objects) => <String, dynamic>{
  'layout': <String, dynamic>{
    'site': <String, dynamic>{
      'objects': <Object>[<String, Object>{'place': objects}],
    },
  },
};

Pack _pack(Map<String, Object> files) => Pack('realm', <String, Uint8List>{
  'dimensions/realm.json': encodeDocument(<String, Object>{
    'regions': <String>['starter'],
    'structures': <Object>[<String, Object>{'structures': <String>['camp']}],
  }),
  'regions/starter.json': encodeDocument(<String, Object>{'landBiomes': <Object>[]}),
  for (final MapEntry<String, Object> file in files.entries)
    file.key: file.value is Uint8List ? file.value as Uint8List : encodeDocument(file.value),
});

void main() {
  final Schemas schemas = Schemas(repositoryBundle('..', 'iris/editor'));
  ResourceIndex indexOf(Pack pack) => PackInspector(schemas).index(pack);
  List<String> problems(ResourceIndex index) => index.errors.where((String line) => line.startsWith('doors/')).toList();

  test('the doors belong to their object, which is on the list for both', () {
    final ResourceIndex index = indexOf(_pack(<String, Object>{
      'structures/camp.json': _camp(<String>['keep/hall']),
      'objects/keep/hall.iob': _object,
      'doors/keep/hall.json': _doors(),
    }));
    expect(index.names.kindOf('doors/keep/hall.json'), PackKind.doors);
    expect(index.names.files[PackKind.doors], isNull);
    expect(index.names.entryOf('doors/keep/hall.json'), 'objects/keep/hall.iob');
    expect(index.names.files[index.names.kindOf('objects/keep/hall.iob')], <String>['objects/keep/hall.iob']);
    expect(index.uses['objects/keep/hall.iob']!.single.to, 'doors/keep/hall.json');
    expect(index.usedBy['doors/keep/hall.json']!.single.from, 'objects/keep/hall.iob');
    expect(index.dependencies('structures/camp.json'),
        <String>{'structures/camp.json', 'objects/keep/hall.iob', 'doors/keep/hall.json'});
    expect(problems(index), isEmpty);
  });

  test('doors that Iris refuses are problems at their entry, used or not', () {
    final ResourceIndex index = indexOf(_pack(<String, Object>{
      'objects/hall.iob': _object,
      'doors/hall.json': _doors(<Object>[
        <String, Object>{'side': 'SOUTH', 'position': <String, int>{'x': 2, 'y': 1, 'z': 4}},
        <String, Object>{'side': 'EAST', 'position': <String, int>{'x': 4, 'y': 3, 'z': 1}},
        <String, Object>{'side': 'SOUTH', 'position': <String, int>{'x': 1, 'y': 1, 'z': 4}, 'width': 3},
      ]),
      'doors/lost.json': _doors(),
      'doors/broken.json': <String, Object>{'doors': <Object>[]},
      'objects/broken.iob': _object,
    }));
    final List<String> found = problems(index);
    expect(found, contains('doors/hall.json  /  doors › #2   lies outside the object, which is 5 wide, 4 high and 5 deep'));
    expect(found, contains('doors/hall.json  /  doors › #3   overlaps door 1'));
    expect(found, contains('doors/lost.json  /  needs objects/lost.iob'));
    expect(found.where((String line) => line.startsWith('doors/broken.json')), hasLength(1));
    final SettingLocation at = index.locations[found.firstWhere((String line) => line.contains('overlaps'))]!;
    expect(at.file, 'doors/hall.json');
    expect(at.trail, <Object>['doors', 2]);
  });

  test('an object and its doors are renamed and copied together, from either side', () {
    final Pack pack = _pack(<String, Object>{
      'structures/camp.json': _camp(<String>['keep/hall']),
      'objects/keep/hall.iob': _object,
      'doors/keep/hall.json': _doors(),
      // Doors without an object keep their key to themselves.
      'doors/keep/tower.json': _doors(),
    });
    for (final String from in const <String>['objects/keep/hall.iob', 'doors/keep/hall.json']) {
      final (Pack next, String dest) = indexOf(pack).renameTo(from, 'Great room');
      expect(partnerOf(dest), isIn(next.files.keys), reason: from);
      expect(next.files.keys, containsAll(<String>['objects/keep/great-room.iob', 'doors/keep/great-room.json']));
      expect(next.files.keys, isNot(anyOf(contains('objects/keep/hall.iob'), contains('doors/keep/hall.json'))));
      expect(indexOf(next).dependencies('structures/camp.json'), hasLength(3));

      expect(indexOf(pack).renameTo(from, 'Tower').$2, contains('/keep/tower-2.'));
      final (Pack twice, _) = indexOf(pack).copyTo(from, 'Second');
      expect(twice.files.keys, containsAll(<String>[
        'objects/keep/hall.iob', 'doors/keep/hall.json', 'objects/keep/second.iob', 'doors/keep/second.json', //
      ]));
      expect(indexOf(twice).dependencies('structures/camp.json'), contains('objects/keep/hall.iob'));
    }
    final (Pack alone, String dest) = indexOf(pack).renameTo('doors/keep/tower.json', 'Wall');
    expect(dest, 'doors/keep/wall.json');
    expect(alone.files.keys, isNot(contains('objects/keep/wall.iob')));
  });

  test('an index that follows an edit knows the doors like a new one', () {
    final PackInspector inspector = PackInspector(schemas);
    Pack pack = _pack(<String, Object>{'structures/camp.json': _camp(<String>['hall']), 'objects/hall.iob': _object});
    inspector.index(pack);
    void edit(Map<String, Uint8List?> changes) {
      pack = pack.edit(changes);
      expect(describe(inspector.index(pack)), describe(indexOf(pack)), reason: '${changes.keys}');
    }

    edit(<String, Uint8List?>{'doors/hall.json': encodeDocument(_doors())});
    expect(inspector.index(pack).usedBy['doors/hall.json'], hasLength(1));
    edit(<String, Uint8List?>{'objects/hall.iob': null});
    edit(<String, Uint8List?>{'objects/hall.iob': _object});
    edit(<String, Uint8List?>{'doors/hall.json': null});
    expect(inspector.index(pack).uses['objects/hall.iob'], isNull);
  });

  test('a world that places an object reaches its doors', () {
    final Pack pack = _pack(<String, Object>{
      'structures/camp.json': _camp(<String>['hall']),
      'objects/hall.iob': _object,
      'doors/hall.json': _doors(),
    });
    expect(indexOf(pack).reachable, contains('doors/hall.json'));
    expect(indexOf(pack.remove('structures/camp.json')).reachable, isNot(contains('doors/hall.json')));
  });

  test('a template of an object brings its doors under the same key', () {
    final Pack pack = _pack(<String, Object>{
      'structures/camp.json': _camp(<String>['hall']),
      'objects/hall.iob': _object,
      'doors/hall.json': _doors(),
    });
    final StudioTemplate object = StudioTemplate.capture(indexOf(pack), 'objects/hall.iob', 'Hall', schemas);
    final StudioTemplate camp = StudioTemplate.capture(indexOf(pack), 'structures/camp.json', 'Camp', schemas);
    expect(object.source.files.keys, hasLength(2));
    final Pack second = object.instantiate(pack, 'Hall', const <String, String>{});
    expect(second.files.keys, containsAll(<String>['objects/hall-2.iob', 'doors/hall-2.json']));
    // The archive opens again.
    final StudioTemplate opened = StudioTemplate.open(camp.archive, schemas);
    final Pack third = opened.instantiate(pack, 'Camp', const <String, String>{});
    expect(third.files.keys, containsAll(<String>['structures/camp-2.json', 'objects/hall-2.iob', 'doors/hall-2.json']));
    expect(indexOf(third).dependencies('structures/camp-2.json'),
        <String>{'structures/camp-2.json', 'objects/hall-2.iob', 'doors/hall-2.json'});
  });
}
