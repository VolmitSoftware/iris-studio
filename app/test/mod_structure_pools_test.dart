import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/mod_structure_pools.dart';
import 'package:test/test.dart';

import 'structure_fixture.dart';

void main() {
  Future<OpenCorners?> corners(List<Json> elements) async {
    final StructureFiles files = StructureFiles(await structureJar(<String, Object>{'worldgen/template_pool/start': poolJson(elements)}));
    return files.openCorners(jigsawJson('test:start'));
  }

  test('a start says how many of its lowest corners lie in a cave', () async {
    expect(await corners(<Json>[elementJson('test:a', more: caveJson(2)), elementJson('test:b', more: caveJson(2))]), (least: 2, most: 2));
    expect(await corners(<Json>[elementJson('test:a', more: caveJson(const <String, dynamic>{'min_inclusive': 1, 'max_inclusive': 3}))]), (least: 1, most: 3));
    expect(await corners(<Json>[elementJson('test:a', more: caveJson(const <int>[2, 4]))]), (least: 2, most: 4));
  });

  test('a start without that, with it for some of its pieces, or with another rule says nothing', () async {
    expect(await corners(<Json>[elementJson('test:a')]), isNull);
    expect(await corners(<Json>[elementJson('test:a', more: caveJson(2)), elementJson('test:b')]), isNull);
    expect(await corners(<Json>[elementJson('test:a', more: caveJson(2, most: 64))]), isNull, reason: 'this one also takes rock');
  });
}
