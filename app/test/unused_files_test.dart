import 'dart:convert';
import 'dart:typed_data';

import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/bundle_io.dart';
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/distribution.dart';
import 'package:iris_studio/export_files.dart';
import 'package:iris_studio/iris_data.dart';
import 'package:iris_studio/iris_options.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/resources.dart';
import 'package:iris_studio/schema.dart';
import 'package:iris_studio/schema_export.dart';
import 'package:iris_studio/unused_files.dart';
import 'package:test/test.dart';

void main() {
  final PackInspector inspector = PackInspector(Schemas(repositoryBundle('..', 'iris/editor')));
  final Pack pack =
      (Creation(Foundation.standard)
            ..name = 'Stone hills'
            ..key = 'hills'
            ..spawns = true)
          .build();
  final String biome = pack.files.keys.firstWhere((String path) => path.startsWith('biomes/'));
  Future<List<String>> unused(Pack pack) async => (await unusedFiles(inspector.index(pack))).paths;

  test('a new pack has none', () async {
    final UnusedFiles found = await unusedFiles(inspector.index(pack));
    expect(found.paths, isEmpty);
    expect(found.bytes, 0);
    expect(identical(found.without(pack), pack), isTrue);
  });

  test('finds files that nothing names, with their size', () async {
    final Pack source = pack
        .write('biomes/spare.json', <String, dynamic>{'name': 'Spare'})
        .write('objects/old/rock.iob', Uint8List(120));
    final UnusedFiles found = await unusedFiles(inspector.index(source));
    expect(found.paths, <String>['biomes/spare.json', 'objects/old/rock.iob']);
    expect(found.bytes, source.files['biomes/spare.json']!.length + 120);
    expect(found.without(source).files.keys, unorderedEquals(pack.files.keys));
  });

  test('finds expressions and blocks that no setting names', () async {
    final Pack source = pack
        .write('expressions/slope.json', <String, dynamic>{})
        .write('expressions/steps/tall.json', <String, dynamic>{})
        .write('blocks/moss.json', <String, dynamic>{'block': 'minecraft:moss_block'})
        .write('blocks/mud.json', <String, dynamic>{'block': 'minecraft:mud'})
        .write('blocks/under/mud.json', <String, dynamic>{'block': 'minecraft:packed_mud'});
    expect(await unused(source), <String>[
      'blocks/moss.json',
      'blocks/mud.json',
      'blocks/under/mud.json',
      'expressions/slope.json',
      'expressions/steps/tall.json',
    ]);
    final Pack used = source.write(biome, <String, dynamic>{
      ...source.read(biome),
      'biomeStyle': <String, dynamic>{'expression': 'steps/tall'},
      'layers': <Json>[
        <String, dynamic>{
          'palette': <Json>[
            <String, dynamic>{
              'block': 'moss',
              'backup': <String, dynamic>{'block': 'under/mud'},
            },
          ],
        },
      ],
    });
    expect(await unused(used), <String>['blocks/mud.json', 'expressions/slope.json']);
  });

  test('finds pictures that no image map names, and keeps them in an export', () async {
    final Pack source = pack
        .write('image-maps/coast.json', <String, dynamic>{'source': 'maps/coast'})
        .write('images/maps/coast.png', Uint8List(1))
        .write('images/maps/old.png', Uint8List(1));
    final UnusedFiles found = await unusedFiles(inspector.index(source));
    expect(found.pictures, <String>['images/maps/old.png']);
    expect(found.paths, isEmpty);
    expect(found.without(source).files, contains('images/maps/old.png'));
  });

  test('counts from every dimension', () async {
    final Pack source = pack
        .write('dimensions/marsh.json', <String, dynamic>{...pack.read(pack.dimension), 'regions': <String>['marsh']})
        .write('regions/marsh.json', <String, dynamic>{'name': 'Marsh', 'landBiomes': <String>['bog']})
        .write('biomes/bog.json', <String, dynamic>{'name': 'Bog'});
    expect(await unused(source), isEmpty);
  });

  test('an unused file does not keep what it links to', () async {
    final Pack source = pack
        .write('biomes/spare.json', <String, dynamic>{'name': 'Spare', 'children': <String>['spare-child']})
        .write('biomes/spare-child.json', <String, dynamic>{'name': 'Child'});
    expect(await unused(source), <String>['biomes/spare-child.json', 'biomes/spare.json']);
  });

  test('keeps what Iris finds without a setting that names the file', () async {
    const List<String> files = <String>[
      'snippet/decorator/moss.json',
      'image-maps/coast.json',
      'images/coast.png',
      'procedural/oak.json',
      'caves/shapes/hall.json',
      'notes/plan.json',
      'biomes/readme.txt',
      'README.md',
    ];
    Pack source = pack;
    for (final String path in files) {
      source = source.write(path, path.endsWith('.json') ? <String, dynamic>{} : Uint8List(1));
    }
    expect(await unused(source), isEmpty);
  });

  test('doors go and stay with their object', () async {
    Pack source = pack
        .write('snippet/object-placer/ruin.json', <String, dynamic>{'place': <String>['old/ruin']})
        .write('objects/old/ruin.iob', Uint8List(1))
        .write('objects/old/rock.iob', Uint8List(1));
    for (final String object in <String>['ruin', 'rock', 'gone']) {
      source = source.write('doors/old/$object.json', <String, dynamic>{'doors': <Object>[]});
    }
    expect(await unused(source), <String>['doors/old/gone.json', 'doors/old/rock.json', 'objects/old/rock.iob']);
  });

  test('what a kept file links to stays', () async {
    final Pack source = pack
        .write('snippet/object-placer/ruin.json', <String, dynamic>{'place': <String>['old/ruin']})
        .write('objects/old/ruin.iob', Uint8List(1));
    expect(await unused(source), isEmpty);
  });

  test('a name in any text of a kept file is enough', () async {
    final Pack source = pack
        .write('biomes/a.json', <String, dynamic>{'name': 'A'})
        .write('biomes/deep/b.json', <String, dynamic>{'name': 'B'})
        .write('biomes/c.v2.json', <String, dynamic>{'name': 'C'})
        .write('biomes/größe.json', <String, dynamic>{'name': 'E'})
        .write('biomes/d.json', <String, dynamic>{'name': 'D', 'notes': 'loot/chest'})
        .write('loot/chest.json', <String, dynamic>{'name': 'Chest'})
        .write('loot/other.json', <String, dynamic>{'name': 'Other'});
    final Pack named = source.write('notes/names.json', <String, dynamic>{
      'inject': <Object>[
        'a',
        <String, String>{'b': ''},
        'c',
        'größe',
        'd#north',
      ],
    });
    expect(await unused(source), hasLength(7));
    expect(await unused(named), <String>['loot/other.json']);
    final Uint8List escaped = utf8.encode(r'{"inject":["deep\/b","gr\u00f6\u00dfe"]}');
    expect(await unused(source.write('notes/names.json', escaped)), isNot(contains('biomes/deep/b.json')));
    expect(await unused(source.write('notes/names.json', escaped)), isNot(contains('biomes/größe.json')));
  });

  test('a change to the pack is counted again', () async {
    final Pack source = pack.write('biomes/spare.json', <String, dynamic>{'name': 'Spare'});
    expect(await unused(source), <String>['biomes/spare.json']);
    final Pack used = source.write(biome, <String, dynamic>{
      ...source.read(biome),
      'children': <String>['spare'],
    });
    expect(await unused(used), isEmpty);
  });

  test('only folders that Iris reads by the names in settings are cleaned', () {
    final Set<String> known = <String>{for (final ResourceType type in resourceTypes) type.folder};
    expect(known.containsAll(namedFolders), isTrue);
    final Schemas schemas = inspector.schemas;
    final Set<String> named = <String>{};
    void walk(Object? node) {
      if (node is Map<String, dynamic>) {
        if (node case {'kind': 'resource', 'type': final String type}) named.add(type);
        node.values.forEach(walk);
      } else if (node is List<dynamic>) {
        node.forEach(walk);
      }
    }

    walk(jsonDecode(utf8.decode(schemas.files['schemas.json']!)));
    expect(named.containsAll(namedFolders), isTrue);
  });

  test('every format leaves out the same files, and only a folder to edit gets project files', () async {
    final ResourceIndex index = inspector.index(pack.write('biomes/spare.json', <String, dynamic>{'name': 'Spare'}));
    const ExportOptions both = ExportOptions(removeUnused: true, editorFiles: true);
    expect(identical(await exportFiles(index, const ExportOptions()), index.pack), isTrue);
    expect((await exportFiles(index, both)).files.keys, unorderedEquals(pack.files.keys));
    final Pack folder = await exportFiles(index, both, schemas: inspector.schemas);
    expect(folder.files.keys, containsAll(<String>[...pack.files.keys, workspaceFile('hills'), zedFile]));
    expect(folder.files.keys, isNot(contains('biomes/spare.json')));
    expect(folder.files.keys, contains('.iris/schema/biomes-schema.json'));
    // The lists offer what is left.
    expect(utf8.decode(folder.files['.iris/schema/lists.json']!), isNot(contains('"spare"')));
    final Pack whole = await exportFiles(index, const ExportOptions(editorFiles: true), schemas: inspector.schemas);
    expect(utf8.decode(whole.files['.iris/schema/lists.json']!), contains('"spare"'));
  });
}
