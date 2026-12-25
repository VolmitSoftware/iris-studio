
import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/host.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/resources.dart' show loadKey;
import 'package:test/test.dart';

import 'smooth_iris.dart';

void main() {
  final Pack blank = (Creation(Foundation.blank)
        ..key = 'hills'
        ..name = 'Hills')
      .build();
  const String region = 'regions/starter.json';

  Pack caves(Map<String, Json> biomes, List<dynamic> roots) {
    Pack pack = blank.write(region, <String, dynamic>{...blank.read(region), 'caveBiomes': roots});
    for (final MapEntry<String, Json> entry in biomes.entries) {
      pack = pack.write('biomes/${entry.key}.json', <String, dynamic>{'name': entry.key, ...entry.value});
    }
    return pack;
  }

  Future<WorldMap> draw(Pack pack, {double scale = 8}) =>
      mapOf(pack, 1337, MapRequest('CAVE_LAND', size: 96, scale: scale));

  test('rooms without a color of their own are told apart on the map', () async {
    final List<String> rooms = <String>[for (int i = 0; i < 11; i++) 'room$i'];
    final WorldMap map = await draw(caves(<String, Json>{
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
}
