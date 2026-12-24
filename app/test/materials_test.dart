import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/bundle_io.dart';
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/materials.dart';
import 'package:iris_studio/noise.dart';
import 'package:iris_studio/preview.dart' show Voxel;
import 'package:test/test.dart';

void main() {
  final pack =
      (Creation(Foundation.overworld)
            ..key = 'layers'
            ..name = 'Layers')
          .build();
  test('all material presets produce independent textured layer stacks', () {
    for (final name in materialPresets.keys) {
      final layers = materialLayers(name);
      final first = PaletteSample(pack, layers, 33);
      expect(first.unresolved, isEmpty);
      expect(first.counts.length, greaterThan(1));
      expect(first.model.voxels, PaletteSample(pack, layers, 33).model.voxels);
      layers.first['palette'].clear();
      expect(materialLayers(name).first['palette'], isNotEmpty);
    }
  });
  test(
    'snippets and block references preserve states and use layer weights',
    () {
      final input = pack
          .write('blocks/wood.json', {
            'block': 'minecraft:oak_log',
            'data': {'axis': 'x'},
          })
          .write('snippet/biome-palette/litter.json', {
            'palette': [
              {'block': 'wood', 'weight': 9},
              {'block': 'minecraft:dirt'},
            ],
          });
      final sample = PaletteSample(input, [
        'snippet/biome-palette/litter',
      ], 301);
      expect(sample.counts['minecraft:oak_log[axis=x]'], greaterThan(245));
      expect(sample.counts['minecraft:dirt'], greaterThan(0));
      expect(sample.unresolved, isEmpty);
    },
  );

  group('the noise of a layer', () {
    final NoiseAtlas noise = NoiseAtlas(repositoryBundle('..', 'iris/noise'));
    Json layer(String style, double zoom, {int min = 1, int max = 1, int? seed}) => <String, dynamic>{
          'minHeight': min,
          'maxHeight': max,
          'zoom': zoom,
          'style': <String, dynamic>{'style': style, 'seed': ?seed},
          'palette': <Json>[<String, dynamic>{'block': 'stone'}, <String, dynamic>{'block': 'dirt'}],
        };

    /// How many neighbours differ at a depth.
    int edges(PaletteSample sample, [int depth = 0]) {
      final Map<(int, int), String> top = <(int, int), String>{
        for (final Voxel v in sample.model.voxels)
          if (v.y == -depth) (v.x, v.z): v.block,
      };
      return top.entries.where((MapEntry<(int, int), String> cell) {
        final String? next = top[(cell.key.$1 + 1, cell.key.$2)];
        return next != null && next != cell.value;
      }).length;
    }

    PaletteSample draw(Json layer, {int seed = 3, String channel = 'layers'}) =>
        PaletteSample(pack, <Json>[layer], seed, noise: noise, channel: channel);

    test('patches follow the style and its zoom, STATIC rolls every block', () {
      int total(String style, double zoom) => <int>[for (int seed = 0; seed < 12; seed++) edges(draw(layer(style, zoom), seed: seed))].reduce((int a, int b) => a + b);
      expect(total('STATIC', 5), greaterThan(12 * 110));
      final int close = total('SIMPLEX', .3), wide = total('SIMPLEX', 1);
      expect(close, inInclusiveRange(200, 12 * 100));
      expect(wide, inInclusiveRange(12, close ~/ 3));
      expect(total('SIMPLEX', 5), lessThan(wide), reason: 'Iris divides by the zoom twice');
    });

    test('every depth has a pattern of its own, a seeded style only moves', () {
      Set<(int, int)> stone(PaletteSample sample, int depth) => <(int, int)>{
            for (final Voxel v in sample.model.voxels)
              if (v.y == -depth && v.block.endsWith('stone')) (v.x, v.z),
          };
      final PaletteSample seeded = draw(layer('CELLULAR', 5, min: 2, max: 2, seed: 9));
      final Set<(int, int)> top = stone(seeded, 0);
      for (final (int x, int z) in stone(seeded, 1)) {
        if (x < 21 && z > 0) expect(top, contains((x + 1, z - 1)));
      }
      final PaletteSample own = draw(layer('SIMPLEX', .4, min: 2, max: 2));
      expect(stone(own, 0).difference(stone(own, 1)), isNotEmpty);
    });

    test('the thickness runs smoothly and as wide as the zoom', () {
      List<int> thick(double zoom) {
        final PaletteSample sample = draw(layer('STATIC', zoom, max: 12));
        return <int>[
          for (int x = 0; x < 22; x++) sample.model.voxels.where((Voxel v) => v.x == x && v.z == 5).length,
        ];
      }

      int range(List<int> of) => (<int>[...of]..sort()).last - (<int>[...of]..sort()).first;
      expect(range(thick(20)), lessThan(3));
      expect(range(thick(.05)), greaterThan(4));
    });

    test('rock and fluid are the same in a whole column and ignore the zoom', () {
      final Json rock = layer('STATIC', 5, min: 4, max: 4);
      final PaletteSample sample = draw(rock, channel: 'rockPalette');
      final Map<(int, int), Set<String>> columns = <(int, int), Set<String>>{};
      for (final Voxel v in sample.model.voxels) {
        (columns[(v.x, v.z)] ??= <String>{}).add(v.block);
      }
      expect(columns.values.every((Set<String> blocks) => blocks.length == 1), isTrue);
      expect(columns.values.map((Set<String> blocks) => blocks.first).toSet(), hasLength(2));
      expect(draw(layer('SIMPLEX', 1), channel: 'rockPalette').model.voxels, draw(layer('SIMPLEX', 9), channel: 'rockPalette').model.voxels);
    });
  });
}
