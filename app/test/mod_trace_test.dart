import 'dart:convert';
import 'dart:typed_data';

import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/bundle_io.dart';
import 'package:iris_studio/mod_trace.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/schema.dart';
import 'package:iris_studio/setting_options.dart';
import 'package:test/test.dart';

/// The folders whose files a mod can take along.
const Set<String> _folders = <String>{'biomes', 'blocks', 'entities', 'loot', 'objects', 'spawners', 'structures'};

/// By folder, the settings that name its files.
Map<String, Set<String>> _named() {
  final Schemas schemas = Schemas(repositoryBundle('..', 'iris/editor'));
  final Map<String, Set<String>> found = <String, Set<String>>{};
  void walk(Object? node, String owner, String field) {
    if (node is List) {
      for (final Object? each in node) {
        walk(each, owner, field);
      }
    } else if (node is Json) {
      final String? folder = Setting(node).resource;
      if (_folders.contains(folder) && field.isNotEmpty && !owner.contains('mod')) (found[folder!] ??= <String>{}).add(field);
      node.forEach((String key, Object? each) {
        if (key == 'properties' && each is Json) {
          each.forEach((String setting, Object? schema) => walk(schema, owner, setting));
        } else {
          walk(each, owner, const <String>{'items', 'anyOf'}.contains(key) ? field : '');
        }
      });
    }
  }

  schemas.definitions.forEach((String owner, Object? schema) => walk(schema, owner, ''));
  for (final String type in schemas.types) {
    walk(schemas.root(type), type, '');
  }
  return found;
}

Pack _pack(Map<String, Json> files) =>
    Pack('home', <String, Uint8List>{for (final MapEntry<String, Json> each in files.entries) each.key: encodeDocument(each.value)});

Json? _read(Pack pack, String file) => pack.files.containsKey(file) ? jsonDecode(utf8.decode(pack.files[file]!)) as Json : null;

void main() {
  test('every setting that names a file is known', () {
    final Map<String, Set<String>> named = _named();
    // The table of an object is told by the list around it.
    expect(named['loot']!.remove('name'), isTrue);
    expect(referenceFields, named);
  });

  test('files that go take their names along, and owners stay that can do without', () {
    final Pack pack = _pack(<String, Json>{
      'dimensions/home.json': <String, dynamic>{
        'name': 'Home', 'focus': 'tins', 'staticObjects': <Json>[<String, dynamic>{'object': 'tins', 'x': 1}],
      },
      'biomes/hills.json': <String, dynamic>{
        'name': 'tins', 'carvingBiome': 'cave',
        'objects': <Json>[
          <String, dynamic>{'place': <String>['rock'], 'loot': <Json>[<String, dynamic>{'name': 'tins'}, <String, dynamic>{'name': 'food'}]},
          <String, dynamic>{'place': <String>['well'], 'loot': <Json>[<String, dynamic>{'name': 'tins'}]},
        ],
      },
      'loot/tins.json': <String, dynamic>{'loot': <Json>[<String, dynamic>{'type': 'tin:ingot'}]},
      'loot/food.json': <String, dynamic>{'loot': <Json>[<String, dynamic>{'type': 'minecraft:bread'}]},
      'structures/hut.json': <String, dynamic>{'pieces': <String>['a'], 'loot': <String>['tins']},
      'structures/barn.json': <String, dynamic>{'pieces': <String>['a'], 'loot': <String>['tins', 'food']},
    });
    final Pack next = ModStrip((String id) => id.startsWith('tin:')).from(pack, 'tin');
    expect(next.files.keys, isNot(contains('loot/tins.json')));
    expect(_read(next, 'structures/hut.json'), <String, dynamic>{'pieces': <String>['a']});
    expect(_read(next, 'structures/barn.json'), <String, dynamic>{'pieces': <String>['a'], 'loot': <String>['food']});
    expect(_read(next, 'biomes/hills.json'), <String, dynamic>{
      'name': 'tins', 'carvingBiome': 'cave',
      'objects': <Json>[
        <String, dynamic>{'place': <String>['rock'], 'loot': <Json>[<String, dynamic>{'name': 'food'}]},
        <String, dynamic>{'place': <String>['well']},
      ],
    });
    expect(next.files['dimensions/home.json'], pack.files['dimensions/home.json']);
  });

  test('biomes that stand for different biomes afterwards do not share a custom one', () {
    Json biome(String derivative, String? vanilla, Object custom) => <String, dynamic>{
      'derivative': derivative, 'vanillaDerivative': ?vanilla, 'customDerivitives': <Object>[custom],
    };
    const Json copse = <String, dynamic>{'id': 'copse', 'grassColor': '#77A620'};
    final Pack pack = _pack(<String, Json>{
      'dimensions/home.json': <String, dynamic>{'name': 'Home'},
      'snippet/custom-biome/copse.json': copse,
      'biomes/forest.json': biome('minecraft:forest', null, copse),
      'biomes/thicket.json': biome('tin:hills', 'minecraft:forest', copse),
      'biomes/meadow.json': biome('tin:hills', 'minecraft:plains', 'snippet/custom-biome/copse'),
      'biomes/meadow-flat.json': biome('tin:hills', 'minecraft:plains', copse),
      'biomes/dunes.json': biome('minecraft:desert', null, <String, dynamic>{'id': 'copse_2'}),
    });
    final Pack next = ModStrip((String id) => id.startsWith('tin:')).from(pack, 'tin');
    Object? custom(String name) => (_read(next, 'biomes/$name.json')!['customDerivitives'] as List<dynamic>).single;
    expect(next.files['biomes/forest.json'], pack.files['biomes/forest.json']);
    expect(next.files['biomes/dunes.json'], pack.files['biomes/dunes.json']);
    expect(custom('thicket'), copse);
    expect(custom('meadow'), <String, dynamic>{...copse, 'id': 'copse_3'});
    expect(custom('meadow-flat'), <String, dynamic>{...copse, 'id': 'copse_3'});
  });
}
