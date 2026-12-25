import 'package:iris_studio/iris_values.dart' show IrisObjectTranslate;
import 'package:test/test.dart';

import 'object_fixture.dart';

void main() {
  test('the proposed placement is the one saved, without temporary focus or byte copies', () {
    final pack = create();
    final edit = rule(pack, separation: 24, density: 5, shift: -6);
    expect(edit.index, 0);
    expect(edit.preview.read(pack.dimension)['focusRegion'], 'starter');
    expect(edit.preview.files[region], same(edit.draft.files[region]));
    expect(edit.draft.files[pack.dimension], same(pack.files[pack.dimension]));
    expect(edit.draft.files['objects/test.iob'], same(model));
    expect(pack.read(region).containsKey('objects'), isFalse);
    expect(edit.draft.read(region)['objects'].single, {
      'place': ['test'],
      'chance': 1,
      'mode': 'CENTER_HEIGHT',
      'translate': {'y': -6},
      'separation': 24,
    });
    final more = rule(edit.draft, mode: 'CEILING_HANG', shift: 0);
    expect(more.index, 1);
    expect(more.draft.read(region)['objects'].last, {
      'place': ['test'],
      'chance': 1,
      'density': 1,
      'mode': 'CEILING_HANG',
      'carvingSupport': 'CARVING_ONLY',
      'caveAnchorMode': 'CEILING',
    });
  });

  test('a cave placement writes its support, anchor and headroom', () {
    final placed = rule(create(), shift: 0, inCave: true, caveAnchor: 'CENTER', headroomMin: 6);
    expect(placed.draft.read(region)['objects'].single, {
      'place': ['test'],
      'chance': 1,
      'density': 1,
      'mode': 'CENTER_HEIGHT',
      'carvingSupport': 'CARVING_ONLY',
      'caveAnchorMode': 'CENTER',
      'headroom': {'min': 6},
    });
    expect(() => rule(create(), inCave: true, headroomMin: 9, headroomMax: 4), throwsFormatException);
    expect(rule(create(), headroomMin: 6).draft.read(region)['objects'].single, isNot(contains('headroom')));
  });

  test('a placement writes how it is mirrored', () {
    expect(rule(create(), mirror: 'RANDOM').draft.read(region)['objects'].single['mirror'], 'RANDOM');
    expect(rule(create()).draft.read(region)['objects'].single, isNot(contains('mirror')));
  });

  test(
    'invalid values and incompatible linked targets never change the source',
    () {
      final pack = create();
      for (final build in [
        () => rule(pack, chance: double.nan),
        () => rule(pack, chance: 1.1),
        () => rule(pack, shift: IrisObjectTranslate.yRange.max.toInt() + 1),
        () => rule(pack, density: 0),
        () => rule(pack, separation: -1),
        () => rule(pack, separation: 129),
        () => rule(pack, key: 'gone'),
        () => rule(pack, key: 'test#1'),
        () => rule(
          pack.write('procedural/tree.json', {'variants': 2}),
          key: 'procedural/tree#2',
        ),
        () => rule(pack, afloat: true, underwater: true),
        () => rule(pack.write(region, {'objects': 'snippet/objects/forest'})),
      ]) {
        expect(build, throwsFormatException);
      }
      expect(pack.read(region).containsKey('objects'), isFalse);
    },
  );
}
