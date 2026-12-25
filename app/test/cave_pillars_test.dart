import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/cave_pillars.dart';
import 'package:iris_studio/iris_engine.dart';
import 'package:iris_studio/pixels.dart';
import 'package:test/test.dart';

void main() {
  Json form(String shape) => <String, dynamic>{'shape': shape, 'thickness': 8, 'roughness': 0};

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
