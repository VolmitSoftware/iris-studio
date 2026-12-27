import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/iris_options.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/preview.dart';
import 'package:iris_studio/recipes.dart';
import 'package:test/test.dart';

final Pack _pack = (Creation(Foundation.overworld)
      ..key = 'hands'
      ..name = 'Hands')
    .build();

List<Voxel> _drawn(Json doc, [int variant = 0]) {
  final Recipe recipe = Recipe(doc);
  expect(recipe.issues, isEmpty);
  return Growth(_pack, recipe, 1, variant).model().voxels;
}

void main() {
  test('every pose has a picture that shows the settings of the hand', () {
    for (final String pose in IrisEnums.HandPose) {
      final List<int> sizes = <int>[
        for (final int fingers in <int>[1, 5]) _drawn(handInPose(<String, dynamic>{'fingers': fingers, 'size': <int>[60, 90], 'fingerRole': 'wood'}, pose)).length,
      ];
      expect(sizes.first, greaterThan(150), reason: pose);
      expect(sizes.last, greaterThan(sizes.first), reason: pose);
    }
  });

  test('a picture of a pose follows the params of the recipe', () {
    int blocks(num thick) => _drawn(
      handInPose(
        <String, dynamic>{
          'thickness': <String, dynamic>{'param': 'thick'},
        },
        'OPEN',
        params: <dynamic>[
          <String, dynamic>{'name': 'thick', 'value': thick},
        ],
      ),
    ).length;
    expect(blocks(1.6), greaterThan(blocks(.8) * 1.5));
  });

  test('the cupped hand holds water that falls to the ground', () {
    final Json doc = recipeTemplate('Cupped hand');
    for (int variant = 0; variant < 6; variant++) {
      final List<Voxel> blocks = _drawn(doc, variant);
      expect(blocks.where((Voxel block) => block.block == 'minecraft:water').length, greaterThan(10), reason: 'variant $variant');
      final Iterable<Voxel> fall = blocks.where((Voxel block) => block.block == 'minecraft:water[level=8]');
      expect(fall.map((Voxel block) => block.y).reduce((int one, int other) => one < other ? one : other), lessThanOrEqualTo(1), reason: 'variant $variant');
    }
  });

  test('a great hand between two wide hills is drawn whole', () {
    Json hill(int away) => <String, dynamic>{
      'role': 'soil',
      'offset': <String, dynamic>{'x': away, 'y': -20},
      'field': <String, dynamic>{'radius': 30, 'height': 60},
    };
    final Growth growth = Growth(
      _pack,
      Recipe(<String, dynamic>{
        'materials': <dynamic>[
          <String, dynamic>{'role': 'soil', 'block': 'minecraft:dirt'},
          <String, dynamic>{'role': 'rock', 'block': 'minecraft:stone'},
        ],
        'parts': <dynamic>[
          for (final int away in <int>[-60, 0, 60]) hill(away),
          <String, dynamic>{
            'role': 'rock',
            'offset': <String, dynamic>{'y': 20},
            'hand': <String, dynamic>{'pose': 'CREATING', 'size': 60, 'broken': 0, 'missing': 0},
          },
        ],
      }),
      1,
      0,
    );
    expect(growth.model().voxels.where((Voxel block) => block.block == 'minecraft:stone').length, greaterThan(40000));
    expect(growth.clipped, isFalse);
  });

  test('the almost touching hands leave a gap between them', () {
    for (int variant = 0; variant < 6; variant++) {
      final Set<(int, int, int)> left = <(int, int, int)>{
        for (final Voxel block in _drawn(recipeTemplate('Almost touching hands'), variant))
          if (!block.block.contains('grass') && !block.block.contains('roots')) (block.x, block.y, block.z),
      };
      int masses = 0;
      while (left.isNotEmpty) {
        final List<(int, int, int)> open = <(int, int, int)>[left.first];
        left.remove(open.first);
        while (open.isNotEmpty) {
          final (int x, int y, int z) = open.removeLast();
          for (int near = 0; near < 27; near++) {
            final (int, int, int) next = (x + near % 3 - 1, y + near ~/ 3 % 3 - 1, z + near ~/ 9 - 1);
            if (left.remove(next)) open.add(next);
          }
        }
        masses++;
      }
      expect(masses, 2, reason: 'variant $variant');
    }
  });
}
