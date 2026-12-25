import 'dart:convert';
import 'dart:typed_data';

import 'package:iris_studio/choices.dart';
import 'package:iris_studio/iris_data.dart';
import 'package:iris_studio/mod_content.dart';
import 'package:iris_studio/object_import.dart' show unknownBlocks;
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/resources.dart';
import 'package:iris_studio/schema.dart';
import 'package:iris_studio/schema_export.dart';
import 'package:iris_studio/bundle_io.dart';
import 'package:test/test.dart';

import 'mod_sample.dart';

void main() {
  late Schemas schemas;
  late PackInspector inspector;
  late Pack pack;
  setUp(() {
    schemas = Schemas(repositoryBundle('..', 'iris/editor'));
    inspector = PackInspector(schemas);
    pack = Pack('trial', <String, Uint8List>{}).write('biomes/hills.json', <String, dynamic>{
      'name': 'Hills',
      'derivative': 'tinker:tin_hills',
      'layers': <dynamic>[
        <String, dynamic>{
          'palette': <dynamic>[
            <String, dynamic>{'block': 'tinker:tin_ore'},
            <String, dynamic>{'block': 'tinker:tin_lamp', 'data': <String, dynamic>{'lit': 'true', 'waterlogged': 'true'}},
          ],
        },
      ],
    });
  });

  Set<String> keys(Choices choices) => <String>{for (final Choice choice in choices.items) choice.key};
  List<String> findings() =>
      inspector.index(pack).compatibility.where((String text) => text.contains('tin')).toList();

  test('every list offers what the mods of the project bring', () {
    final ResourceIndex index = inspector.index(pack);
    expect(schemas.values.knowsBlock('tinker:tin_ore', index), isFalse);
    schemas.values.mods = <ModContent>[sampleMod];
    expect(keys(schemas.values.blocks(index)), containsAll(<String>['minecraft:stone', 'tinker:tin_ore']));
    expect(schemas.values.knowsBlock('tinker:tin_lamp[lit=true]', index), isTrue);
    expect(schemas.values.knowsBlock('tinker:tin_lump', index), isFalse);
    expect(schemas.values.states('tinker:tin_lamp'), <String, Set<String>>{
      'lit': <String>{'false', 'true'},
    });
    for (final (String key, String id) in <(String, String)>[
      ('item', 'tinker:tin_ingot'),
      ('entity_type', 'tinker:tin_golem'),
      ('worldgen/biome', 'tinker:tin_hills'),
      ('worldgen/placed_feature', 'tinker:tin_bloom'),
      ('worldgen/structure', 'tinker:tin_mine'),
    ]) {
      expect(keys(schemas.values.registry(key)), contains(id), reason: key);
      expect(schemas.values.registry(key).has(id), isTrue, reason: key);
      expect(schemas.values.registry(key).items.length, greaterThan(40), reason: key);
    }
    schemas.values.mods = const <ModContent>[];
    expect(schemas.values.knowsBlock('tinker:tin_ore', index), isFalse);
  });

  test('a jar does not tell every state of its blocks', () {
    schemas.values.mods = <ModContent>[sampleMod];
    expect(findings(), isEmpty);
    expect(
      unknownBlocks(schemas.values.registries, <String, int>{
        'tinker:tin_lamp[lit=true,waterlogged=true]': 1,
        'tinker:tin_lump': 2,
        'minecraft:oak_log[lit=true]': 3,
      }),
      <String, int>{'tinker:tin_lump': 2, 'minecraft:oak_log[lit=true]': 3},
    );
  });

  test('a block that the mod does not have is an issue', () {
    schemas.values.mods = <ModContent>[sampleMod];
    pack = pack.write('biomes/hills.json', <String, dynamic>{
      'layers': <dynamic>[
        <String, dynamic>{'palette': <dynamic>[<String, dynamic>{'block': 'tinker:tin_lump'}]},
      ],
    });
    expect(findings(), hasLength(1));
  });

  test('a connected server knows its blocks better', () {
    schemas.values
      ..mods = <ModContent>[sampleMod]
      ..server = LiveCatalog(
        version: '5.0.0',
        minecraft: '26.4.1',
        digest: 'a',
        registries: Registries(<String, dynamic>{
          'block': <String, dynamic>{
            'minecraft:stone': <String, dynamic>{},
            'tinker:tin_lamp': <String, dynamic>{'lit': <String>['true', 'false'], 'waterlogged': <String>['true', 'false']},
          },
          'item': <String>['minecraft:bread'],
        }),
        specialEntities: const <String>[],
        terrainTransforms: const <String, List<String>>{},
      );
    final ResourceIndex index = inspector.index(pack);
    expect(schemas.values.states('tinker:tin_lamp').keys, contains('waterlogged'));
    expect(schemas.values.knowsBlock('tinker:tin_ore', index), isTrue);
    expect(keys(schemas.values.registry('item')), <String>{'bread', 'tinker:tin_ingot', 'tinker:tin_ore'});
    schemas.values.server = null;
    expect(schemas.values.states('tinker:tin_lamp').keys, isNot(contains('waterlogged')));
  });

  test('the schemas of other editors have them too', () async {
    schemas.values.mods = <ModContent>[sampleMod];
    final Map<String, Uint8List> files = await editorProject(inspector.index(pack), schemas);
    final Map<String, dynamic> lists =
        (jsonDecode(utf8.decode(files[editorLists]!)) as Map<String, dynamic>)['definitions'] as Map<String, dynamic>;
    final String blocks = jsonEncode(lists['block-ids-or-blocks'] ?? lists['block-ids']);
    expect(blocks, contains('"tinker:tin_ore"'));
    expect(jsonEncode(lists), isNot(contains('"pattern":"^(tinker:tin_lamp)')));
  });
}
