import 'dart:typed_data';

import 'package:iris_studio/assembly_templates.dart';
import 'package:iris_studio/bundle_io.dart';
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/layout_objects.dart';
import 'package:iris_studio/object_doors.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/recipes.dart';
import 'package:iris_studio/resources.dart';
import 'package:iris_studio/schema.dart';
import 'package:iris_studio/setting_options.dart' show Setting;
import 'package:iris_studio/structure_replay.dart';
import 'package:iris_studio/templates.dart';
import 'package:test/test.dart';

typedef Doc = Map<String, dynamic>;

void main() {
  final Schemas schemas = Schemas(repositoryBundle('..', 'iris/editor'));
  final AssemblyTemplates assemblies = AssemblyTemplates(repositoryBundle('..', 'assemblies'));
  final PackInspector inspector = PackInspector(schemas);
  final Pack start = (Creation(Foundation.overworld)
        ..name = 'Hills'
        ..key = 'hills')
      .build();
  final ResourceIndex before = inspector.index(start);

  Pack placed(String name) {
    Pack pack = start;
    layoutTemplate(name, 'mine/first', assemblies).forEach((String path, Object file) => pack = pack.write(path, file));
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
    expect(assemblies.names, unorderedEquals(layoutTemplates.keys.where((String name) => layoutTemplates[name] == 'assembly')));
  });

  for (final MapEntry<String, String> template in layoutTemplates.entries) {
    final bool joined = template.value == 'assembly';
    test('the ${template.key} is a ${template.value} with everything it places', () {
      final Map<String, Object> files = layoutTemplate(template.key, 'mine/first', assemblies);
      final Doc layout = (files.values.first as Doc)['layout'] as Doc;
      expect(files.keys.first, 'structures/mine/first.json');
      expect(files.keys.skip(1), everyElement(matches(joined ? r'^(objects|doors)/mine/first/\w+\.' : '^procedural/mine/first/')));
      expect(layout.keys, contains(template.value));

      final Pack pack = placed(template.key);
      final ResourceIndex index = inspector.index(pack);
      expect(index.exportErrors.difference(before.exportErrors), isEmpty);
      expect(index.unrecognized, isEmpty);
      expect(index.detached.where((String path) => path.contains('mine/first')), isEmpty);
      for (final MapEntry<String, Object> file in files.entries.skip(1)) {
        if (joined) break;
        final Recipe recipe = Recipe(file.value as Doc);
        expect(recipe.issues, isEmpty, reason: file.key);
        expect(Growth(pack, recipe, 7, 0).model().voxels, isNotEmpty, reason: file.key);
      }
      expect(LayoutObjects(pack).keys(layout), template.value == 'dungeon' ? isEmpty : isNotEmpty);
    });
  }

  for (final String name in assemblies.names) {
    test('the pieces of the $name join at their doors, also from its template ZIP', () {
      final Pack pack = placed(name);
      final Iterable<String> objects = pack.files.keys.where((String file) => file.startsWith('objects/mine/first/'));
      for (final String object in objects) {
        final List<ObjectDoor> doors = <ObjectDoor>[
          for (final ListedDoor listed in listedDoors(pack, pack.read(partnerOf(object)!)['doors'])) listed.door,
        ];
        expect(doors, isNotEmpty, reason: object);
        expect(doorProblems(doors, sizeOf(pack, object)!), isEmpty, reason: object);
      }
      List<String> pieces(Pack of, String structure) => <String>[
        for (final StructureStep step in LayoutObjects(of).sketch(of.read(structure)['layout'] as Doc, 3).steps) step.key.split('/').last,
      ];
      final List<String> joined = pieces(pack, 'structures/mine/first.json');
      expect(joined.length, greaterThan(5));

      final StudioTemplate saved = StudioTemplate.capture(inspector.index(pack), 'structures/mine/first.json', name, schemas);
      final StudioTemplate opened = StudioTemplate.open(saved.archive, schemas);
      final Pack other = opened.instantiate(start, name, const <String, String>{});
      final String copy = other.files.keys.singleWhere((String file) => file.startsWith('structures/') && !start.files.containsKey(file));
      expect(pieces(other, copy), joined);
      expect(other.files.length - start.files.length, 1 + 2 * objects.length);
      final Pack twice = opened.instantiate(other, name, const <String, String>{});
      final ResourceIndex index = inspector.index(twice);
      expect(index.exportErrors.difference(before.exportErrors), isEmpty);
      expect(twice.files.keys.where((String file) => file.startsWith('doors/')), hasLength(2 * objects.length));
      for (final MapEntry<String, Uint8List> file in twice.files.entries) {
        if (file.key.startsWith('doors/')) expect(twice.files, contains(partnerOf(file.key)), reason: file.key);
      }
    });
  }
}
