import 'dart:convert';
import 'dart:typed_data';

import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/land_packs.dart';
import 'package:iris_studio/land_source.dart';
import 'package:iris_studio/mod_content.dart';
import 'package:iris_studio/mod_files.dart' show PackFilter;
import 'package:iris_studio/mod_jar.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/vanilla_land.dart';
import 'package:test/test.dart';

import 'ground_fixture.dart';
import 'mod_fixture.dart' show jarOf;

ModJar _mod(String id, Map<String, Object> files, {int? format, String? game, List<PackFilter> filter = const <PackFilter>[]}) => ModJar(
  id: id,
  mods: const <ModContent>[],
  media: const <String, Uint8List>{},
  data: bytesOf(files),
  archive: Uint8List(0),
  format: format,
  game: game,
  filter: filter,
);

List<Json> _packs(Uint8List land) => List<Json>.from((jsonDecode(utf8.decode(land)) as Json)['packs'] as List<dynamic>);

Json _region(String? dimension) => <String, dynamic>{
  'name': 'Hills',
  if (dimension != null) 'land': <String, dynamic>{'dimension': dimension},
};

void main() {
  final VanillaLand vanilla = VanillaLand(<String, Uint8List>{
    'release.json': utf8.encode('{"data": 129}'),
    ...bytesOf(<String, Object>{
      'data/minecraft/worldgen/world_preset/normal.json': <String, Object>{
        'dimensions': <String, Object>{'minecraft:overworld': <String, Object>{}},
      },
      'data/minecraft/worldgen/biome/plains.json': <String, Object>{},
      'data/minecraft/worldgen/configured_feature/oak.json': <String, Object>{},
      'data/minecraft/tags/worldgen/biome/is_ocean.json': <String, Object>{'values': <Object>[]},
      'data/minecraft/tags/item/planks.json': <String, Object>{'values': <Object>[]},
    }),
  });

  test('the land of a project is Minecraft below its mods, each in the version it was written for', () {
    final List<Json> packs = _packs(projectLand('minecraft:overworld', vanilla, <ModJar>[
      _mod('hills', <String, Object>{'data/hills/worldgen/noise/a.json': <String, Object>{}}, game: '1.21.1'),
      _mod('looks', const <String, Object>{}),
      _mod('peaks', <String, Object>{'data/minecraft/worldgen/biome/plains.json': <String, Object>{'temperature': 2}},
          format: 61, filter: <PackFilter>[(namespace: 'minecraft', path: 'worldgen/biome/.*')]),
    ])!);
    expect(packs.map((Json pack) => pack['name']), <String>['Minecraft', 'hills', 'peaks']);
    expect((packs[0]['files'] as Json).keys, <String>[
      'data/minecraft/worldgen/world_preset/normal.json',
      'data/minecraft/worldgen/biome/plains.json',
      'data/minecraft/tags/worldgen/biome/is_ocean.json',
    ]);
    expect(jsonDecode(packs[0]['meta'] as String), <String, dynamic>{
      'pack': <String, dynamic>{'description': '', 'pack_format': 129},
    });
    expect(packs[1]['game'], '1.21.1');
    expect(packs[1].containsKey('meta'), isFalse);
    expect(jsonDecode(packs[2]['meta'] as String), <String, dynamic>{
      'pack': <String, dynamic>{'description': '', 'pack_format': 61},
      'filter': <String, dynamic>{
        'block': <Object>[<String, dynamic>{'namespace': 'minecraft', 'path': 'worldgen/biome/.*'}],
      },
    });
  });

  test('a dimension that nobody has gets no land', () {
    expect(projectLand('sky:islands', vanilla, const <ModJar>[]), isNull);
    expect(projectLand('sky:islands', vanilla, <ModJar>[
      _mod('sky', <String, Object>{'data/sky/dimension/islands.json': <String, Object>{}}),
    ]), isNotNull);
  });

  test('the archive of a server keeps what it says about itself', () {
    final List<Json> packs = _packs(serverLand('sky:islands', jarOf(<String, Object>{
      'pack.mcmeta': '{"pack": {"pack_format": 101}}',
      'data/sky/dimension/islands.json': <String, Object>{},
      'data/sky/worldgen/placed_feature/oak.json': <String, Object>{},
    })));
    expect(packs, <Json>[
      <String, dynamic>{
        'name': 'sky:islands',
        'meta': '{"pack": {"pack_format": 101}}',
        'files': <String, dynamic>{'data/sky/dimension/islands.json': '{}'},
      },
    ]);
  });

  test('a pack names the land it needs, and only sound regions count', () async {
    final Pack pack = Pack('world', <String, Uint8List>{
      'dimensions/world.json': utf8.encode('{}'),
      'regions/a.json': utf8.encode(jsonEncode(_region('minecraft:overworld'))),
      'regions/b.json': utf8.encode(jsonEncode(_region(null))),
      'regions/c.json': utf8.encode(jsonEncode(_region('../secret'))),
      'regions/d.json': utf8.encode('{"land": '),
      'regions/e.json': utf8.encode(jsonEncode(_region('sky:deep/islands'))),
    });
    expect(landsOf(pack), <String>{'land/minecraft/overworld.land', 'land/sky/deep/islands.land'});
    expect(landsOf(pack).map(landIn), <String>['minecraft:overworld', 'sky:deep/islands']);
    final Map<String, Uint8List> found = await gatherLands(
        pack, (String file) async => file.contains('sky') ? null : Uint8List.fromList(<int>[1]));
    expect(found.keys, <String>['land/minecraft/overworld.land']);
    expect(await gatherLands(pack, null), isEmpty);
  });
}
