import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/cave_scene.dart';
import 'package:iris_studio/cave_stage.dart';
import 'package:iris_studio/caves.dart';
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/pack_noise.dart';
import 'package:test/test.dart';

import 'smooth_iris.dart';

Json _of(String block) => <String, dynamic>{
      'palette': <Json>[
        <String, dynamic>{'block': 'minecraft:$block'},
      ],
    };

Json _between(num min, num max) => <String, dynamic>{'min': min, 'max': max};

Json _cavern({int size = 66, int height = 34, int spacing = 13, int terraces = 0, num coverage = .28, List<Json>? forms}) => <String, dynamic>{
      'seed': 40,
      'allowFluid': false,
      'depth': _between(-54, 60),
      'cavern': <String, dynamic>{
        'size': size,
        'height': height,
        'coverage': coverage,
        'roughness': .2,
        'terraces': terraces,
        'pillars': <String, dynamic>{
          'spacing': spacing,
          'thickness': _between(3, 7),
          'biome': 'skin',
          'ring': 1,
          'forms': forms ?? <Json>[<String, dynamic>{'shape': 'HOURGLASS'}],
        },
      },
    };

void main() {
  final Pack hills = (Creation(Foundation.blank)
        ..key = 'hills'
        ..name = 'Hills'
        ..caves = true
        ..rivers = true)
      .build();
  final PackNoise noise = smoothNoise();
  Pack pack(Json own, {List<String> caves = const <String>['fog', 'galleries', 'own', 'hall'], Json water = const <String, dynamic>{}}) => hills
      .write('caves/fog.json', <String, dynamic>{'noise': <String, dynamic>{}})
      .write('caves/galleries.json', <String, dynamic>{..._cavern(size: 34, height: 15), 'tunnel': <String, dynamic>{'width': 5}})
      .write('caves/own.json', own)
      .write('caves/hall.json', _cavern(size: 210, height: 60))
      .write('biomes/skin.json', <String, dynamic>{'name': 'Skin', 'layers': <Json>[_of('calcite')]})
      .write('biomes/den.json', <String, dynamic>{
        'name': 'Den',
        'caves': caves,
        'layers': <Json>[_of('mud')],
        'hydrologyPolicy': water,
      });
  Future<CaveVolume> roomIn(Pack pack, int seed, [String biome = 'den']) => caveRoom(pack, noise, seed, biome, () => true);
  int columns(CaveVolume room, bool Function(int cell) counts) {
    int found = 0;
    for (int i = 0; i < CaveVolume.n * CaveVolume.n; i++) {
      for (int y = 0; y < CaveVolume.n; y++) {
        if (!counts(room.cells[y * CaveVolume.n * CaveVolume.n + i])) continue;
        found++;
        break;
      }
    }
    return found;
  }

  test('a room is cut by the first cavern of its biome that has no tunnels', () async {
    final Json own = _cavern();
    final Pack source = pack(own);
    final CaveVolume room = await roomIn(source, 7);
    final CaveVolume same = (await CaveVolume.carved(
        noise.cave(source, 'caves/own.json', own, 7),
        CavePosition('caves/own.json', x: room.x + CaveVolume.n ~/ 2, y: room.y + CaveVolume.n ~/ 2, z: room.z + CaveVolume.n ~/ 2),
        WorldHeight.read(source.read(source.dimension), source),
        () => true))!;
    expect(room.cells, same.cells);
    expect(room.labels, same.labels);
    expect(source.cavernOf('biomes/den.json')?.$1, 'caves/own.json');
    expect(pack(own, caves: <String>['galleries', 'fog']).cavernOf('biomes/den.json')?.$1, 'caves/galleries.json');
  });

  test('a cavern that reaches below the world is shown between its floor and its ceiling', () async {
    for (final int depth in <int>[-148, -400]) {
      final Pack source = pack(_cavern(size: 62, height: 14, coverage: .074)..['depth'] = _between(depth, 16));
      final CaveScene scene = (await CaveBuild.of(source, noise, 1337, null, () => true, home: (biome: 'den', region: ''))).dress();
      final List<int> open = <int>[
        for (int y = 0; y < CaveScene.size; y++)
          Iterable<int>.generate(CaveScene.size * CaveScene.size).where((int i) => scene.block(i % CaveScene.size, y, i ~/ CaveScene.size) == 'minecraft:air').length,
      ];
      expect(open.first, 0, reason: 'from $depth the floor lies under the room');
      expect(open.where((int count) => count > 0).length, greaterThanOrEqualTo(12), reason: '$depth');
      expect(scene.roof, inInclusiveRange(open.indexWhere((int count) => count > 0) + 4, open.lastIndexWhere((int count) => count > 0)));
    }
  });

  test('a biome without a cavern gets the room that any biome fits in', () async {
    final CaveVolume stage = caveStage(7);
    for (final List<String> caves in <List<String>>[<String>[], <String>['fog'], <String>['missing']]) {
      expect((await roomIn(pack(_cavern(), caves: caves), 7)).cells, stage.cells, reason: '$caves');
    }
    expect((await roomIn(hills, 7, 'nowhere')).cells, stage.cells);
    expect((await roomIn(pack(_cavern(coverage: 0)), 7)).cells, stage.cells);
  });

  test('small, wide, low and high caverns show pillars and most of a floor over solid rock', () async {
    const int n = CaveVolume.n;
    for (final (int size, int height, int spacing, int terraces) in <(int, int, int, int)>[
      (44, 24, 13, 0),
      (46, 24, 9, 0),
      (66, 34, 13, 0),
      (62, 48, 19, 0),
      (88, 40, 20, 6),
      (104, 28, 27, 9),
      (210, 90, 38, 11),
    ]) {
      for (final int seed in <int>[7, 1337]) {
        final CaveVolume room = await roomIn(pack(_cavern(size: size, height: height, spacing: spacing, terraces: terraces)), seed);
        final String reason = '$size x $height with seed $seed';
        expect(columns(room, (int cell) => cell == CaveCell.pillar.index), greaterThan(12), reason: reason);
        expect(columns(room, (int cell) => cell != CaveCell.rock.index), greaterThan(n * n * .35), reason: reason);
        int open(Iterable<int> cells) => cells.where((int cell) => room.cells[cell] != CaveCell.rock.index).length;
        Iterable<int> faces(int at) => <int>[
              for (int y = 0; y < n; y++)
                for (int i = 0; i < n; i++) ...<int>[CaveVolume.index(at, y, i), CaveVolume.index(i, y, at)],
            ];
        final int front = open(faces(n - 1)), back = open(faces(0));
        // The rooms of a small cavern lie too close for a view of only one, and
        // the walls of the largest are farther apart than the picture is wide.
        expect(front, greaterThan(300), reason: reason);
        if (size > 60 && size < 150) expect(back * 8, lessThan(front), reason: reason);
        expect(open(Iterable<int>.generate(n * n * 6)), 0, reason: reason);
      }
    }
  });

  test('the walls, the skin of the pillars, the pool and the crevasse are in the room', () async {
    Future<Set<String>> blocks(Json own, {num chance = .01}) async {
      final Json water = <String, dynamic>{
        'cavePools': <String, dynamic>{'density': chance, 'cut': 1, 'rim': _of('tuff')},
        'crevasses': <String, dynamic>{'chance': chance, 'lid': _of('brittle_ice')},
      };
      final CaveScene scene = (await CaveBuild.of(pack(own, water: water), noise, 7, null, () => true, home: (biome: 'den', region: ''))).dress();
      return <String>{for (final int id in scene.blocks) scene.palette[id].split('[').first};
    }

    const Set<String> wet = <String>{'minecraft:water', 'minecraft:tuff', 'minecraft:brittle_ice'};
    for (final Json own in <Json>[_cavern(), _cavern(size: 88, height: 40, terraces: 6), _cavern(size: 44, height: 24)]) {
      expect(await blocks(own), containsAll(<String>{'minecraft:mud', 'minecraft:calcite', ...wet}));
    }
    expect((await blocks(_cavern(), chance: 0)).intersection(wet), isEmpty);
    expect(await blocks(<String, dynamic>{..._cavern(), 'biome': 'skin'}), contains('minecraft:mud'));
  });
}
