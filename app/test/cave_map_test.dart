import 'dart:typed_data';

import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/bundle_io.dart';
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/host.dart';
import 'package:iris_studio/iris_values.dart';
import 'package:iris_studio/noise.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/resources.dart' show loadKey;
import 'package:iris_studio/sketch.dart';
import 'package:test/test.dart';

void main() {
  final NoiseAtlas noise = NoiseAtlas(repositoryBundle('..', 'iris/noise'));
  final Pack blank = (Creation(Foundation.blank)
        ..key = 'hills'
        ..name = 'Hills')
      .build();
  const String region = 'regions/starter.json';

  Pack caves(Map<String, Json> biomes, List<dynamic> roots, {Json dimension = const <String, dynamic>{}}) {
    Pack pack = blank.write(region, <String, dynamic>{...blank.read(region), 'caveBiomes': roots}).write(
        blank.dimension, <String, dynamic>{...blank.read(blank.dimension), ...dimension});
    for (final MapEntry<String, Json> entry in biomes.entries) {
      pack = pack.write('biomes/${entry.key}.json', <String, dynamic>{'name': entry.key, ...entry.value});
    }
    return pack;
  }

  WorldMap draw(Pack pack, {String layer = 'CAVE_LAND', double scale = 8, int size = 96}) =>
      sketch(pack, MapRequest(layer, size: size, scale: scale), 1337, styles: noise);
  Map<String, double> shares(WorldMap map) =>
      <String, double>{for (final Share share in map.shares) loadKey(share.subject.path): share.fraction};
  int borders(WorldMap map) {
    int count = 0;
    final int n = map.request.size;
    for (int i = 1; i < n * n; i++) {
      if (i % n != 0 && map.labels.getInt16(2 * i) != map.labels.getInt16(2 * i - 2)) count++;
    }
    return count;
  }

  test('a cave biome is divided into its rooms, down to the last hop', () {
    final Map<String, double> found = shares(draw(caves(<String, Json>{
      'ice': <String, dynamic>{'children': <String>['hall', 'garden']},
      'hall': <String, dynamic>{'children': <String>['vault'], 'childShrinkFactor': 3},
      'garden': <String, dynamic>{},
      'vault': <String, dynamic>{'children': <String>['crypt'], 'childShrinkFactor': 5},
      'crypt': <String, dynamic>{'children': <String>['tomb'], 'childShrinkFactor': 7},
      'tomb': <String, dynamic>{'children': <String>['beyond'], 'childShrinkFactor': 9},
      'beyond': <String, dynamic>{},
    }, <String>['ice'])));
    expect(found.keys, containsAll(<String>['ice', 'hall', 'garden', 'vault', 'crypt', 'tomb']));
    expect(IrisBiome.CHILD_HOPS, 4);
    expect(found.keys, isNot(contains('beyond')));
  });

  test('rooms without a color of their own are told apart on the map', () {
    final List<String> rooms = <String>[for (int i = 0; i < 11; i++) 'room$i'];
    final WorldMap map = draw(caves(<String, Json>{
      'ice': <String, dynamic>{'color': '#336699', 'children': rooms},
      for (final String room in rooms) room: const <String, dynamic>{},
    }, <String>['ice']), scale: 24);
    final Map<String, int> colors = <String, int>{for (final Share share in map.shares) loadKey(share.subject.path): share.subject.color};
    expect(colors, hasLength(12));
    expect(colors['ice'], 0x336699);
    int apart(int a, int b) => <int>[0, 8, 16].fold(0, (int sum, int shift) => sum + ((a >> shift & 255) - (b >> shift & 255)).abs());
    for (final String a in rooms) {
      for (final String b in rooms) {
        if (a != b) expect(apart(colors[a]!, colors[b]!), greaterThan(30), reason: '$a $b');
      }
    }
  });

  test('weights share a cave and a cycle ends', () {
    final Map<String, double> found = shares(draw(caves(<String, Json>{
      'ice': <String, dynamic>{
        'children': <Json>[
          <String, dynamic>{'biome': 'hall', 'weight': 9},
          <String, dynamic>{'biome': 'garden', 'weight': 1},
        ],
      },
      'hall': <String, dynamic>{},
      'garden': <String, dynamic>{},
    }, <String>['ice'])));
    expect(found.keys.toSet(), <String>{'hall', 'garden'});
    expect(found['hall'], greaterThan(found['garden']!));
    expect(shares(draw(caves(<String, Json>{
      'ice': <String, dynamic>{'children': <String>['moss']},
      'moss': <String, dynamic>{'children': <String>['ice'], 'childShrinkFactor': 3},
    }, <String>['ice']))).keys.toSet(), <String>{'ice', 'moss'});
  });

  test('the shrink factor and the styles set the size of the patches', () {
    Pack rooms(Json ice, [Json dimension = const <String, dynamic>{}]) => caves(<String, Json>{
      'ice': <String, dynamic>{'children': <String>['hall'], ...ice},
      'hall': <String, dynamic>{},
      'moss': <String, dynamic>{},
    }, <String>['ice', 'moss'], dimension: dimension);
    final int usual = borders(draw(rooms(const <String, dynamic>{})));
    expect(borders(draw(rooms(<String, dynamic>{'childShrinkFactor': 4}))), greaterThan(usual));
    expect(borders(draw(rooms(<String, dynamic>{'childStyle': <String, dynamic>{'style': 'CELLULAR', 'zoom': 6}}))), lessThan(usual));
    final Pack plain = rooms(const <String, dynamic>{}, <String, dynamic>{'caveBiomeStyle': <String, dynamic>{'style': 'CELLULAR', 'zoom': 4}});
    final Pack frayed = rooms(const <String, dynamic>{}, <String, dynamic>{
      'caveBiomeStyle': <String, dynamic>{
        'style': 'CELLULAR',
        'zoom': 4,
        'fracture': <String, dynamic>{'style': 'FRACTAL_FBM_SIMPLEX', 'zoom': 2.5, 'multiplier': 90},
      },
    });
    Uint8List cells(Pack pack) => draw(pack).labels.buffer.asUint8List();
    expect(cells(plain), isNot(cells(rooms(const <String, dynamic>{}))));
    expect(cells(frayed), isNot(cells(plain)));
  });

  test('two families of the same rarity cover about the same ground', () {
    final Map<String, double> found = shares(draw(caves(<String, Json>{
      'ice': <String, dynamic>{}, 'moss': <String, dynamic>{},
    }, <String>['ice', 'moss']), scale: 40));
    expect(found['ice'], closeTo(.5, .16));
  });

  test('rooms leave the other maps alone', () {
    final Map<String, Json> biomes = <String, Json>{'ice': <String, dynamic>{'children': <String>['hall']}, 'hall': <String, dynamic>{}};
    final Pack bare = caves(<String, Json>{'ice': <String, dynamic>{}, 'hall': <String, dynamic>{}}, <String>['ice']);
    final Pack rooms = caves(biomes, <String>['ice']);
    expect(draw(rooms, layer: 'BIOME').labels.buffer.asUint8List(), draw(bare, layer: 'BIOME').labels.buffer.asUint8List());
  });
}
