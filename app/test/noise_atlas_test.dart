import 'dart:async';
import 'dart:typed_data';

import 'package:iris_studio/bundle_io.dart';
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/host.dart' show NoiseRequest;
import 'package:iris_studio/iris_data.dart' show NoiseStyle;
import 'package:iris_studio/live_noise.dart';
import 'package:iris_studio/noise.dart';
import 'package:iris_studio/noise_grid.dart';
import 'package:iris_studio/noise_atlas.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/pack_kinds.dart';
import 'package:iris_studio/pixels.dart';
import 'package:iris_studio/resources.dart';
import 'package:iris_studio/schema.dart';
import 'package:iris_studio/sketches.dart';
import 'package:test/test.dart';

void main() {
  final Schemas schemas = Schemas(repositoryBundle('..', 'iris/editor'));
  final List<NoiseStyle> styles = schemas.values.noiseStyles;
  final Map<String, Uint8List> tiles = repositoryBundle('..', 'iris/noise');
  final PackInspector inspector = PackInspector(schemas);
  Pack example() => (Creation(Foundation.overworld)
        ..key = 'field'
        ..name = 'Field')
      .build()
      .write('generators/hills/low.json', <String, dynamic>{'composite': <dynamic>[]})
      .write('expressions/rings.json', <String, dynamic>{'expression': '0.5'});
  NoiseWall wallOf(Pack pack) => NoiseWall(styles, inspector.index(pack).names);

  group('the list', () {
    test('holds every style of Iris and every generator and expression of the pack', () {
      final Pack pack = example();
      final NoiseWall wall = wallOf(pack);
      final Iterable<WallPicture> files = wall.pictures.where((WallPicture p) => p.file != null);
      expect(files.map((WallPicture p) => p.file), <String>[
        ...inspector.index(pack).names.sorted(PackKind.terrain),
        'expressions/rings.json',
      ]);
      expect(files.map((WallPicture p) => p.name), containsAll(<String>['Terrain', 'Low', 'Rings']));
      expect(
        wall.pictures.where((WallPicture p) => p.file == null).map((WallPicture p) => p.key),
        unorderedEquals(styles.map((NoiseStyle style) => style.id)),
      );
      expect(wall.pictures.map((WallPicture p) => p.key).toSet(), hasLength(wall.pictures.length));
    });

    test('holds only the styles without a generator in the pack', () {
      final NoiseWall wall = wallOf(Pack('empty', const <String, Uint8List>{}));
      expect(wall.pictures, hasLength(styles.length));
      expect(wall.families.keys, isNot(contains('Terrain shapes')));
    });

    test('a generator with the name of a style is another picture', () {
      final NoiseWall wall = wallOf(Pack('one', <String, Uint8List>{}).write('generators/SIMPLEX.json', <String, dynamic>{}));
      expect(wall.find('simplex').take(2).map((WallPicture p) => p.file), <String?>['generators/SIMPLEX.json', null]);
      expect(wall['SIMPLEX']!.file, isNull);
      expect(wall['generators/SIMPLEX.json']!.family, PackKind.terrain.title);
    });
  });

  group('families', () {
    test('come from Iris, in its order, and stand together', () {
      final NoiseWall wall = wallOf(example());
      expect(wall.families.keys, <String>['Terrain shapes', 'Noise designs', ...<String>{for (final NoiseStyle s in styles) s.family}]);
      expect(wall.families.values.reduce((int a, int b) => a + b), wall.pictures.length);
      for (final String family in wall.families.keys) {
        final List<WallPicture> own = wall.find('', family: family);
        expect(own, hasLength(wall.families[family]!));
        final int at = wall.pictures.indexOf(own.first);
        expect(wall.pictures.sublist(at, at + own.length), own, reason: family);
      }
    });

    test('a search stays inside the family', () {
      final NoiseWall wall = wallOf(example());
      final List<WallPicture> found = wall.find('fractal', family: 'Simplex');
      expect(found, isNotEmpty);
      expect(found.every((WallPicture p) => p.family == 'Simplex' && p.key.contains('FRACTAL')), isTrue);
      expect(wall.find('fractal').length, greaterThan(found.length));
      expect(wall.find('no such noise'), isEmpty);
    });

    test('a family that is gone shows everything', () {
      final NoiseWall wall = wallOf(Pack('empty', const <String, Uint8List>{}));
      expect(wall.find('', family: 'Terrain shapes'), wall.pictures);
    });

    test('a search shows exact names first and finds words of the description', () {
      final NoiseWall wall = wallOf(example());
      expect(wall.find('perlin').first.key, 'PERLIN');
      final NoiseStyle described = styles.firstWhere((NoiseStyle s) => s.description.split(' ').length > 3);
      expect(wall.find(described.description).map((WallPicture p) => p.key), contains(described.id));
    });
  });

  test('columns fill the width and never hold more than they show', () {
    for (final double width in <double>[200, 374, 640, 1002, 1900]) {
      for (final double size in wallSizes) {
        final WallGrid grid = WallGrid(width, size, relief: false);
        expect(grid.columns, greaterThanOrEqualTo(1));
        expect(grid.columns * grid.card + (grid.columns - 1) * WallGrid.gap, closeTo(width, .01));
        if (grid.columns > 1) expect(grid.card, greaterThanOrEqualTo(size));
        expect(grid.rows(grid.columns + 1), 2);
        expect(grid.rows(0), 0);
        expect(WallGrid(width, size, relief: true).row, lessThan(grid.row));
      }
    }
  });

  test('a picture stays where it is when the columns change', () {
    final WallGrid wide = WallGrid(1000, 144, relief: false), slim = WallGrid(500, 144, relief: false);
    final double top = 3 * wide.row - 40;
    final int picture = 3 * wide.columns + 2;
    final double next = slim.follow(wide, top, picture);
    expect(picture ~/ slim.columns * slim.row - next, closeTo(40, 1e-6));
    expect(slim.follow(wide, 0, 1), 0);
    expect(slim.follow(slim, top, picture), closeTo(top, 1e-6));
  });

  test('a picture outside is scrolled to and one inside is left alone', () {
    final WallGrid grid = WallGrid(500, 144, relief: false);
    final double height = 2.5 * grid.row;
    expect(grid.reveal(grid.columns, 0, height), 0);
    expect(grid.reveal(0, 5 * grid.row, height), 0);
    final int far = 9 * grid.columns;
    final double top = grid.reveal(far, 0, height);
    expect(top, closeTo(10 * grid.row - height, 1e-6));
    expect(grid.reveal(far, top, height), top);
    expect(grid.first(top), 8 * grid.columns);
    expect(grid.reveal(far, 0, grid.row / 2), 9 * grid.row);
  });

  group('pictures', () {
    test('a style shows its Iris samples in the colors of the wall', () {
      final Uint8List tile = tiles['SIMPLEX']!;
      for (final NoiseColours colours in NoiseColours.values) {
        final Pixels picture = stylePicture(tile, colours);
        expect(picture.rgba, styleGrid(tile).image(colours: colours).rgba);
      }
    });

    test('relief has the shape that the wall leaves room for', () {
      final Pixels full = styleGrid(tiles['PERLIN']!).image(relief: true);
      expect(full.height / full.width, closeTo(WallGrid.reliefShape, .001));
      final Pixels half = halfSize(full);
      expect((half.width, half.height), (full.width ~/ 2, full.height ~/ 2));
    });

    test('half the size mixes four pixels and leaves the empty ones out', () {
      final Pixels full = Pixels(4, 2);
      full.rgba.setAll(0, <int>[
        0xff000000, 0xff0000ff, 0xffffffff, 0,
        0xff0000ff, 0xff000000, 0, 0,
      ]);
      expect(halfSize(full).rgba, <int>[0xff000080, 0x40ffffff]);
      expect(halfSize(Pixels(2, 2)).rgba, <int>[0]);
    });

    test('the shelf keeps the newest pictures up to its limit', () {
      final PictureShelf shelf = PictureShelf(3 * 16 * 4);
      for (int i = 0; i < 3; i++) {
        shelf.put(i, Pixels(4, 4));
      }
      expect(shelf.take(0), isNotNull);
      shelf.put(3, Pixels(4, 4));
      expect(shelf.take(1), isNull, reason: 'the one used longest ago');
      expect(<int>[0, 2, 3].every((int i) => shelf.take(i) != null), isTrue);
      expect(shelf.bytes, 3 * 16 * 4);
      shelf.put(3, Pixels(2, 2));
      expect(shelf.bytes, 2 * 16 * 4 + 4 * 4);
      shelf.clear();
      expect(shelf.bytes, 0);
    });

    test('a picture larger than the shelf is still handed out', () {
      final PictureShelf shelf = PictureShelf(8)..put('large', Pixels(4, 4));
      expect(shelf.take('large'), isNotNull);
      shelf.put('next', Pixels(4, 4));
      expect(shelf.take('large'), isNull);
    });
  });

  group('the queue', () {
    late PictureShelf shelf;
    late PictureQueue queue;
    late List<(Object, Completer<Pixels>)> started;
    late List<Object> cancelled, shown;
    void ask(Object owner, Object key) => queue.ask(owner, key, () {
      final Completer<Pixels> work = Completer<Pixels>();
      started.add((key, work));
      return SketchJob<Pixels>(work.future, () {
        cancelled.add(key);
        work.completeError(const SketchCancelled());
      });
    }, (Pixels? picture) => shown.add((key, picture != null)));
    void askAll(int count) {
      for (int i = 0; i < count; i++) {
        ask(i, i);
      }
    }

    Iterable<Object> running() => started.map(((Object, Completer<Pixels>) e) => e.$1);
    setUp(() {
      shelf = PictureShelf(1 << 20);
      queue = PictureQueue(shelf, lanes: 2);
      started = <(Object, Completer<Pixels>)>[];
      cancelled = <Object>[];
      shown = <Object>[];
    });

    test('draws a few at a time, in order', () async {
      askAll(4);
      expect(running(), <Object>[0, 1]);
      started[0].$2.complete(Pixels(2, 2));
      await pumpEventQueue();
      expect(running(), <Object>[0, 1, 2]);
      expect(shown, <Object>[(0, true)]);
      expect(shelf.take(0), isNotNull);
    });

    test('what scrolls away is not drawn', () async {
      askAll(4);
      queue
        ..drop(2)
        ..drop(0);
      expect(cancelled, <Object>[0]);
      await pumpEventQueue();
      expect(running(), <Object>[0, 1, 3]);
      expect(shown, isEmpty);
      queue.drop(3);
      queue.drop(1);
      await pumpEventQueue();
      expect(queue.idle, isTrue);
    });

    test('a new question replaces the one before', () async {
      ask('card', 'terrain');
      ask('card', 'signed');
      expect(cancelled, <Object>['terrain']);
      await pumpEventQueue();
      started.last.$2.complete(Pixels(2, 2));
      await pumpEventQueue();
      expect(shown, <Object>[('signed', true)]);
    });

    test('a failure is told and does not stop the others', () async {
      askAll(3);
      started[0].$2.completeError(const FormatException('No sketch'));
      await pumpEventQueue();
      expect(shown, <Object>[(0, false)]);
      expect(running(), <Object>[0, 1, 2]);
    });
  });

  group('a style on trial', () {
    test('is one layer that names only what differs from Iris', () {
      expect(StyleTrial('SIMPLEX').layer, <String, dynamic>{
        'style': <String, dynamic>{'style': 'SIMPLEX'},
      });
      final StyleTrial trial = StyleTrial('SIMPLEX')
        ..zoom = 2.5
        ..exponent = 3
        ..octaves = 4
        ..seed = 12;
      expect(trial.layer, <String, dynamic>{
        'style': <String, dynamic>{'style': 'SIMPLEX', 'zoom': 2.5, 'exponent': 3.0},
        'octaves': 4,
        'seed': 12,
      });
    });

    test('is sampled as the generator it would become', () {
      final NoiseAtlas atlas = NoiseAtlas(tiles);
      NoiseGrid sample(StyleTrial trial) => NoiseSketch(trial.pack('field'), atlas, 1337)
          .sample(NoiseRequest(StyleTrial.path, size: 32));
      final NoiseGrid plain = sample(StyleTrial('CELLULAR'));
      expect(plain.min, lessThan(plain.max));
      for (final void Function(StyleTrial) change in <void Function(StyleTrial)>[
        (StyleTrial t) => t.zoom = 3,
        (StyleTrial t) => t.exponent = 2,
        (StyleTrial t) => t.octaves = 3,
        (StyleTrial t) => t.seed = 5,
      ]) {
        final StyleTrial trial = StyleTrial('CELLULAR');
        change(trial);
        expect(sample(trial).data, isNot(plain.data));
      }
    });

    test('starts as the picture on the wall', () {
      final NoiseAtlas atlas = NoiseAtlas(tiles);
      for (final String style in <String>['CELLULAR', 'CELLULAR_STARCAST_6', 'HEXAGON']) {
        final StyleTrial trial = StyleTrial(style);
        final Uint8List tile = tiles[style]!;
        final NoiseGrid shown = NoiseSketch(trial.pack('field'), atlas, StyleTrial.middle(tile.length))
            .sample(const NoiseRequest(StyleTrial.path, size: 160));
        expect(<int>[for (final double v in shown.data) (v * 255).round()], tile, reason: style);
      }
    });

    test('the same settings keep the same pack, so nothing is sampled twice', () {
      final StyleTrial trial = StyleTrial('SIMPLEX');
      final Pack first = trial.pack('field');
      expect(trial.pack('field'), same(first));
      trial.zoom = 2;
      expect(trial.pack('field'), isNot(same(first)));
    });

    test('becomes a generator that Iris accepts', () {
      final StyleTrial trial = StyleTrial('SIMPLEX')..octaves = 2;
      final Pack pack = example().write('generators/simplex.json', trial.generator);
      expect(inspector.index(pack).exportErrors, isEmpty);
      expect(inspector.index(pack).warnings, inspector.index(example()).warnings);
    });

    test('is found by its own file alone, so Iris can sample it without the pack', () {
      final Pack alone = StyleTrial('SIMPLEX').pack('field');
      final NoiseInputs inputs = NoiseInputs(ResourceIndex(alone, inspector), StyleTrial.path);
      expect(inputs.standalone!.files.keys, <String>[StyleTrial.path]);
      expect(inputs.matches(alone, StyleTrial.path), isTrue);
    });
  });
}
