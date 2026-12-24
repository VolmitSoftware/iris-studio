import 'dart:convert';
import 'dart:io';

import 'package:iris_studio/atlas.dart';
import 'package:iris_studio/bundle_io.dart';
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/resources.dart';
import 'package:iris_studio/schema.dart';
import 'package:iris_studio/setting_options.dart';
import 'package:test/test.dart';

void main() {
  final Schemas schemas = Schemas(repositoryBundle('..', 'iris/editor'));
  final Json exported = jsonDecode(File('../build/iris/schemas.json').readAsStringSync()) as Json;

  /// Every setting that a pack can hold, once per definition.
  final Map<String, Json> settings = <String, Json>{};
  final Set<String> seen = <String>{};
  void walk(String where, Json node) {
    for (final Setting form in schemas.forms(node)) {
      if (form.definition case final String name when !seen.add('$name ${form.label}')) continue;
      final String owner = form.definition ?? where;
      for (final MapEntry<String, dynamic> entry in (form['properties'] as Json? ?? const <String, dynamic>{}).entries) {
        settings['$owner.${entry.key}'] = entry.value as Json;
        walk('$owner.${entry.key}', entry.value as Json);
      }
      if (form['items'] case final Json items) {
        settings['$owner[]'] = items;
        walk('$owner[]', items);
      }
      if (form['additionalProperties'] case final Json value) {
        settings['$owner{}'] = value;
        walk('$owner{}', value);
      }
    }
  }

  for (final String type in schemas.types) {
    walk(type, schemas.root(type));
  }

  test('every type and snippet of Iris is here', () {
    expect(schemas.types.toSet(), (exported['types'] as Json).keys.toSet());
    for (final String type in <String>[...schemas.types, ...schemas.snippets.keys]) {
      expect(schemas.resolve(schemas.root(type))['properties'], isNotEmpty, reason: type);
    }
    expect(schemas.snippets.keys, everyElement(startsWith('snippet/')));
    expect(settings, hasLength(greaterThan(1500)));
  });

  test('a string takes listed values or is marked as free text', () {
    final List<String> guesses = <String>[
      for (final MapEntry<String, Json> entry in settings.entries)
        for (final Setting form in schemas.forms(entry.value))
          if (form['type'] == 'string' && form.options == null && form['x-free-text'] != true && !form.free) entry.key,
    ];
    expect(guesses, isEmpty);
  });

  test('only NBT and the settings of a plugin have keys that nothing lists', () {
    final Set<String> open = <String>{
      for (final MapEntry<String, Json> entry in settings.entries)
        for (final Setting form in schemas.forms(entry.value))
          if (form['additionalProperties'] is Json && form.keyOptions == null && !form.states) entry.key.split('.').last,
    };
    expect(open, <String>{'tileData', 'customNbt', 'settings'});
  });

  test('only NBT takes a value of any type', () {
    expect(<String>{
      for (final MapEntry<String, Json> entry in settings.entries)
        if (schemas.forms(entry.value).any((Setting form) => form.free)) entry.key.split('.').last,
    }, <String>{'tileData{}', 'customNbt{}'});
  });

  test('a new value has the type of its form and only what Iris would not fill in', () {
    for (final MapEntry<String, Json> entry in settings.entries) {
      for (final Setting form in schemas.forms(entry.value)) {
        final Object? value = schemas.initial(form);
        final String kind = Schemas.kind(value);
        expect(kind == form['type'] || form['type'] == 'number' && kind == 'integer', isTrue,
            reason: '${entry.key} ${form.label} $value');
      }
    }
  });

  test('a setting without a value has the form of its default', () {
    final Json length = schemas.at('procedural', Creation(Foundation.overworld).tree(), <dynamic>[
      'parts',
      0,
      'stem',
      'length',
    ]);
    expect(schemas.forms(length).map((Setting form) => form.label), <String>[
      'Constant',
      'Range',
      'Keyframes',
      'Min and max',
      'Param',
      'Curve',
    ]);
    expect(
      schemas.resolve(length, <dynamic>[
        <num>[0, 1],
        <num>[1, 0],
      ]).label,
      'Keyframes',
    );
    final Json layer = schemas.at('biomes', null, <dynamic>['layers', 0]);
    expect(schemas.resolve(layer)['type'], 'object');
    expect(schemas.resolve(layer, 'snippet/biome-palette/soft').snippet, isTrue);
  });

  test('a block has its states, and their values come from Minecraft', () {
    final Setting block = schemas.resolve(schemas.root('blocks'));
    final Json properties = block['properties'] as Json;
    expect(schemas.resolve(properties['data'] as Json).states, isTrue);
    for (final String id in <String>['minecraft:oak_stairs', 'oak_stairs', 'minecraft:oak_stairs[half=top]']) {
      expect(schemas.values.states(id).keys, containsAll(<String>['facing', 'shape', 'half', 'waterlogged']));
    }
    expect(schemas.values.states('minecraft:none'), isEmpty);
  });

  test('each form of a number is told apart', () {
    const List<dynamic> at = <dynamic>['parts', 0, 'stem', 'length'];
    final Map<String, Object> forms = <String, Object>{
      'Constant': 3,
      'Range': <Object>[1, <String, dynamic>{'param': 'size'}],
      'Keyframes': <Object>[<num>[0, 1], <num>[1, 2]],
      'Min and max': <String, dynamic>{'min': 1, 'max': 2},
      'Param': <String, dynamic>{'param': 'size', 'times': .5, 'plus': 1},
      'Curve': <String, dynamic>{'shape': 'sine', 'from': 1},
    };
    final Json node = schemas.at('procedural', null, at);
    forms.forEach((String name, Object value) => expect(schemas.resolve(node, value)['x-label'], name, reason: name));
    expect(schemas.resolve(node, const <String, dynamic>{'min': 1})['x-label'], 'Min and max');
  });

  test('a reference can be a file or its contents', () {
    final Json region = schemas.at('dimensions', null, <dynamic>['regions', 0]);
    expect(schemas.forms(region).first.resource, 'regions');
    final Json layer = schemas.at('biomes', null, <dynamic>['layers', 0]);
    final List<Setting> forms = schemas.forms(layer);
    expect(forms.map((Setting form) => form['type']), <String>['object', 'string']);
    expect(forms.last.resource, 'snippet/biome-palette');
    expect(forms.last.snippet, isTrue);
  });

  test('traces nested, weighted and snippet dependencies and rewrites renames atomically', () {
    final input =
        (Creation(Foundation.blank)
              ..key = 'land'
              ..name = 'Land')
            .build();
    final region = input.read('regions/starter.json')
      ..['landBiomes'] = [
        {'biome': 'starter', 'weight': 2},
      ];
    final biome = input.read('biomes/starter.json')
      ..['layers'] = ['snippet/biome-palette/clay'];
    final pack = input
        .write('regions/starter.json', region)
        .write('biomes/starter.json', biome)
        .write('snippet/biome-palette/clay.json', {
          'palette': [
            {'block': 'clay'},
          ],
        });
    final inspect = PackInspector(schemas);
    final index = inspect.index(pack);
    expect(index.errors, isEmpty);
    expect(
      index.dependencies(pack.dimension),
      contains('snippet/biome-palette/clay.json'),
    );
    final renamed = index.rename('biomes/starter.json', 'biomes/new/sub.json');
    final updated = renamed.read('regions/starter.json');
    expect(updated['landBiomes'][0], {'biome': 'new/sub', 'weight': 2});
    expect(updated['seaBiomes'], ['new/sub']);
    expect(region['seaBiomes'], ['starter']);
    expect(inspect.index(renamed).errors, isEmpty);
    expect(
      inspect
          .index(renamed.remove('snippet/biome-palette/clay.json'))
          .errors
          .single,
      contains('clay.json'),
    );
  });
}
