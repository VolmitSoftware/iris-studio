import 'dart:typed_data';

import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/cave_pillars.dart';
import 'package:iris_studio/caves.dart';
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/iris_engine.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/pixels.dart';
import 'package:test/test.dart';

const int _pillar = 2;

void main() {
  final Pack pack = (Creation(Foundation.blank)
        ..key = 'hills'
        ..name = 'Hills')
      .build();
  final Json dimension = pack.read(pack.dimension);

  Json hall(Json pillars, {num height = 30}) => <String, dynamic>{
    'depth': <String, dynamic>{'min': -60, 'max': 60},
    'biome': 'ice',
    'cavern': <String, dynamic>{'size': 200, 'height': height, 'coverage': 1, 'roughness': 0, 'pillars': pillars},
  };
  CaveVolume draw(Json pillars, {num height = 30, int seed = 7}) =>
      caveSketch(hall(pillars, height: height), dimension, const CavePosition(null), seed);
  Json form(String shape, [Json more = const <String, dynamic>{}]) =>
      <String, dynamic>{'shape': shape, 'thickness': 8, 'roughness': 0, ...more};

  test('every shape stands in the sketch with an outline of its own', () {
    final Set<String> outlines = <String>{};
    for (final CavePillarShape shape in CavePillarShape.values) {
      final CaveVolume cave = draw(<String, dynamic>{
        'spacing': 22,
        'forms': <Json>[form(shape.name)],
      });
      expect(cave.counts[_pillar], greaterThan(200), reason: shape.name);
      outlines.add(cave.cells.join());
    }
    expect(outlines, hasLength(CavePillarShape.values.length));
  });

  test('forms leave flare, vertical and style without effect', () {
    final Json forms = <String, dynamic>{'forms': <Json>[form('COLUMN')]};
    final Uint8List plain = draw(forms).cells;
    expect(draw(<String, dynamic>{...forms, 'flare': 9, 'vertical': 12, 'style': <String, dynamic>{'style': 'SIMPLEX'}}).cells, plain);
  });

  test('chance clears places and room heights choose the form', () {
    Json forms(Json more, [Json top = const <String, dynamic>{}]) =>
        <String, dynamic>{'spacing': 14, ...top, 'forms': <Json>[form('COLUMN', more)]};
    final int all = draw(forms(const <String, dynamic>{})).counts[_pillar];
    expect(draw(forms(const <String, dynamic>{}, <String, dynamic>{'chance': .4})).counts[_pillar], inExclusiveRange(0, all));
    expect(draw(forms(const <String, dynamic>{}, <String, dynamic>{'chance': 0})).counts[_pillar], 0);
    expect(draw(forms(<String, dynamic>{'minHeight': 100})).counts[_pillar], 0);
    expect(draw(forms(<String, dynamic>{'maxHeight': 10})).counts[_pillar], 0);
  });

  test('weights share the places between the forms', () {
    int blades(int weight) => draw(<String, dynamic>{
      'spacing': 9,
      'forms': <Json>[
        form('COLUMN', <String, dynamic>{'thickness': 2}),
        form('COLUMN', <String, dynamic>{'thickness': 6, 'weight': weight}),
      ],
    }).counts[_pillar];
    expect(blades(20), greaterThan(blades(1)));
  });

  test('a biome of its own paints a pillar, its faces and a ring of floor', () {
    Json painted(int ring, {String biome = 'masonry'}) => <String, dynamic>{
      'spacing': 30, 'biome': biome, 'ring': ring, 'forms': <Json>[form('COLUMN')],
    };
    int skinned(CaveVolume cave, CaveCell cell) => <int>[
      for (int i = 0; i < CaveVolume.total; i++)
        if (cave.cells[i] == cell.index && cave.biomes[cave.labels[i]] == 'masonry') i,
    ].length;
    final CaveVolume bare = draw(painted(0)), wide = draw(painted(6)), plain = draw(painted(6, biome: ''));
    expect(skinned(wide, CaveCell.pillar), wide.counts[_pillar]);
    expect(skinned(bare, CaveCell.open), isPositive);
    expect(skinned(wide, CaveCell.open), greaterThan(skinned(bare, CaveCell.open)));
    expect(skinned(plain, CaveCell.open), 0);
    expect(wide.cells, plain.cells);
  });

  test('neighbouring samples show the same pillars', () {
    final Json pillars = <String, dynamic>{'spacing': 16, 'forms': <Json>[form('BLADE'), form('CLUSTER')]};
    final CaveVolume here = draw(pillars);
    final CaveVolume beside = caveSketch(hall(pillars), dimension, const CavePosition(null, x: 32), 7);
    for (int y = 0; y < 64; y++) {
      for (int z = 0; z < 64; z++) {
        for (int x = 32; x < 64; x++) {
          expect(beside.cells[CaveVolume.index(x - 32, y, z)], here.cells[CaveVolume.index(x, y, z)]);
        }
      }
    }
  });

  test('a form has a small picture that follows its settings', () {
    final Set<String> pictures = <String>{};
    for (final CavePillarShape shape in CavePillarShape.values) {
      final Pixels picture = pillarPicture(form(shape.name), null, size: 40);
      expect((picture.width, picture.height), (40, 40));
      pictures.add(picture.rgba.join(','));
    }
    expect(pictures, hasLength(CavePillarShape.values.length));
    final Pixels thin = pillarPicture(<String, dynamic>{'shape': 'COLUMN'}, 2, size: 40);
    expect(pillarPicture(<String, dynamic>{'shape': 'COLUMN'}, 12, size: 40).rgba, isNot(thin.rgba));
    expect(identical(pillarPicture(<String, dynamic>{'shape': 'COLUMN'}, 2, size: 40), thin), isTrue);
  });
}
