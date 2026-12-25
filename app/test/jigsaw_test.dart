import 'dart:typed_data';

import 'package:iris_studio/block_cut.dart';
import 'package:iris_studio/bundle_io.dart';
import 'package:iris_studio/atlas.dart';
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/iob.dart';
import 'package:iris_studio/jigsaw.dart';
import 'package:iris_studio/jigsaw_kits.dart';
import 'package:iris_studio/landscapes.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/preview.dart';
import 'package:iris_studio/resources.dart';
import 'package:iris_studio/schema.dart';
import 'package:test/test.dart';

void main() {
  final pack =
      (Creation(Foundation.blank)
            ..name = 'Ruins'
            ..key = 'ruins')
          .build();
  final built = pack.insertKit(
    'ruins',
    jigsawTemplates[2],
    parent: pack.dimension,
  );
  final structure = built.read('structures/ruins.json');
  final graph = JigGraph(built);
  test('a turned piece takes along its contents, its rails and its signs', () {
    final Uint8List inside = Uint8List.fromList(<int>[1, 2]);
    final Model piece = Model()
      ..voxels.addAll(const <Voxel>[
        (x: 2, y: 0, z: 0, block: 'minecraft:chest[facing=north]'),
        (x: 0, y: 0, z: 1, block: 'minecraft:rail[shape=south_east]'),
        (x: 0, y: 1, z: 0, block: 'minecraft:oak_sign[rotation=14]'),
        (x: 0, y: 0, z: 3, block: 'minecraft:oak_fence[east=true,north=false]'),
      ])
      ..tiles.add((x: 2, y: 0, z: 0, data: inside));
    JigStep step(int height) =>
        JigStep('PLACE', 'piece', '', placement: JigPlacement('piece', (x: 10, y: height, z: 0), 1, model: piece));
    final Model model = JigReplay(<JigStep>[step(0), step(9)], 'PLACED').model(pack, 1, roof: 8);
    expect(model.voxels, const <Voxel>[
      (x: 10, y: 0, z: 2, block: 'minecraft:chest[facing=east]'),
      (x: 9, y: 0, z: 0, block: 'minecraft:rail[shape=south_west]'),
      (x: 10, y: 1, z: 0, block: 'minecraft:oak_sign[rotation=2]'),
      (x: 7, y: 0, z: 0, block: 'minecraft:oak_fence[south=true,east=false]'),
    ]);
    expect(model.tiles, <BlockTile>[(x: 10, y: 0, z: 2, data: inside)]);
  });

  test('V2 object writes signed coordinates, explicit air, and tile count', () {
    const a = (x: -2, y: 1, z: 0, block: 'minecraft:oak_log[axis=x]');
    const b = (x: 1, y: 0, z: 0, block: 'minecraft:air');
    final bytes = encodeFixedObject(4, 3, 1, [a, b]);
    final obj = FixedObject.read(bytes);
    expect((obj.width, obj.height, obj.depth, obj.tiles), (4, 3, 1, 0));
    expect(obj.model.voxels, [a]);
    expect(() => encodeFixedObject(4, 3, 1, [a, a]), throwsFormatException);
    expect(() => encodeFixedObject(2, 3, 1, [a]), throwsFormatException);
    expect(() => encodeFixedObject(0, 2, 2, []), throwsFormatException);
  });

  test('each kit of a new pack shows its own building between the structures of its regions', () {
    final LandscapeCatalog catalog = LandscapeCatalog(repositoryBundle('..', 'landscapes'));
    const Map<String, String> names = <String, String>{
      'Basic dungeon': 'Entry hall',
      'Branching tunnels': 'Shaft',
      'Modular settlement': 'Village square',
    };
    int crowded = 0;
    for (final Foundation base in Foundation.values) {
      for (final String kit in jigsawTemplates) {
        final Pack world = (Creation(base, catalog: catalog)
              ..name = 'Kits'
              ..key = 'kits'
              ..kit = kit)
            .build();
        crowded += world.files.keys.where((String file) => file.startsWith('structures/')).length > 1 ? 1 : 0;
        final JigReplay trace = JigGraph(world).sketch(world.read(world.placedKit), 1);
        final JigStep first = trace.steps[trace.placed.first];
        expect(world.read(first.path!)['displayName'], names[kit], reason: '${base.title}, $kit');
      }
    }
    expect(crowded, greaterThan(0));
  });

  test('a kit is an atomic, portable set of linked resources', () {
    final inspector = PackInspector(
      Schemas(repositoryBundle('..', 'iris/editor')),
    );
    for (final (i, s) in jigsawTemplates.indexed) {
      final source = pack.insertKit('route/$i', s, parent: pack.dimension);
      final copy = Pack.unzip(source.zip());
      final placement = copy.read(pack.dimension)['structures'].single;
      expect(placement['anchor'], i == 2 ? 'SURFACE' : 'HEIGHT_BAND');
      expect(placement['structures'], ['route/$i']);
      final map = JigGraph(copy);
      final paths = map.closure('route/$i/entrance');
      expect(
        paths.toSet(),
        copy.files.keys.where((k) => k.startsWith('jigsaw-')).toSet(),
      );
      for (final file in paths.where((f) => f.startsWith('jigsaw-pieces/'))) {
        final p = map.piece(loadKey(file))!;
        expect(p.sockets, isNotEmpty);
        expect(p.sockets.every((c) => c.issue(p.size) == null), isTrue);
        expect(
          FixedObject.read(copy.files['objects/${p.object}.iob']!).model.voxels,
          isNotEmpty,
        );
      }
      expect(inspector.index(copy).errors, isEmpty);
      expect(() => source.insertKit('route/$i', s), throwsFormatException);
    }
    expect(
      () => pack.insertKit('../bad', jigsawTemplates.first),
      throwsFormatException,
    );
    final extra = built.placeKit('ruins', pack.dimension);
    expect(
      extra.read(pack.dimension)['structures'].last['placementId'],
      'ruins-2',
    );
    expect(
      () => built.placeKit('ruins', pack.dimension, spacing: 4),
      throwsFormatException,
    );
    expect(pack.read(pack.dimension)['structures'], isNull);
  });
  test(
    'connector matching preserves case, whitespace, joint and orientation',
    () {
      final owner = graph.piece('ruins/start')!;
      final src = owner.sockets.first;
      JigSocket other(Json patch) => JigSocket({...src.raw, ...patch}, 1);
      final (x, y) = owner.projection.location(src.position);
      expect(owner.hit(x, y), src.index);
      expect(owner.hit(.5, .5), isNull);
      final model = FixedObject.read(built.files['objects/ruins/start.iob']!)
          .model;
      expect(owner.outline(model, 0).rgba, isNotEmpty);
      expect(src.fits(other({}), 2), isTrue);
      expect(src.fits(other({}), 0), isFalse);
      expect(src.fits(other({'name': 'iris:Door'}), 2), isFalse);
      expect(src.fits(other({'channel': ' '}), 2), isFalse);
      expect(src.fits(other({'name': 'iris:door '}), 2), isFalse);
      expect(src.fits(other({'top': directions[5]}), 2), isFalse);
      expect(
        other({'joint': 'ROLLABLE'}).fits(other({'top': directions[5]}), 2),
        isTrue,
      );
      expect(
        other({
          'position': {'x': -1},
        }).issue(owner.size),
        contains('outside'),
      );
      final up = other({'direction': directions[4], 'top': directions[0]});
      final down = other({'direction': directions[5], 'top': directions[1]});
      expect(up.fits(down, 3), isTrue);
      expect(up.fits(down, 0), isFalse);
      expect(graph.candidates(owner, src).map((v) => v.pool).toSet(), {
        'ruins/paths',
        'ruins/caps',
      });
      expect(
        graph.candidates(owner, src).every((v) => v.issue == null),
        isTrue,
      );
    },
  );
  test(
    'physical matching records rotations and terminates on fallback cycles',
    () {
      final data = built.write('jigsaw-pools/ruins/caps.json', {
        'pieces': [
          {'empty': true},
        ],
        'fallback': 'ruins/paths',
      });
      final source = JigGraph(data);
      final piece = source.piece('ruins/start')!;
      final matches = source.candidates(piece, piece.sockets[1]).toList();
      expect(matches.first.degrees, 90);
      expect(matches.last.issue, contains('Fallback loop'));
      expect(matches[matches.length - 2].issue, 'Ends branch');
      expect(source.closure('ruins/entrance'), hasLength(8));
    },
  );
  test(
    'sketch has deterministic, collision-free placements and stable picks',
    () {
      final first = graph.sketch(structure, 42),
          again = graph.sketch(structure, 42);
      expect(first.placed.length, greaterThan(2));
      expect(
        first.steps.map((s) => (s.action, s.key, s.reason, s.bounds?.caption)),
        again.steps.map((s) => (s.action, s.key, s.reason, s.bounds?.caption)),
      );
      final boxes = <JigBox>[];
      for (final i in first.placed) {
        final s = first.steps[i], b = s.bounds!;
        expect(boxes.any(b.intersects), isFalse);
        boxes.add(b);
        final (u, v) = first.map.location(s.placement!.point);
        expect(first.pick(u, v, first.steps.length - 1), i);
        expect(first.pick(u, v, i - 1), isNull);
      }
      expect(first.seek(first.steps.length - 1, 'PLACE'), 0);
      expect(first.draw(0).rgba, isNotEmpty);
      expect(first.model(built, 0, roof: -4).voxels, isEmpty);
      expect(first.model(built, 0).voxels, isNotEmpty);
      expect(
        graph.sketch({'startPool': 'missing'}, 1).diagnostics.single,
        contains('start pool'),
      );
      final empty = JigGraph(
        built.write('jigsaw-pools/ruins/paths.json', {
          'pieces': [
            {'empty': true},
          ],
        }),
      );
      expect(empty.sketch(structure, 42).placed, [0]);
    },
  );
}
