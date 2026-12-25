import 'dart:typed_data';

import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/bundle_io.dart';
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/host.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/resources.dart';
import 'package:iris_studio/schema.dart';
import 'package:iris_studio/structure_placement.dart';
import 'package:test/test.dart';

import 'smooth_iris.dart';

/// Meadow lies on the surface, moss with its child in caves, reef in both and rooms only where a dimension carves them.
Pack _pack([Map<String, Json> biomes = const <String, Json>{}]) => Pack('realm', <String, Uint8List>{
  'dimensions/realm.json': encodeDocument(<String, Object>{
    'regions': <String>['starter'],
    'carving': <Object>[<String, Object>{'biome': 'rooms'}],
  }),
  'regions/starter.json': encodeDocument(<String, Object>{
    'landBiomes': <String>['meadow', 'reef'],
    'caveBiomes': <String>['moss', 'reef'],
  }),
  for (final String key in const <String>['meadow', 'moss', 'deep', 'reef', 'rooms'])
    'biomes/$key.json': encodeDocument(<String, dynamic>{
      'name': key,
      if (key == 'moss') 'children': <String>['deep'],
      ...?biomes[key],
    }),
  'structures/vault.json': encodeDocument(<String, Object>{}),
});

void main() {
  final Schemas schemas = Schemas(repositoryBundle('..', 'iris/editor'));
  ResourceIndex indexOf(Pack pack) => PackInspector(schemas).index(pack);

  test('a structure is offered to every host that starts one', () {
    final ResourceIndex index = indexOf(_pack());
    expect(index.structureHosts, <String>[
      'dimensions/realm.json', 'regions/starter.json', //
      'biomes/deep.json', 'biomes/meadow.json', 'biomes/moss.json', 'biomes/reef.json',
    ]);
    expect(<String>[for (final String host in index.structureHosts) if (index.startsUnderground(host)) host], <String>['biomes/deep.json', 'biomes/moss.json']);
  });

  test('a structure in a cave biome starts underground', () {
    final Pack pack = _pack();
    final ResourceIndex index = indexOf(pack);
    String anchor(String host) =>
        ((pack.placeStructure('vault', host, underground: index.startsUnderground(host)).read(host)['structures'] as List<dynamic>).single as Json)['anchor'] as String;
    expect(anchor('biomes/moss.json'), 'HEIGHT_BAND');
    expect(anchor('biomes/meadow.json'), 'SURFACE');
  });

  test('a surface structure of a biome that lies only in caves is noted', () {
    final Json placed = <String, dynamic>{
      'structures': <Json>[
        <String, dynamic>{'structures': <String>['vault'], 'anchor': 'HEIGHT_BAND'},
        <String, dynamic>{'structures': <String>['vault']},
      ],
    };
    final ResourceIndex index = indexOf(_pack(<String, Json>{for (final String key in const <String>['meadow', 'deep', 'reef']) key: placed}));
    const String note = 'biomes/deep.json  /  structures › #2 › anchor   is SURFACE, and the biome lies only in caves';
    expect(index.notes, <String>[note]);
    expect(index.placeOf(note)?.file, 'biomes/deep.json');
    expect(index.placeOf(note)?.trail, <dynamic>['structures', 1, 'anchor']);
    expect(index.detached, isNot(contains('structures/vault.json')));
  });

  test('the map estimates what a cave biome places underground', () async {
    final Pack blank = (Creation(Foundation.blank)..name = 'Vaults'..key = 'vaults').build().write('structures/vault.json', <String, dynamic>{});
    final String region = blank.files.keys.firstWhere((String path) => path.startsWith('regions/'));
    Future<int> starts(String anchor) async {
      final Pack pack = blank
          .write('biomes/moss.json', <String, dynamic>{
            'name': 'Moss',
            'structures': <Json>[<String, dynamic>{'structures': <String>['vault'], 'spacing': 16, 'separation': 6, 'anchor': anchor}],
          })
          .write(region, <String, dynamic>{...blank.read(region), 'caveBiomes': <String>['moss']});
      return (await mapOf(pack, 32, const MapRequest('BIOME', water: false, structure: 'vault', size: 128, scale: 8))).starts.length;
    }

    expect(await starts('HEIGHT_BAND'), 16);
    expect(await starts('SURFACE'), 0);
  });
}
