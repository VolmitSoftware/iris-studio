import 'dart:typed_data';

import 'package:iris_studio/bundle_io.dart';
import 'package:iris_studio/iob.dart';
import 'package:iris_studio/object_wall.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/preview.dart' show Voxel;
import 'package:iris_studio/recipes.dart';
import 'package:iris_studio/resources.dart';
import 'package:iris_studio/schema.dart';
import 'package:test/test.dart';

final Uint8List _stone = encodeFixedObject(1, 1, 1, <Voxel>[(x: 0, y: 0, z: 0, block: 'minecraft:stone')]);

Map<String, dynamic> _recipe(int variants) => <String, dynamic>{...recipeTemplate(recipeTemplates.first), 'variants': variants};

void main() {
  final PackInspector inspector = PackInspector(Schemas(repositoryBundle('..', 'iris/editor')));
  final Pack pack = Pack('field', <String, Uint8List>{
    for (final String key in <String>['trees/oak/oak10', 'trees/oak/oak9', 'trees/birch/tall', 'rocks/boulder', 'loose'])
      'objects/$key.iob': _stone,
    'objects/trees/oak/notes.txt': Uint8List(3),
  })
      .write('procedural/trees/canopy.json', _recipe(3))
      .write('procedural/arch.json', _recipe(1))
      .write('biomes/plains.json', <String, dynamic>{
        'objects': <dynamic>[
          <String, dynamic>{'place': <dynamic>['trees/oak/oak9', 'procedural/trees/canopy#1']},
        ],
      });
  final ResourceIndex index = inspector.index(pack);
  final ObjectWall wall = ObjectWall(index);
  List<String> keys(List<WallObject> objects) => <String>[for (final WallObject object in objects) object.key];

  test('files come first, then every variant, by folder and name', () {
    expect(keys(wall.objects), <String>[
      'objects/loose.iob',
      'objects/rocks/boulder.iob',
      'objects/trees/birch/tall.iob',
      'objects/trees/oak/oak9.iob',
      'objects/trees/oak/oak10.iob',
      'procedural/arch.json#0',
      'procedural/trees/canopy.json#0',
      'procedural/trees/canopy.json#1',
      'procedural/trees/canopy.json#2',
    ]);
    expect(wall.files, 7);
    expect(wall['objects/trees/oak/oak9.iob']!.name, 'Oak 9');
    expect(wall['procedural/trees/canopy.json#2']!.name, endsWith('#2'));
  });

  test('folders count what is in them and in theirs', () {
    expect(<String>[for (final WallFolder f in wall.folders.values) '${f.depth} ${f.title} ${f.count}'], <String>[
      '0 Objects 5', '1 Rocks 1', '1 Trees 3', '2 Birch 1', '2 Oak 2', //
      '0 Recipes 4', '1 Trees 3',
    ]);
  });

  test('a search finds names and paths inside a folder', () {
    expect(keys(wall.find('oak 9')), <String>['objects/trees/oak/oak9.iob']);
    expect(keys(wall.find('trees oak')), containsAll(<String>['objects/trees/oak/oak9.iob', 'objects/trees/oak/oak10.iob']));
    expect(keys(wall.find('', folder: 'objects/trees')), hasLength(3));
    expect(keys(wall.find('oak', folder: 'objects/rocks')), isEmpty);
    expect(wall.find('', folder: 'objects/tree'), isEmpty);
  });

  test('a placement takes a whole recipe or some of its variants', () {
    expect(wall.placementKeys(<String>{'objects/loose.iob', 'procedural/trees/canopy.json#0', 'procedural/trees/canopy.json#2'}),
        <String>['loose', 'procedural/trees/canopy#0', 'procedural/trees/canopy#2']);
    expect(wall.placementKeys(<String>{for (int i = 0; i < 3; i++) 'procedural/trees/canopy.json#$i'}), <String>['procedural/trees/canopy']);
    expect(wall.filesOf(<String>{'procedural/trees/canopy.json#1', 'procedural/trees/canopy.json#0', 'objects/loose.iob'}),
        <String>['objects/loose.iob', 'procedural/trees/canopy.json']);
  });

  test('placed objects are used by the biome', () {
    final Pack placed = placeObjects(pack, 'biomes/plains.json', <String>['loose', 'procedural/arch#0']);
    expect(placed.read('biomes/plains.json')['objects'], hasLength(2));
    final ResourceIndex next = inspector.index(placed);
    expect(next.usedBy['objects/loose.iob']!.single.from, 'biomes/plains.json');
    expect(next.usedBy['procedural/arch.json'], hasLength(1));
  });

  test('a deletion counts what still uses a file, but not the other files that go', () {
    expect(outsideLinks(index, <String>['objects/trees/oak/oak9.iob', 'objects/loose.iob']).map((Link link) => link.from), <String>['biomes/plains.json']);
    expect(outsideLinks(index, <String>['objects/trees/oak/oak9.iob', 'biomes/plains.json']), isEmpty);
  });

  test('the count of variants follows an edit', () {
    final Pack more = pack.write('procedural/arch.json', _recipe(4));
    expect(ObjectWall(inspector.index(more)).objects, hasLength(12));
  });
}
