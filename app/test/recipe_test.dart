import 'dart:math' as math;
import 'dart:typed_data';

import 'package:iris_studio/atlas.dart';
import 'package:iris_studio/bundle_io.dart';
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/iob.dart';
import 'package:iris_studio/iris_data.dart';
import 'package:iris_studio/iris_options.dart';
import 'package:iris_studio/iris_values.dart';
import 'package:iris_studio/nbt.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/preview.dart';
import 'package:iris_studio/recipes.dart';
import 'package:iris_studio/resources.dart';
import 'package:iris_studio/schema.dart';
import 'package:test/test.dart';

void main() {
  final Schemas schemas = Schemas(repositoryBundle('..', 'iris/editor'));
  final pack =
      (Creation(Foundation.overworld)
            ..key = 'sample'
            ..name = 'Sample')
          .build();
  Recipe from(String name) => Recipe(Schemas.copy(recipeTemplate(name)));
  test('object templates and isolated subtree previews are repeatable', () {
    for (final String name in <String>[...recipeTemplates, ...buildingTemplates]) {
      final recipe = from(name);
      expect(recipe.issues, isEmpty, reason: name);
      final growth = Growth(pack, recipe, 42, 0);
      expect(growth.clipped, isFalse, reason: name);
      expect(growth.model().voxels, isNotEmpty, reason: name);
      expect(
        growth.model().voxels,
        Growth(pack, recipe, 42, 0).model().voxels,
        reason: name,
      );
    }
    final growth = Growth(pack, from('Branching oak'), 42, 0);
    final leaves = growth.model('parts.0.children.1').voxels;
    expect(leaves, isNotEmpty);
    expect(leaves.every((v) => v.block.endsWith('leaves')), isTrue);
  });
  test('a building template has rooms, a door and the size of its plot', () {
    for (final String name in buildingTemplates) {
      final Json doc = Schemas.copy(recipeTemplate(name)) as Json;
      final Pack draft = pack.write('procedural/house.json', doc).write('biomes/starter.json', <String, dynamic>{
        'objects': <Json>[<String, dynamic>{'place': <String>['procedural/house']}],
      });
      final ResourceIndex index = PackInspector(schemas).index(draft);
      expect(<Object>[...index.exportErrors, ...index.unrecognized.keys, ...index.compatibility], isEmpty, reason: name);
      final Json building = doc['parts'][0]['building'] as Json;
      expect(building['rooms'], isNotEmpty, reason: name);
      expect(building['doors'], isNotEmpty, reason: name);
      expect(<Object?>[for (final Json param in Recipe(doc).params) param['name']], containsAll(<String>['width', 'depth']), reason: name);
      expect(building['width'], <String, dynamic>{'param': 'width'}, reason: name);
      expect(building['depth'], <String, dynamic>{'param': 'depth'}, reason: name);
      final Set<Object?> roles = <Object?>{for (final Object? material in doc['materials'] as List<dynamic>) (material! as Json)['role']};
      expect(roles, containsAll(<String>['wall', 'floor', 'roof']), reason: name);
    }
  });
  test('a house rolls one lean for its walls and a separate roof and room plan', () {
    for (final name in ['Crooked house', 'Domed tower']) {
      final recipe = from(name);
      expect(recipe.hasHouseControls, isTrue);
      final building = recipe.nodes.first.shape;
      final tower = name == 'Domed tower';
      final lean = recipe.params.firstWhere((p) => p['name'] == 'crookedness');
      expect(lean['value'], tower ? 0 : [0, 2]);
      if (tower) expect(recipe.usualParams['roof_bend'], 0);
      expect((building['footprints'] as List).length, greaterThan(1));
      expect((building['roofs'] as List).length, greaterThan(1));
      final random = math.Random(83);
      final rolls = {for (var i = 0; i < 60; i++) recipe.rollParams(random)['crookedness']};
      expect(rolls, tower ? {0} : {0, 1, 2});
      for (final room in building['rooms'] as List) {
        final choices = (room['furniture'] as List).where((f) => f['when']?['param'] == 'layout');
        expect(choices.map((f) => f['at']), ['WALL', 'MIDDLE', 'FAR_WALL']);
        for (final (i, f) in choices.indexed) {
          expect(f['when'], {'param': 'layout', 'min': i, 'max': i});
          expect(f['count'], {'param': 'decor'});
        }
      }
      final sketches = <List<Voxel>>[];
      for (int preset = 0; preset <= 2; preset++) {
        lean['value'] = preset;
        sketches.add(Growth(pack, recipe, 42, 0).model().voxels);
      }
      expect(sketches.first, isNot(sketches[1]));
      expect(sketches[1], isNot(sketches.last));
      building['lean'] = 0;
      expect(recipe.hasHouseControls, isFalse);
    }
    expect(from('Cottage').hasHouseControls, isFalse);
  });
  test('a part that names no block has the block of its class', () {
    Set<String> blocks(Json material, [List<Json> decorations = const <Json>[]]) => <String>{
      for (final Voxel v in Growth(
        pack,
        Recipe(<String, dynamic>{
          'materials': <Json>[
            <String, dynamic>{'role': 'wood', ...material},
          ],
          'parts': <Json>[
            <String, dynamic>{
              'stem': <String, dynamic>{'length': 6, 'radius': 1.4},
            },
          ],
          'decorations': decorations,
        }),
        1,
        0,
      ).model().voxels)
        v.block.split('[').first,
    };
    expect(blocks(<String, dynamic>{}), <String>{ProceduralMaterial.block});
    expect(
      blocks(<String, dynamic>{}, <Json>[
        <String, dynamic>{'chance': 1},
      ]),
      <String>{ProceduralMaterial.block, ProceduralDecoration.block},
    );
    // A rule without a block clears what it covers.
    expect(
      blocks(<String, dynamic>{
        'rules': <Json>[<String, dynamic>{}],
      }),
      isEmpty,
    );
  });
  test('an object grows as far as Iris lets it', () {
    int reach(Json part) {
      final Json doc = <String, dynamic>{
        'materials': <Json>[
          <String, dynamic>{'role': 'wood', 'block': 'minecraft:oak_log'},
        ],
        'parts': <Json>[part],
      };
      final Model model = Growth(pack, Recipe(doc), 1, 0).model();
      return model.voxels.map((Voxel v) => math.max(v.y.abs(), math.max(v.x.abs(), v.z.abs()))).reduce(math.max);
    }

    Json stem(num length) => <String, dynamic>{
      'stem': <String, dynamic>{'length': length, 'radius': .4},
    };
    expect(reach(stem(200)), 199);
    expect(reach(stem(400)), PackLimits.MAX_PROCEDURAL_STEM_LENGTH - 1);
    expect(reach(stem(.1)), 0);
    expect(
      reach(<String, dynamic>{
        'cluster': <String, dynamic>{'count': 4, 'layout': 'RING', 'radius': 60, 'part': stem(1)},
      }),
      closeTo(60, 1),
    );
    expect(
      reach(<String, dynamic>{
        'blob': <String, dynamic>{'radius': 1, 'height': 90, 'depth': 0},
      }),
      closeTo(90, 1),
    );
  });

  test('moves retain extension properties and copy constraints', () {
    final recipe = from('Branching oak');
    final root = recipe.nodes.first;
    final copy = recipe.nodes.firstWhere((p) => p.isCopy);
    expect(() => recipe.remove(copy), throwsStateError);
    final PartPlace onCopy = (parent: copy.key, slot: PartSlot.child, index: null);
    expect(() => recipe.move(root, onCopy), throwsStateError);
    final leaf = recipe.nodes.last;
    leaf.data['futureSetting'] = {'test': 13};
    final String destination = recipe.move(leaf, onCopy).key!;
    final fresh = Recipe(recipe.doc);
    expect(fresh.byKey(destination).data['futureSetting'], {'test': 13});
    expect(fresh.issues, isEmpty);
  });
  test('the last part can go and leaves an empty object', () {
    final Recipe recipe = from('Branching oak');
    recipe.remove(recipe.nodes.first);
    final Recipe empty = Recipe(recipe.doc);
    expect(empty.nodes, isEmpty);
    expect(empty.doc['parts'], isEmpty);
    expect(empty.issues, <String>['Add at least one root part.']);
  });
  test('role rename and graft preserve independent materials', () {
    final recipe = from('Branching oak');
    final other = from('Tall spruce');
    final selected = recipe.nodes.first;
    recipe.graft(selected, other.template(other.nodes.first));
    final combined = Recipe(recipe.doc);
    expect(combined.issues, isEmpty);
    expect(combined.roles, containsAll(['wood', 'wood-2', 'crown', 'crown-2']));
    combined.renameRole('wood', 'bark');
    expect(combined.doc['rootRole'], 'bark');
    expect(combined.nodes.first.data['role'], 'bark');
    expect(other.nodes.first.data['role'], 'wood');
  });
  test('mutation respects locks and keeps ranges and keyframe positions', () {
    final recipe = from('Branching oak');
    final start = recipe.nodes.first.shape;
    final length = Schemas.copy(start['length']);
    final taper = Schemas.copy(start['taper']);
    recipe.vary(schemas, 19, {'length'});
    expect(start['length'], length);
    expect(start['taper'], isNot(taper));
    expect(start['taper'][1].first, taper[1].first);
    expect(
      recipeValue(
        [
          [0, 0],
          [.5, 10],
          [1, 0],
        ],
        .25,
        fallback: 0,
      ),
      5,
    );
    expect(
      recipeValue({'shape': 'power', 'exponent': 2}, .5, fallback: 0),
      .25,
    );
    for (final CurveShape shape in curveShapes) {
      expect(
        recipeValue(
          <String, dynamic>{'shape': shape.id},
          .3,
          fallback: 0,
        ).isFinite,
        isTrue,
      );
    }
  });
  test('an object file has signed coordinates, directional states and no unknown palette entries', () {
    Uint8List model({int index = 0}) => (NbtWriter()
          ..number(4)
          ..number(7)
          ..number(4)
          ..text('Iris V2 IOB;')
          ..short(1)
          ..text('minecraft:oak_log[axis=x]')
          ..number(1)
          ..short(-2)
          ..short(0)
          ..short(1)
          ..short(index)
          ..number(0))
        .take();

    expect(FixedObject.read(model()).model.voxels.single, (x: -2, y: 0, z: 1, block: 'minecraft:oak_log[axis=x]'));
    expect(() => FixedObject.read(model(index: 1)), throwsFormatException);
    expect(() => FixedObject.read(Uint8List(0)), throwsFormatException);
  });
}
