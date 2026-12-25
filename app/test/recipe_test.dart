import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:iris_studio/atlas.dart';
import 'package:iris_studio/bundle_io.dart';
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/iob.dart';
import 'package:iris_studio/iris_data.dart';
import 'package:iris_studio/iris_options.dart';
import 'package:iris_studio/iris_values.dart';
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
    expect(() => recipe.move(root, copy), throwsStateError);
    expect(() => recipe.remove(root), throwsStateError);
    final leaf = recipe.nodes.last;
    leaf.data['futureSetting'] = {'test': 13};
    final destination = recipe.move(leaf, copy);
    final fresh = Recipe(recipe.doc);
    expect(fresh.byKey(destination).data['futureSetting'], {'test': 13});
    expect(fresh.issues, isEmpty);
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
  test(
    'IOB signed coordinates, directional states, legacy and missing palettes',
    () {
      Uint8List model(bool v2, {int index = 0}) {
        final out = BytesBuilder();
        void integer(int n) =>
            out.add((ByteData(4)..setInt32(0, n)).buffer.asUint8List());
        void short(int n) =>
            out.add((ByteData(2)..setInt16(0, n)).buffer.asUint8List());
        void text(String s) {
          short(s.length);
          out.add(utf8.encode(s));
        }

        const block = 'minecraft:oak_log[axis=x]';
        integer(4);
        integer(7);
        integer(4);
        if (v2) {
          text('Iris V2 IOB;');
          short(1);
          text(block);
        }
        integer(1);
        short(-2);
        short(0);
        short(1);
        if (v2) {
          short(index);
          integer(0);
        } else {
          text(block);
        }
        return out.takeBytes();
      }

      for (final file in [model(false), model(true)]) {
        final item = FixedObject.read(file);
        expect(item.model.voxels.single, (
          x: -2,
          y: 0,
          z: 1,
          block: 'minecraft:oak_log[axis=x]',
        ));
      }
      expect(
        () => FixedObject.read(model(true, index: 1)),
        throwsFormatException,
      );
      expect(() => FixedObject.read(Uint8List(0)), throwsFormatException);
    },
  );
}
