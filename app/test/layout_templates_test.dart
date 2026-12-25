import 'package:iris_studio/bundle_io.dart';
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/jigsaw.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/recipes.dart';
import 'package:iris_studio/resources.dart';
import 'package:iris_studio/schema.dart';
import 'package:iris_studio/setting_options.dart' show Setting;
import 'package:test/test.dart';

typedef Doc = Map<String, dynamic>;

void main() {
  final Schemas schemas = Schemas(repositoryBundle('..', 'iris/editor'));
  final PackInspector inspector = PackInspector(schemas);
  final Pack start = (Creation(Foundation.overworld)
        ..name = 'Hills'
        ..key = 'hills')
      .build();
  final ResourceIndex before = inspector.index(start);

  Pack placed(String name) {
    Pack pack = start;
    layoutTemplate(name, 'mine/first').forEach((String path, Doc doc) => pack = pack.write(path, doc));
    return pack.write(pack.dimension, <String, dynamic>{
      ...pack.read(pack.dimension),
      'structures': <Doc>[<String, dynamic>{'structures': <String>['mine/first']}],
    });
  }

  test('there is a template for every kind of layout', () {
    final Setting layout = schemas.resolve(schemas.at('structures', null, <dynamic>['layout']));
    final Iterable<String> kinds = (layout['properties'] as Doc).entries
        .where((MapEntry<String, dynamic> setting) => switch (schemas.forms(setting.value as Doc)) {
          <Setting>[final Setting only] => only['type'] == 'object',
          _ => false,
        })
        .map((MapEntry<String, dynamic> setting) => setting.key);
    expect(layoutTemplates.values.toSet(), kinds.toSet());
  });

  for (final MapEntry<String, String> template in layoutTemplates.entries) {
    test('the ${template.key} is a ${template.value} with everything it places', () {
      final Map<String, Doc> files = layoutTemplate(template.key, 'mine/first');
      expect(files.keys.first, 'structures/mine/first.json');
      expect(files.keys.skip(1), everyElement(startsWith('procedural/mine/first/')));
      expect((files.values.first['layout'] as Doc).keys, contains(template.value));

      final Pack pack = placed(template.key);
      final ResourceIndex index = inspector.index(pack);
      expect(index.exportErrors.difference(before.exportErrors), isEmpty);
      expect(index.unrecognized, isEmpty);
      expect(index.detached.where((String path) => path.contains('mine/first')), isEmpty);
      for (final MapEntry<String, Doc> file in files.entries.skip(1)) {
        final Recipe recipe = Recipe(file.value);
        expect(recipe.issues, isEmpty, reason: file.key);
        expect(Growth(pack, recipe, 7, 0).model().voxels, isNotEmpty, reason: file.key);
      }
      expect(JigGraph(pack).layoutObjects(files.values.first['layout'] as Doc), template.value == 'dungeon' ? isEmpty : isNotEmpty);
    });
  }
}
