import 'dart:typed_data';

import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/bundle_io.dart';
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/host.dart';
import 'package:iris_studio/landscapes.dart';
import 'package:iris_studio/noise.dart';
import 'package:iris_studio/opening.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/pixels.dart';
import 'package:iris_studio/sketches.dart';
import 'package:test/test.dart';

void main() {
  final LandscapeCatalog catalog = LandscapeCatalog(repositoryBundle('..', 'landscapes'));

  group('a painted map', () {
    final Pack pack = Creation(Foundation.standard, catalog: catalog).sketch();
    const List<String> land = <String>['starter', 'swamp/marsh', 'coast/shore'];

    /// The ocean, apart from the samples that [biome] names.
    WorldMap paint(String? Function(int rx, int rz, int sample) biome) {
      final int size = nearbyLand.size;
      final ByteData labels = ByteData(size * size * 2);
      final int side = 512 ~/ nearbyLand.scale, half = size ~/ side ~/ 2;
      for (int z = 0; z < size; z++) {
        for (int x = 0; x < size; x++) {
          final String? name = biome(x ~/ side - half, z ~/ side - half, (z % side * side + x % side) ~/ (side * side ~/ 16));
          labels.setInt16((z * size + x) * 2, name == null ? 0 : 1 + land.indexOf(name));
        }
      }
      return WorldMap(nearbyLand, Pixels(1, 1), labels, <int, MapSubject>{
        for (final (int i, String key) in <String>['coast/sea', ...land].indexed) i: MapSubject(i, 0, 'biomes/$key.json', key),
      });
    }

    test('of nothing but water or one biome opens at the origin', () {
      expect(openingRegion(pack, paint((int rx, int rz, int sample) => null)), (0, 0));
      expect(openingRegion(pack, paint((int rx, int rz, int sample) => 'starter')), (0, 0));
    });
    test('opens at the nearest region with land and three biomes', () {
      String? varied(int sample) => sample < 8 ? land[sample % 3] : null;
      expect(
        openingRegion(
          pack,
          paint((int rx, int rz, int sample) => switch ((rx, rz)) {
            (-1, 0) => 'starter',
            (1, -1) || (2, 2) => varied(sample),
            (0, 1) => sample < 6 ? land[sample % 3] : null,
            _ => null,
          }),
        ),
        (1, -1),
      );
      expect(openingRegion(pack, paint((int rx, int rz, int sample) => varied(sample))), (0, 0));
    });
  });

  test('every foundation opens on land with several biomes', () async {
    final LocalSketches sketches = LocalSketches(NoiseAtlas(repositoryBundle('..', 'iris/noise')));
    for (final Foundation base in Foundation.values.skip(1)) {
      final Pack pack = Creation(base, catalog: catalog).sketch();
      for (final int seed in <int>[1337, 1, -90210, 445566]) {
        final (int rx, int rz) = openingRegion(pack, await sketches.map(pack, seed, nearbyLand, overrides: const <String, Json>{}).result);
        final WorldMap map = await sketches
            .map(pack, seed, MapRequest('BIOME', size: 64, scale: 8, x: rx * 512 + 256, z: rz * 512 + 256, water: false))
            .result;
        final List<Share> shares = <Share>[
          for (final Share share in map.shares)
            if (!share.subject.path.contains(RegExp('/sea/|/sea.json|ocean|submerged'))) share,
        ];
        final String reason = '${base.title} $seed: $rx, $rz';
        expect(shares.length, greaterThanOrEqualTo(3), reason: reason);
        expect(shares.fold<double>(0, (double sum, Share share) => sum + share.fraction), greaterThan(.3), reason: reason);
        expect(rx.abs() < 4 && rz.abs() < 4, isTrue, reason: reason);
      }
    }
  });
}
