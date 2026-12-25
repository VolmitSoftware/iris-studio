import 'dart:async';
import 'dart:typed_data';

import 'package:image/image.dart' as im;
import 'package:iris_studio/atlas.dart';
import 'package:iris_studio/bundle_io.dart';
import 'package:iris_studio/choices.dart';
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/host.dart' show NoiseRequest;
import 'package:iris_studio/iris_data.dart';
import 'package:iris_studio/iris_release.dart';
import 'package:iris_studio/noise_grid.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/sketches.dart';
import 'package:iris_studio/studio_assets.dart';
import 'package:test/test.dart';

const String _stone = 'assets/minecraft/textures/block/stone.png';

class _Source implements AssetSource {
  final List<String> asked = <String>[];
  final Set<String> broken = <String>{};
  bool together = false;
  Completer<StudioMedia> minecraft = Completer<StudioMedia>();

  Future<T> _answer<T>(String name, T Function() value) async {
    asked.add(name);
    await null;
    if (broken.contains(name)) throw StateError('404');
    return value();
  }

  @override
  Future<Map<String, Uint8List>> bundle(String name) => _answer(name, () => repositoryBundle('..', name));
  static final Map<String, Uint8List> _tiles = repositoryBundle('..', 'iris/noise');
  @override
  Future<Map<String, Uint8List>> noise(String style) =>
      _answer('noise/$style', () => together ? _tiles : <String, Uint8List>{style: _tiles[style]!});
  @override
  Future<StudioMedia> media() {
    asked.add('minecraft');
    return minecraft.future;
  }

  @override
  Future<void> sketchCode() => _answer('code', () {});
}

StudioMedia _media() => StudioMedia(<String, Uint8List>{
  _stone: im.encodePng(im.Image(width: 16, height: 16, numChannels: 4)..clear(im.ColorRgba8(9, 80, 200, 255))),
}, const <String, String>{}, 'Minecraft test');

void main() {
  late _Source source;
  late StudioAssets assets;
  int changes = 0;
  setUp(() {
    source = _Source();
    changes = 0;
    assets = StudioAssets(source)..changed = () => changes++;
  });
  tearDown(() => assets.dispose());

  test('nothing is loaded before a view asks', () {
    expect(source.asked, isEmpty);
    expect(assets.atlas.blocks, isEmpty);
    expect(assets.atlas.sourceLabel, 'Minecraft $minecraftVersion');
    expect(assets.schemas.types, isEmpty);
    expect(assets.catalog, isNull);
  });

  test('views that ask at the same time share one load', () async {
    await Future.wait(<Future<void>>[assets.shapes(), assets.shapes(), assets.editor(), assets.editor()]);
    await assets.shapes();
    expect(source.asked, unorderedEquals(<String>['iris/shapes', 'code', 'iris/editor']));
    expect(assets.atlas.blocks, contains('stone'));
    expect(assets.schemas.types, contains('dimensions'));
    expect(assets.noise.names, contains('CLOUDS'));
  });

  test('the ids of a server last until it is gone, and only a new catalog draws again', () async {
    LiveCatalog catalog(String digest, String entity) => LiveCatalog(
      version: '4.4.0',
      minecraft: '26.4.1',
      digest: digest,
      registries: Registries(<String, dynamic>{
        'entity_type': <String>[entity],
      }),
      specialEntities: const <String>[],
      terrainTransforms: const <String, List<String>>{},
    );
    List<String> entities() => <String>[
      for (final Choice choice in assets.schemas.values.registry('entity_type').items) choice.key,
    ];
    Future<int> drawn() async {
      await Future<void>.delayed(const Duration(milliseconds: 60));
      final int count = changes;
      changes = 0;
      return count;
    }

    assets.useCatalog(catalog('a', 'create:contraption'));
    await assets.editor();
    expect(entities(), <String>['create:contraption'], reason: 'the server answered before the app data');
    await drawn();
    assets.useCatalog(catalog('a', 'create:contraption'));
    expect(await drawn(), 0);
    assets.useCatalog(catalog('b', 'create:train'));
    expect(entities(), <String>['create:train']);
    expect(await drawn(), 1);
    assets.useCatalog(null);
    expect(entities(), contains('minecraft:zombie'));
    expect(await drawn(), 1);
  });

  test('a project opens while Minecraft media is still on its way', () async {
    final Creation draft = Creation(Foundation.blank)
      ..key = 'one'
      ..name = 'One';
    final Pack pack = draft.build();
    await assets.project(pack);
    expect(source.asked, contains('minecraft'));
    expect(assets.noise.stylesIn(pack).difference(assets.noise.tiles.keys.toSet()), isEmpty);
    expect(source.asked.where((String name) => name.startsWith('noise/')).length, lessThan(30));
    await Future<void>.delayed(const Duration(milliseconds: 60));
    changes = 0;
    final Atlas before = assets.atlas;
    expect(before.blocks, contains('stone'));

    source.minecraft.complete(_media());
    await assets.media();
    expect(assets.atlas, isNot(same(before)));
    expect(assets.atlas.sourceLabel, 'Minecraft test');
    expect(assets.atlas.texture('minecraft:block/stone').rgba.first >> 16 & 255, 200);
    await Future<void>.delayed(const Duration(milliseconds: 60));
    expect(changes, 1);
    final Atlas after = assets.atlas;
    await assets.media();
    expect(assets.atlas, same(after));
    expect(source.asked.where((String name) => name == 'minecraft'), hasLength(1));
  });

  test('media that arrives before the shapes is used', () async {
    source.minecraft.complete(_media());
    await assets.media();
    await assets.shapes();
    expect(assets.atlas.sourceLabel, 'Minecraft test');
    expect(assets.atlas.blocks, contains('stone'));
  });

  test('an unreachable Minecraft host is reported once and can be tried again', () async {
    source.minecraft.completeError(StateError('offline'));
    await assets.media();
    expect(assets.mediaProblem, contains('could not reach Mojang'));
    expect(assets.atlas.sourceLabel, 'Textures offline');
    source.minecraft = Completer<StudioMedia>()..complete(_media());
    await assets.media();
    expect(assets.mediaProblem, isNull);
    expect(assets.atlas.sourceLabel, 'Minecraft test');
  });

  test('a problem on this computer is told apart from an unreachable host', () async {
    source.minecraft.completeError(const MediaProblem('No free space'));
    await assets.media();
    expect(assets.mediaProblem, 'No free space');
    assets.useMedia(_media());
    expect(assets.mediaProblem, isNull);
  });

  test('a missing media index is a missing file, not an unreachable host', () async {
    final List<AssetsUnavailable> errors = <AssetsUnavailable>[];
    assets.failed = errors.add;
    source.minecraft.completeError(AssetsUnavailable('media', StateError('404')));
    await assets.media();
    expect(errors.single.name, 'media');
    expect(assets.mediaProblem, AssetsUnavailable.text);
    source.minecraft = Completer<StudioMedia>()..completeError(StateError('offline'));
    await assets.media();
    expect(errors, hasLength(1));
  });

  test('a missing file fails the view and the next attempt loads it', () async {
    source.broken.add('iris/shapes');
    await expectLater(assets.shapes(), throwsA(isA<AssetsUnavailable>()));
    source.broken.clear();
    await assets.shapes();
    expect(assets.atlas.blocks, isNotEmpty);
  });

  test('a style first used by an edit arrives later and marks old previews', () async {
    await assets.editor();
    await assets.styles(<String>{'IRIS'});
    assets.noise.source('CLOUDS', 0);
    expect(assets.noise.revision, 0);
    await Future<void>.delayed(const Duration(milliseconds: 60));
    expect(assets.noise.revision, 1);
    expect(changes, greaterThan(0));
    expect(assets.noise.tiles.keys, unorderedEquals(<String>['IRIS', 'CLOUDS']));
  });

  test('a tile that nothing has drawn yet does not redraw the page', () async {
    await assets.editor();
    await assets.styles(<String>{'IRIS', 'CLOUDS'});
    await Future<void>.delayed(const Duration(milliseconds: 60));
    expect(changes, 0);
    assets.noise.icon('STATIC');
    await Future<void>.delayed(const Duration(milliseconds: 60));
    expect(changes, 1);
  });

  test('a tile that does not arrive is reported once and tried again by the next view', () async {
    await assets.editor();
    source.broken.add('noise/CLOUDS');
    final List<AssetsUnavailable> errors = <AssetsUnavailable>[];
    assets.failed = errors.add;
    for (int i = 0; i < 4; i++) {
      assets.noise.source('CLOUDS', 0);
      assets.noise.icon('CLOUDS');
      await pumpEventQueue();
    }
    expect(errors.single.name, 'noise/CLOUDS');
    expect(source.asked.where((String name) => name == 'noise/CLOUDS'), hasLength(1));
    source.broken.clear();
    await assets.styles(<String>{'CLOUDS'});
    expect(assets.noise.revision, 1);
  });

  test('a view can handle styles that do not arrive', () async {
    source.broken.add('noise/CLOUDS');
    final List<Object> errors = <Object>[];
    await assets.styles(<String>{'CLOUDS', 'IRIS'}).catchError(errors.add);
    expect(errors.single, isA<AssetsUnavailable>());
  });

  test('samples and the landscape catalog load by template', () async {
    await assets.samples(Foundation.desert);
    await assets.landscapes();
    expect(source.asked, <String>['samples/desert', 'landscapes']);
    expect(assets.sampled(Foundation.desert)!.count, greaterThan(4));
    expect(assets.sampled(Foundation.standard), isNull);
    expect(assets.catalog!.regions, isNotEmpty);
  });

  test('a host that reads every tile at once is asked once', () async {
    source.together = true;
    await assets.editor();
    await assets.styles(<String>{'IRIS'});
    await assets.styles(<String>{'CLOUDS', 'STATIC'});
    expect(source.asked.where((String name) => name.startsWith('noise/')), <String>['noise/IRIS']);
  });

  group('estimates', () {
    final Pack pack = Pack('one', <String, Uint8List>{
      'generators/one.json': encodeDocument(<String, Object?>{
        'composite': <Object?>[<String, Object?>{'style': <String, Object?>{'style': 'CLOUDS'}}],
      }),
    });
    const NoiseRequest request = NoiseRequest('generators/one.json', size: 16);
    late Sketches sketches;
    setUp(() => sketches = ReadySketches(assets, LocalSketches(assets.noise)));

    test('wait for the styles of their pack', () async {
      final NoiseGrid grid = await sketches.noise(pack, 1, request).result;
      expect(source.asked, containsAll(<String>['code', 'noise/CLOUDS']));
      expect(grid.stats.max, greaterThan(grid.stats.min));
      expect(assets.noise.revision, 0);
    });

    test('name what they read', () async {
      final SketchJob<NoiseGrid> job = sketches.noise(pack, 1, request);
      await job.result;
      expect(job.inputs!.paths, contains('generators/one.json'));
    });

    test('are flat and reported when a style does not arrive', () async {
      final List<AssetsUnavailable> errors = <AssetsUnavailable>[];
      assets.failed = errors.add;
      source.broken.add('noise/CLOUDS');
      final NoiseGrid grid = await sketches.noise(pack, 1, request).result;
      expect(grid.stats.max, grid.stats.min);
      expect(errors.first.name, 'noise/CLOUDS');
      source.broken.clear();
      await sketches.noise(pack, 1, request).result;
      expect(assets.noise.revision, 1);
    });

    test('do not wait for the worker code', () async {
      source.broken.add('code');
      final NoiseGrid grid = await sketches.noise(pack, 1, request).result;
      expect(grid.stats.max, greaterThan(grid.stats.min));
    });

    test('wait for a style that only a changed setting names', () async {
      final Json edited = <String, dynamic>{
        'composite': <Object?>[<String, Object?>{'style': <String, Object?>{'style': 'SIMPLEX'}}],
      };
      await sketches.noise(pack, 1, request, override: edited).result;
      expect(source.asked, contains('noise/SIMPLEX'));
    });

    test('can be cancelled while they wait', () async {
      final SketchJob<NoiseGrid> job = sketches.noise(pack, 1, request);
      job.cancel();
      await expectLater(job.result, throwsA(isA<SketchCancelled>()));
    });
  });
}
