import 'dart:convert';
import 'dart:typed_data';

import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/bundle_io.dart';
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/iris_data.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/resources.dart';
import 'package:iris_studio/schema.dart';
import 'package:iris_studio/schema_export.dart';
import 'package:test/test.dart';

import 'schema_validator.dart';

Json read(Uint8List bytes) => jsonDecode(utf8.decode(bytes)) as Json;

void main() {
  Schemas schemas() => Schemas(repositoryBundle('..', 'iris/editor'));
  final PackInspector inspector = PackInspector(schemas());
  Pack starter(Foundation foundation) =>
      (Creation(foundation)
            ..name = 'Stone hills'
            ..key = 'hills'
            ..spawns = true)
          .build();
  final Pack pack = starter(Foundation.standard);
  final String biome = pack.files.keys.firstWhere((String path) => path.startsWith('biomes/'));

  Future<Map<String, Uint8List>> project(Pack pack, {PackInspector? by, String? folder, Map<String, Uint8List>? present}) {
    final PackInspector used = by ?? inspector;
    return editorProject(used.index(pack), used.schemas, folder: folder, present: present);
  }

  SchemaValidator validator(Map<String, Uint8List> files) => SchemaValidator(<String, Json>{
    for (final MapEntry<String, Uint8List> file in files.entries)
      if (file.key.startsWith('.iris/')) file.key: read(file.value),
  });
  String schemaOf(String path) => '.iris/schema/${Schemas.forPath(path)}-schema.json';
  List<Json> rules(Map<String, Uint8List> files) =>
      List<Json>.from(((read(files['hills.code-workspace']!)['settings'] as Json)['json.schemas'] as List<dynamic>));

  test('packs that Studio makes have no problems', () async {
    for (final Foundation foundation in Foundation.values) {
      final Pack made = starter(foundation);
      final SchemaValidator checks = validator(await project(made));
      for (final String path in made.files.keys) {
        if (!checks.files.containsKey(schemaOf(path))) continue;
        expect(checks.check(schemaOf(path), jsonDecode(utf8.decode(made.files[path]!))), isEmpty, reason: '$foundation $path');
      }
    }
  });

  test('a mistyped key and a value outside a fixed list are problems', () async {
    final SchemaValidator checks = validator(await project(pack));
    final Json document = pack.read(biome);
    expect(checks.check(schemaOf(biome), <String, dynamic>{...document, 'raritty': 2}), hasLength(1));
    expect(
      checks.check(schemaOf(biome), <String, dynamic>{
        ...document,
        'layers': <Object>[
          <String, dynamic>{'minHeigth': 1},
        ],
      }),
      isNotEmpty,
    );
    final Json dimension = pack.read(pack.dimension);
    expect(checks.check(schemaOf(pack.dimension), <String, dynamic>{...dimension, 'environment': 'NORMLA'}), isNotEmpty);
    expect(checks.check(schemaOf(pack.dimension), <String, dynamic>{...dimension, 'fluidHeight': 'high'}), isNotEmpty);
  });

  test('ids that a plugin or mod adds are fine', () async {
    final SchemaValidator checks = validator(await project(pack));
    final Json dimension = pack.read(pack.dimension);
    expect(
      checks.check(schemaOf(pack.dimension), <String, dynamic>{
        ...dimension,
        'rockPalette': <String, dynamic>{
          'palette': <Json>[
            <String, dynamic>{'block': 'nexo:ruby_ore', 'data': <String, dynamic>{'custom': 3}},
          ],
        },
        'blockFallbacks': <String, String>{'mymod:crystal': 'minecraft:glass'},
      }),
      isEmpty,
    );
    expect(checks.check(schemaOf(biome), <String, dynamic>{...pack.read(biome), 'derivative': 'mymod:bog'}), isEmpty);
  });

  test('a file that the pack does not have is a problem', () async {
    final String region = pack.files.keys.firstWhere((String path) => path.startsWith('regions/'));
    final Json document = pack.read(region);
    List<String> check(Map<String, Uint8List> files, List<String> biomes) =>
        validator(files).check(schemaOf(region), <String, dynamic>{...document, 'landBiomes': biomes});
    final Map<String, Uint8List> files = await project(pack);
    expect(check(files, <String>[loadKey(biome)]), isEmpty);
    expect(check(files, <String>['']), isEmpty);
    expect(check(files, <String>['bog']), <Matcher>[contains('The pack has no file with this key in biomes/.')]);
    expect(check(await project(pack.write('biomes/bog.json', <String, dynamic>{'name': 'Bog'})), <String>['bog']), isEmpty);
  });

  test('an id that Minecraft does not have is a problem', () async {
    final SchemaValidator checks = validator(await project(pack));
    final Json document = pack.read(biome);
    List<String> layer(String block) => checks.check(schemaOf(biome), <String, dynamic>{
      ...document,
      'layers': <Json>[
        <String, dynamic>{
          'palette': <Json>[
            <String, dynamic>{'block': block},
          ],
        },
      ],
    });
    for (final String fine in const <String>['minecraft:stone', 'stone', 'STONE', 'oak_log[axis=x]', 'nexo:ruby_ore']) {
      expect(layer(fine), isEmpty, reason: fine);
    }
    for (final String wrong in const <String>['minecraft:stnoe', 'stnoe', 'minecraft:oak_lgo[axis=x]']) {
      expect(layer(wrong), isNotEmpty, reason: wrong);
    }
    List<String> derivative(String id) => checks.check(schemaOf(biome), <String, dynamic>{...document, 'derivative': id});
    expect(derivative('minecraft:plains'), isEmpty);
    expect(derivative('minecraft:plians'), hasLength(1));
  });

  test('the states of a known block are checked', () async {
    final SchemaValidator checks = validator(await project(pack));
    List<String> block(String id, Json data) =>
        checks.check('.iris/schema/blocks-schema.json', <String, dynamic>{'block': id, 'data': data});
    expect(block('minecraft:oak_log', <String, dynamic>{'axis': 'x'}), isEmpty);
    expect(block('oak_log', <String, dynamic>{'axis': 'up'}), isNotEmpty);
    expect(block('oak_log', <String, dynamic>{'axes': 'x'}), isNotEmpty);
    expect(block('minecraft:oak_leaves', <String, dynamic>{'waterlogged': true, 'distance': 3}), isEmpty);
    expect(block('minecraft:oak_leaves', <String, dynamic>{'waterlogged': 'true', 'distance': '3'}), isEmpty);
  });

  test('a setting takes a snippet, and a snippet file one entry or several', () async {
    final SchemaValidator checks = validator(
      await project(pack.write('snippet/style/soft.json', <String, dynamic>{'style': 'SIMPLEX'})),
    );
    final Json document = pack.read(biome);
    List<String> style(Object value) => checks.check(schemaOf(biome), <String, dynamic>{...document, 'biomeStyle': value});
    expect(style('snippet/style/soft'), isEmpty);
    expect(style('snippet/soft'), isEmpty);
    for (final String wrong in const <String>['soft', 'snipet/style/soft', 'snippet/style/sofd']) {
      expect(style(wrong), <Matcher>[contains('Takes an object or the key of a file in snippet/style/.')], reason: wrong);
    }
    expect(style(<String, dynamic>{'stile': 'SIMPLEX'}), <Matcher>[contains('stile')]);
    const String file = '.iris/schema/snippet/biome-palette-schema.json';
    final Json layer = ((document['layers'] as List<dynamic>?) ?? <Json>[<String, dynamic>{'minHeight': 1}]).first as Json;
    expect(checks.check(file, layer), isEmpty);
    expect(checks.check(file, <Object>[layer, layer]), isEmpty);
    expect(checks.check(file, <Object>[<String, dynamic>{'minHeigth': 1}]), isNotEmpty);
  });

  test('the lists hold the files of the pack and the ids of a connected server', () async {
    final PackInspector connected = PackInspector(schemas());
    final Uint8List before = (await project(pack, by: connected))['.iris/schema/lists.json']!;
    expect(utf8.decode(before), contains('"${loadKey(biome)}"'));
    expect(utf8.decode(before), isNot(contains('mymod:crystal')));
    connected.schemas.values.server = LiveCatalog(
      version: '5.0.0',
      minecraft: '26.3',
      digest: 'x',
      registries: Registries(<String, dynamic>{
        'block': <String, dynamic>{
          'mymod:crystal': <String, dynamic>{
            'lit': <String>['true', 'false'],
          },
        },
      }),
      specialEntities: const <String>['MythicMobs:Knight'],
      terrainTransforms: const <String, List<String>>{},
    );
    final Map<String, Uint8List> after = await project(pack, by: connected);
    final String lists = utf8.decode(after['.iris/schema/lists.json']!);
    expect(lists, contains('mymod:crystal'));
    expect(lists, contains('MythicMobs:Knight'));
    final SchemaValidator checks = validator(after);
    List<String> crystal(Json data) =>
        checks.check('.iris/schema/blocks-schema.json', <String, dynamic>{'block': 'mymod:crystal', 'data': data});
    expect(crystal(<String, dynamic>{'lit': true}), isEmpty);
    expect(crystal(<String, dynamic>{'lid': true}), isNotEmpty);
  });

  test('an object can be one variant of a recipe', () async {
    final Pack grown = pack.write('procedural/oak.json', <String, dynamic>{});
    final SchemaValidator checks = validator(await project(grown));
    List<String> place(String key) => checks.check('.iris/schema/snippet/object-placer-schema.json', <String, dynamic>{
      'place': <String>[key],
    });
    expect(place('procedural/oak'), isEmpty);
    expect(place('procedural/oak#2'), isEmpty);
    expect(place('procedural/elm#2'), isNotEmpty);
  });

  test('a setting without a value of its own offers no empty text', () async {
    final Map<String, Uint8List> files = await project(pack);
    for (final String path in files.keys.where((String path) => path.endsWith('-schema.json') || path.endsWith('definitions.json'))) {
      expect(utf8.decode(files[path]!), isNot(contains('"default":""')), reason: path);
    }
  });

  test('the text of a setting ends with its default', () async {
    final Json biomes = read((await project(pack))['.iris/schema/biomes-schema.json']!);
    final Json rarity = (biomes['properties'] as Json)['rarity'] as Json;
    expect(rarity['description'], endsWith('\nDefault: ${rarity['default']}'));
  });

  test('only the lists and their mark for Zed change with the pack', () async {
    final Map<String, Uint8List> first = await project(pack);
    final Map<String, Uint8List> next = await project(pack.write('biomes/bog.json', <String, dynamic>{'name': 'Bog'}));
    final Map<String, Uint8List> renamed = await project(pack.write('biomes/bog.json', <String, dynamic>{'name': 'Zebra bog'}));
    expect(renamed['.iris/schema/lists.json'], next['.iris/schema/lists.json']);
    expect(next.keys, first.keys);
    expect(<String>[
      for (final String path in next.keys)
        if (utf8.decode(next[path]!) != utf8.decode(first[path]!)) path,
    ], <String>['.iris/schema/lists.json', '.zed/settings.json']);
    String mark(Map<String, Uint8List> files) =>
        (((read(files['.zed/settings.json']!)['lsp'] as Json)['json-language-server'] as Json)['settings'] as Json)['irisSchemas']
            as String;
    expect(mark(next), isNot(mark(first)));
    expect(mark(await project(pack)), mark(first));
    expect(identical(next['.iris/schema/definitions.json'], first['.iris/schema/definitions.json']), isTrue);
  });

  test('each file has the schema of its folder and no other', () async {
    final Map<String, Uint8List> files = await project(pack);
    String? schema(String path) {
      final List<String> found = <String>[
        for (final Json rule in rules(files))
          if (matchesFile(List<String>.from(rule['fileMatch'] as List<dynamic>), path)) rule['url'] as String,
      ];
      expect(found.length, lessThan(2), reason: '$path $found');
      return found.firstOrNull;
    }

    for (final (String path, String? type) in <(String, String?)>[
      ('biomes/plains.json', 'biomes'),
      ('biomes/cold/deep/plains.json', 'biomes'),
      ('caves/noise/biomes/ice.json', 'caves'),
      ('caves/noise/regions/ice.json', 'caves'),
      ('snippet/object-placer/structures/ruin.json', 'snippet/object-placer'),
      ('structures/ruin.json', 'structures'),
      ('objects/structures/ruin.json', null),
      ('package.json', null),
      ('.iris/schema/biomes-schema.json', null),
    ]) {
      final String? url = type == null ? null : './.iris/schema/$type-schema.json';
      expect(schema('/srv/packs/hills/$path'), url, reason: path);
      expect(schema('/srv/packs/renamed/$path'), url, reason: path);
      expect(schema('/srv/objects/hills/$path'), url, reason: path);
    }
    for (final Json rule in rules(files)) {
      expect(files.keys, contains((rule['url'] as String).substring(2)));
    }
  });

  test('VSCode and Zed read the same schemas', () async {
    final Map<String, Uint8List> files = await project(pack);
    final Json zed = read(files['.zed/settings.json']!);
    expect((((zed['lsp'] as Json)['json-language-server'] as Json)['settings'] as Json)['json'], <String, dynamic>{
      'schemas': rules(files),
    });
  });

  test('settings of the project stay', () async {
    final Uint8List workspace = encodeDocument(<String, dynamic>{
      'folders': <Json>[<String, dynamic>{'path': '../..'}],
      'settings': <String, dynamic>{
        'files.autoSave': 'off',
        'editor.fontSize': 15,
        '[json]': <String, dynamic>{'editor.tabSize': 4},
        'json.schemas': <Json>[
          <String, dynamic>{'fileMatch': <String>['/mine.json'], 'url': './mine.schema.json'},
          <String, dynamic>{'fileMatch': <String>['/biomes/*.json'], 'url': './.iris/schema/biomes-schema.json'},
        ],
      },
    });
    final Map<String, Uint8List> files = await project(pack.write('hills.code-workspace', workspace));
    final Json made = read(files['hills.code-workspace']!), settings = made['settings'] as Json;
    expect(made['folders'], <Json>[<String, dynamic>{'path': '../..'}]);
    expect((settings['files.autoSave'], settings['editor.fontSize']), ('off', 15));
    expect((settings['[json]'] as Json)['editor.tabSize'], 4);
    expect((settings['[json]'] as Json).length, greaterThan(1));
    final Iterable<Object?> urls = rules(files).map((Json rule) => rule['url']);
    expect(urls.first, './mine.schema.json');
    expect(urls.where((Object? url) => url == './.iris/schema/biomes-schema.json'), hasLength(1));
    final Map<String, Uint8List> again = await project(pack, present: files);
    expect(utf8.decode(again['hills.code-workspace']!), utf8.decode(files['hills.code-workspace']!));
  });

  test('settings that Studio cannot read are left alone', () async {
    final Map<String, Uint8List> files = await project(
      pack,
      present: <String, Uint8List>{'.zed/settings.json': utf8.encode('{\n  // Mine\n  "tab_size": 4\n}\n')},
    );
    expect(files.keys, isNot(contains('.zed/settings.json')));
    expect(files.keys, contains('hills.code-workspace'));
  });
}
