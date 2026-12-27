import 'dart:async';
import 'dart:typed_data';

import 'package:image/image.dart' as im;
import 'package:iris_studio/assets_unavailable.dart';
import 'package:iris_studio/atlas.dart';
import 'package:iris_studio/bundle_io.dart';
import 'package:iris_studio/choices.dart';
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/iris_data.dart';
import 'package:iris_studio/iris_release.dart';
import 'package:iris_studio/studio_assets.dart';
import 'package:test/test.dart';

const String _stone = 'assets/minecraft/textures/block/stone.png';

class _Source implements AssetSource {
  final List<String> asked = <String>[];
  final Set<String> broken = <String>{};
  Completer<StudioMedia> minecraft = Completer<StudioMedia>();

  Future<T> _answer<T>(String name, T Function() value) async {
    asked.add(name);
    await null;
    if (broken.contains(name)) throw StateError('404');
    return value();
  }

  @override
  Future<Map<String, Uint8List>> bundle(String name) => _answer(name, () => repositoryBundle('..', name));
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
    await assets.project();
    expect(source.asked, contains('minecraft'));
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

  test('missing media is asked for again until it is there', () async {
    assets.dispose();
    final List<AssetsUnavailable> errors = <AssetsUnavailable>[];
    assets = StudioAssets(source, pauses: const <Duration>[Duration(milliseconds: 10), Duration(milliseconds: 100)])
      ..changed = (() => changes++)
      ..failed = errors.add;
    int asked() => source.asked.where((String name) => name == 'minecraft').length;
    Future<void> until(int count) async {
      for (int i = 0; i < 400 && asked() < count; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      expect(asked(), count);
      await pumpEventQueue();
    }

    source.minecraft.completeError(AssetsUnavailable('media', StateError('404')));
    await assets.media();
    final Atlas offline = assets.atlas;
    await until(3);
    expect(errors, hasLength(1), reason: 'the same problem is reported once');
    expect(assets.atlas, same(offline), reason: 'nothing on the screen draws again');
    source.minecraft = Completer<StudioMedia>()..complete(_media());
    await until(4);
    expect(assets.mediaProblem, isNull);
    expect(assets.atlas.sourceLabel, 'Minecraft test');
    await Future<void>.delayed(const Duration(milliseconds: 150));
    expect(asked(), 4);
  });

  test('nothing asks for media after the app is closed', () async {
    assets.dispose();
    assets = StudioAssets(source, pauses: const <Duration>[Duration(milliseconds: 5)]);
    final Future<void> pending = assets.media();
    assets.dispose();
    source.minecraft.completeError(StateError('offline'));
    await pending;
    await Future<void>.delayed(const Duration(milliseconds: 40));
    expect(source.asked, <String>['minecraft']);
  });

  test('a missing file fails the view and the next attempt loads it', () async {
    source.broken.add('iris/shapes');
    await expectLater(assets.shapes(), throwsA(isA<AssetsUnavailable>()));
    source.broken.clear();
    await assets.shapes();
    expect(assets.atlas.blocks, isNotEmpty);
  });

  test('samples and the landscape catalog load by template', () async {
    await assets.samples(Foundation.desert);
    await assets.landscapes();
    expect(source.asked, <String>['samples/desert', 'landscapes']);
    expect(assets.sampled(Foundation.desert)!.count, greaterThan(4));
    expect(assets.sampled(Foundation.standard), isNull);
    expect(assets.catalog!.regions, isNotEmpty);
  });
}
