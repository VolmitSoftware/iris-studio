import 'dart:typed_data';

import 'package:image/image.dart' as im;
import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/caves.dart';
import 'package:iris_studio/iris_options.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/pixels.dart';
import 'package:iris_studio/creation.dart';
import 'package:test/test.dart';

void main() {
  const shape = 'caves/forest/halls.json', profile = 'caves/base.json';
  final pack =
      (Creation(Foundation.blank)
            ..key = 'hills'
            ..name = 'Hills')
          .build()
          .write(shape, caveTemplates['Pillar halls']!)
          .write(profile, caveTemplates['Noise network']!);
  test('a cave from Iris drops the biomes of the region map and keeps its own', () {
    final CaveVolume cave = CaveVolume(1, 2, 3, '7', <String>['', 'map', 'own', 'skin'], exact: true);
    for (int i = 0; i < 4; i++) {
      cave.cells[i] = CaveCell.open.index;
      cave.labels[i] = i;
    }
    final CaveVolume painted = cave.painted(<String, dynamic>{
      'biome': 'own',
      'cavern': <String, dynamic>{
        'pillars': <String, dynamic>{'biome': 'skin'},
      },
    });
    expect(<String>[for (int i = 0; i < 4; i++) painted.biomes[painted.labels[i]]], <String>['', '', 'own', 'skin']);
    expect((painted.x, painted.y, painted.z, painted.exact), (1, 2, 3, true));
    expect(painted.cells, cave.cells);
    expect(cave.painted(const <String, dynamic>{}).labels.every((int label) => label == 0), isTrue);
  });

  test(
    'assignments are idempotent and only dimensions get the carving switch',
    () {
      for (final host in [
        pack.dimension,
        'regions/starter.json',
        'biomes/starter.json',
      ]) {
        final next = pack
            .placeCave(shape, host)
            .placeCave(shape, host, mode: 'REPLACE');
        expect(next.read(host)['caves'], ['forest/halls']);
        expect(next.read(host)['caveMode'], 'REPLACE');
        expect(
          next.read(host)['carvingEnabled'],
          host == pack.dimension ? true : null,
        );
        expect(pack.read(host)['caves'], isNull);
        expect(next.placeCave(profile, host).read(host)['caves'], [
          'forest/halls',
          'base',
        ]);
      }
      expect(() => pack.placeCave(shape, profile), throwsFormatException);
      expect(
        () => pack.placeCave(shape, pack.dimension, mode: 'OFF'),
        throwsFormatException,
      );
      expect(
        () => pack.placeCave('caves/gone.json', pack.dimension),
        throwsFormatException,
      );
    },
  );
  test(
    'named profiles require exclusive selection and cannot contain shapes',
    () {
      for (final inline in [
        {'enabled': true},
        {'enabled': false},
        'snippet/cave-profile/base',
      ]) {
        final next = pack.write(pack.dimension, {
          ...pack.read(pack.dimension),
          'caveProfile': inline,
        });
        expect(
          () => next.placeCave(profile, pack.dimension),
          throwsFormatException,
        );
      }
      final next = pack
          .placeCave(profile, pack.dimension)
          .write('caves/b.json', pack.read(profile));
      expect(
        () => next.placeCave('caves/b.json', pack.dimension),
        throwsFormatException,
      );
      for (final doc in [
        {
          'noise': {'enabled': false},
        },
        {...pack.read(profile), ...pack.read(shape)},
        {
          'depth': {'min': 2, 'max': 4},
        },
      ]) {
        expect(
          () => pack.write(shape, doc).placeCave(shape, pack.dimension),
          throwsFormatException,
        );
      }
    },
  );
  test('a named noise profile may name the biome that it paints', () {
    final Pack painted = pack.write(profile, <String, dynamic>{...pack.read(profile), 'biome': 'den'});
    expect(painted.placeCave(profile, pack.dimension).read(pack.dimension)['caves'], <String>['base']);
    expect(() => pack.write(profile, <String, dynamic>{...pack.read(profile), 'priority': 2}).placeCave(profile, pack.dimension),
        throwsFormatException);
  });

  test('a sample is taken around the middle of what the cave can reach', () {
    final WorldHeight world = WorldHeight.read(const <String, dynamic>{
      'dimensionHeight': <String, dynamic>{'min': -256, 'max': 512},
      'fluidHeight': 306,
    });
    final int ground = sketchGround(world);
    int middle(Json design) => caveMiddle(design, world);
    Json between(int min, int max) => <String, dynamic>{'min': min, 'max': max};
    expect(middle(<String, dynamic>{'noise': <String, dynamic>{'verticalRange': between(282, 700)}}), ((26 + ground) / 2).round());
    expect(middle(<String, dynamic>{'cavern': <String, dynamic>{}}), ((ground - 256) / 2).round());
    expect(middle(<String, dynamic>{'cavern': <String, dynamic>{}, 'depth': between(-40, 200)}), 80);
  });

  test('the nearest noise and every shape cut a place and the strongest shape comes last', () {
    Json shaped([int? priority]) => <String, dynamic>{'cavern': <String, dynamic>{}, 'priority': ?priority};
    Json noisy(num weight) => <String, dynamic>{'noise': <String, dynamic>{'enabled': true, 'baseWeight': weight}};
    Pack hosts({Json region = const <String, dynamic>{}, Json biome = const <String, dynamic>{}}) => pack
        .write('caves/low.json', shaped())
        .write('caves/twin.json', shaped())
        .write('caves/strong.json', shaped(9))
        .write('caves/wide.json', noisy(1))
        .write('caves/near.json', <String, dynamic>{...noisy(2), 'biome': 'den'})
        .write(pack.dimension, <String, dynamic>{'caves': <String>['wide', 'strong', 'low']})
        .write('regions/deep.json', region)
        .write('biomes/den.json', biome);
    List<String> cut(Pack source) => <String>[
          for (final (String path, Json _) in source.cavesUnder(<String>[pack.dimension, 'regions/deep.json', 'biomes/gone.json', 'biomes/den.json'])) path,
        ];
    expect(cut(hosts()), <String>['caves/wide.json', 'caves/low.json', 'caves/strong.json']);
    expect(cut(hosts(biome: <String, dynamic>{'caves': <String>['near', 'twin', 'gone']})),
        <String>['caves/near.json', 'caves/twin.json', 'caves/low.json', 'caves/strong.json']);
    expect(cut(hosts(region: <String, dynamic>{'caveMode': 'REPLACE', 'caves': <String>['twin']})), <String>['caves/wide.json', 'caves/twin.json']);
    expect(cut(hosts(region: <String, dynamic>{'caveMode': 'DISABLE', 'caves': <String>['twin']})), <String>['caves/wide.json']);
    expect(cut(hosts(region: <String, dynamic>{'caveProfile': <String, dynamic>{'enabled': true}})).first, 'regions/deep.json');
    expect(cut(hosts(region: <String, dynamic>{'caveProfile': <String, dynamic>{'enabled': false}})).first, 'caves/wide.json');
  });

  test(
    'all cave templates have visible geometry and reproducible ranged values',
    () {
      final dim = pack.read(pack.dimension);
      for (final e in caveTemplates.entries) {
        final cave = caveSketch(e.value, dim, const CavePosition(null), 1337);
        expect(cave.counts[0], lessThan(CaveVolume.total), reason: e.key);
        if (e.key == 'Flooded chambers') expect(cave.counts[3], isPositive);
        if (e.key == 'Magma tubes') expect(cave.counts[4], isPositive);
        if (e.key == 'Noise network') expect(cave.density, isNotNull);
      }
      final doc = pack.read(shape);
      final a = caveSketch(doc, dim, const CavePosition(null), 22);
      expect(caveSketch(doc, dim, const CavePosition(null), 22).cells, a.cells);
      doc['cavern']['pillars']['thickness'] = 1;
      expect(
        caveSketch(doc, dim, const CavePosition(null), 22).counts[2],
        lessThan(a.counts[2]),
      );
    },
  );
  test('the templates show most of the pillar forms Iris has', () {
    final Set<String> shapes = <String>{
      for (final Json cave in caveTemplates.values)
        for (final Json form in cave['cavern']?['pillars']?['forms'] ?? const <Json>[]) '${form['shape']}',
    };
    expect(IrisEnums.CavePillarShape, containsAll(shapes));
    expect(shapes.length, greaterThan(IrisEnums.CavePillarShape.length * .8));
  });
  test(
    'the binary preview preserves axes, labels, density and signed seeds',
    () {
      final bytes = Uint8List(CaveVolume.total * 7);
      final info = {
        'origin': [-56, -12, 89],
        'size': 64,
        'density': true,
        'seed': '-9223372036854775808',
        'biomes': ['forest'],
      };
      final data = ByteData.sublistView(bytes);
      final offset = 7 * CaveVolume.index(19, 22, 37);
      data.setUint8(offset, 3);
      data.setUint16(offset + 1, 1);
      data.setFloat32(offset + 3, -.25);
      final cave = CaveVolume.decode(bytes, info);
      expect(cave.exact, isTrue);
      expect(cave.seed, info['seed']);
      final text = cave.describe(CavePlane.x, 19, 41, 37);
      expect(text, contains('X -37   Y 10   Z 126'));
      expect(text, contains('Water   ·   forest   ·   Density -0.250'));
      expect(cave.describe(CavePlane.z, 37, 41, 19), text);
      expect(cave.describe(CavePlane.top, 19, 37, 22), text);
      expect(
        () => CaveVolume.decode(Uint8List(0), info),
        throwsFormatException,
      );
      data.setUint16(offset + 1, 2);
      expect(() => CaveVolume.decode(bytes, info), throwsFormatException);
      data.setUint16(offset + 1, 0);
      data.setUint8(offset, 255);
      expect(() => CaveVolume.decode(bytes, info), throwsFormatException);
    },
  );
  test('difference rendering distinguishes removed, added and shared air', () {
    final a = CaveVolume(0, 0, 0, '1', ['']),
        b = CaveVolume(0, 0, 0, '2', ['']);
    a.cells.setAll(0, [1, 0, 4, 2]);
    b.cells.setAll(0, [0, 1, 3, 0]);
    final canvas = im.decodePng(
      a.render(CavePlane.top, 0, channel: 'Difference', other: b).png(),
    )!;
    for (final (i, color) in [
      CaveCell.pillar,
      CaveCell.rejected,
      CaveCell.open,
      CaveCell.rock,
    ].indexed) {
      final p = canvas.getPixel(i * 8, 0);
      expect(p.r * 65536 + p.g * 256 + p.b, color.rgb);
    }
    expect(a.render(CavePlane.cutaway, 0, turn: 1).width, 520);
    final Pixels slice = a.render(CavePlane.top, 0, channel: 'Difference', other: b);
    for (int i = 0; i < slice.rgba.length; i++) {
      expect(slice.rgba[i], slice.rgba[(i ~/ 512 & ~7) * 512 + (i % 512 & ~7)]);
    }
  });
  group('fluid pockets', () {
    final Json dim = pack.read(pack.dimension);
    CaveVolume wet(Json extra, {int y = -10}) => caveSketch(<String, dynamic>{
          'depth': <String, dynamic>{'min': -48, 'max': 60},
          'allowFluid': true,
          'fluid': 'WATER',
          'fluidLevel': 20,
          'allowLava': false,
          'cavern': <String, dynamic>{'size': 90, 'height': 60, 'coverage': .6},
          ...extra,
        }, dim, CavePosition(null, y: y), 4);

    test('leave most of a wet cave dry and stay under the fluid level', () {
      final CaveVolume cave = wet(<String, dynamic>{'fluidRequiresFloor': false});
      final int water = cave.counts[CaveCell.water.index], open = cave.counts[CaveCell.open.index];
      expect(water, isPositive);
      expect(water, lessThan(open));
      for (int i = 0; i < CaveVolume.total; i++) {
        if (cave.cells[i] == CaveCell.water.index) expect(cave.y + i ~/ 4096, lessThanOrEqualTo(20));
      }
    });
    test('keep their distance from the ground', () {
      final CaveVolume cave = wet(<String, dynamic>{'fluidRequiresFloor': false, 'fluidMinDepthBelowSurface': 1024});
      expect(cave.counts[CaveCell.water.index], 0);
    });
    test('need a small basin where a floor is required', () {
      final CaveVolume cave = wet(<String, dynamic>{});
      expect(cave.counts[CaveCell.rejected.index], isPositive);
      for (int i = 4096; i < CaveVolume.total; i++) {
        if (cave.cells[i] == CaveCell.water.index) {
          expect(cave.cells[i - 4096], anyOf(CaveCell.rock.index, CaveCell.pillar.index));
        }
      }
    });
  });

  test('terraces give a cavern level ground and leave its ceiling alone', () {
    final Json dim = pack.read(pack.dimension);
    CaveVolume hall(int terraces) => caveSketch(<String, dynamic>{
          'depth': <String, dynamic>{'min': -48, 'max': 60},
          'cavern': <String, dynamic>{'size': 90, 'height': 40, 'coverage': .4, 'terraces': terraces},
        }, dim, const CavePosition(null), 4);
    (Map<int, int>, List<int>) edges(CaveVolume cave) {
      final Map<int, int> floors = <int, int>{};
      final List<int> ceilings = <int>[];
      for (int column = 0; column < 4096; column++) {
        for (int y = 1; y < 63; y++) {
          final bool open = cave.cells[y * 4096 + column] == 1;
          if (open && cave.cells[(y - 1) * 4096 + column] == 0) floors.update(cave.y + y, (int n) => n + 1, ifAbsent: () => 1);
          if (open && cave.cells[(y + 1) * 4096 + column] == 0) ceilings.add(cave.y + y);
        }
      }
      return (floors, ceilings);
    }

    // The share of the floor on the three heights that hold most of it.
    double level(Map<int, int> floors) {
      final List<int> sizes = floors.values.toList()..sort();
      return sizes.reversed.take(3).fold<int>(0, (int a, int b) => a + b) / sizes.fold<int>(0, (int a, int b) => a + b);
    }

    final (Map<int, int> smooth, List<int> above) = edges(hall(0));
    final (Map<int, int> stepped, List<int> kept) = edges(hall(8));
    expect(level(stepped), greaterThan(level(smooth) * 1.3));
    expect(kept.length, closeTo(above.length, above.length * .2));
  });
}
