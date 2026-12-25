import 'dart:async';
import 'dart:typed_data';

import 'atlas.dart';
import 'cave_scene.dart' show CaveHome, CaveScene;
import 'cave_water.dart' show CaveWater;
import 'caves.dart' show CavePosition, CaveVolume;
import 'creation.dart' show Foundation;
import 'host.dart' show MapRequest, NoiseRequest, WorldMap;
import 'iris_data.dart';
import 'iris_release.dart';
import 'landscapes.dart';
import 'live_region.dart' show RegionInput;
import 'noise.dart';
import 'noise_grid.dart';
import 'pack.dart';
import 'pixels.dart';
import 'region.dart' show RegionVolume;
import 'samples.dart';
import 'schema.dart';
import 'sketch_codec.dart' show Parcel;
import 'sketches.dart';

/// Block images, entity sheets and block models from Minecraft or a resource pack.
class StudioMedia {
  final Map<String, Uint8List> textures;
  final Map<String, String> models;
  final String label;
  const StudioMedia(this.textures, this.models, this.label);
}

/// A reason to go without block images that is shown as it is.
class MediaProblem implements Exception {
  final String message;
  const MediaProblem(this.message);
  @override
  String toString() => message;
}

/// How a host reads the app data in app/lib/assets.
abstract interface class AssetSource {
  /// The files of one bundle, named by its path without an extension.
  Future<Map<String, Uint8List>> bundle(String name);

  /// The tile of [style], with every other tile the host reads along with it.
  Future<Map<String, Uint8List>> noise(String style);
  Future<StudioMedia> media();

  /// Fetches the code of StudioHost.createSketches ahead of its first job.
  Future<void> sketchCode();
}

/// App data did not arrive. After a new release its old files are gone, so
/// the page has to load again.
class AssetsUnavailable implements Exception {
  static const String text = 'Studio could not load some of its files.';
  final String name;
  final Object cause;
  const AssetsUnavailable(this.name, this.cause);
  @override
  String toString() => text;
}

/// App data, loaded when a view needs it. Fields hold empty data until then,
/// so everything can be drawn at any time.
class StudioAssets {
  final AssetSource _source;
  final Map<String, Future<void>> _loads = <String, Future<void>>{};
  final Map<Foundation, TerrainSamples> _samples = <Foundation, TerrainSamples>{};
  StudioMedia? _media;
  Timer? _pending;

  /// Media or noise tiles arrived for something that is already drawn.
  void Function()? changed;

  /// Data that nobody waits for did not arrive.
  void Function(AssetsUnavailable error)? failed;

  /// Replaced as a whole. Caches of anything drawn with it include it in their key.
  Atlas get atlas => _atlas;
  Atlas _atlas = Atlas(const <String, Uint8List>{}, const <String, Uint8List>{}, sourceLabel: _vanilla);
  Schemas get schemas => _schemas;
  Schemas _schemas = Schemas(const <String, Uint8List>{});
  LandscapeCatalog? get catalog => _catalog;
  LandscapeCatalog? _catalog;
  final NoiseAtlas noise = NoiseAtlas();

  /// The connected server, whose ids stand in for the ones in the app data.
  LiveCatalog? get server => _server;
  LiveCatalog? _server;

  /// Why there are no block images. Null while they load and once they are here.
  String? get mediaProblem => _mediaProblem;
  String? _mediaProblem;

  static const String _vanilla = 'Minecraft $minecraftVersion';

  StudioAssets(this._source) {
    noise.request = (String style) => unawaited(styles(<String>{style}).onError(
      (AssetsUnavailable error, StackTrace _) => failed?.call(error),
    ));
  }

  Future<void> _once(String name, Future<void> Function() load) {
    if (_loads[name] case final Future<void> known) return known;
    Future<void> guarded() async {
      try {
        await load();
      } catch (error) {
        throw AssetsUnavailable(name, error);
      }
    }

    final Future<void> pending = _loads[name] = guarded();
    pending.ignore();
    pending.onError((Object _, StackTrace _) {
      _loads.remove(name);
    });
    return pending;
  }

  void _notify() => _pending ??= Timer(const Duration(milliseconds: 40), () {
    _pending = null;
    changed?.call();
  });

  Future<void> shapes() => _once('shapes', () async {
    _draw(await _source.bundle('iris/shapes'));
  });

  void _draw([Map<String, Uint8List>? shapes]) {
    final StudioMedia? media = _media;
    final Atlas geometry = shapes == null ? _atlas : Atlas(shapes, const <String, Uint8List>{}, sourceLabel: '');
    _atlas = geometry.withImages(
      media?.textures ?? const <String, Uint8List>{},
      modelFiles: media?.models ?? const <String, String>{},
      sourceLabel: media?.label ?? (_mediaProblem == null ? _vanilla : 'Textures offline'),
    );
  }

  /// Never fails: everything can be drawn without Minecraft's images.
  Future<void> media() async {
    if (_media != null) return;
    try {
      await _once('minecraft', () async {
        final StudioMedia found = await _source.media();
        if (_media == null) useMedia(found);
      });
    } on AssetsUnavailable catch (error) {
      if (_media != null) return;
      _mediaProblem = switch (error.cause) {
        MediaProblem(:final String message) => message,
        AssetsUnavailable() => AssetsUnavailable.text,
        _ => 'Studio could not reach Mojang for Minecraft Java $minecraftVersion block textures.',
      };
      _draw();
      _notify();
      if (error.cause case final AssetsUnavailable missing) failed?.call(missing);
    }
  }

  void useMedia(StudioMedia media) {
    _media = media;
    _mediaProblem = null;
    _draw();
    _notify();
  }

  /// Null when the server is gone.
  void useCatalog(LiveCatalog? catalog) {
    final bool same = catalog?.digest == _server?.digest;
    _server = catalog;
    _schemas.values.server = catalog;
    if (!same) _notify();
  }

  /// What the property editors and offline sketches need.
  Future<void> editor() => _once('editor', () async {
    _source.sketchCode().ignore();
    _schemas = Schemas(await _source.bundle('iris/editor'));
    _schemas.values.server = _server;
    noise.names = _schemas.values.noiseNames;
  });

  Future<void> landscapes() => _once('landscapes', () async {
    _catalog = LandscapeCatalog(await _source.bundle('landscapes'));
  });

  Future<void> styles(Set<String> names) async {
    await Future.wait(<Future<void>>[
      for (final String name in names)
        _once('noise/$name', () async {
          try {
            if (!noise.tiles.containsKey(name) && noise.add(await _source.noise(name))) _notify();
          } catch (_) {
            noise.failed(name);
            rethrow;
          }
        }),
    ]);
  }

  /// The noise that [pack] and [override] use.
  Future<void> fields(Pack pack, [Json? override]) async {
    await editor();
    await styles(noise.stylesIn(pack, override));
  }

  /// Everything a project shows, except media, which follows on its own.
  Future<void> project(Pack pack) async {
    unawaited(media());
    await Future.wait(<Future<void>>[shapes(), fields(pack)]);
  }

  Future<void> samples(Foundation type) => _once('samples/${type.name}', () async {
    _samples[type] = TerrainSamples(await _source.bundle('samples/${type.name}'));
  });

  TerrainSamples? sampled(Foundation type) => _samples[type];

  void dispose() {
    _pending?.cancel();
    changed = null;
    failed = null;
  }
}

/// Starts each estimate once the noise styles of its pack are here. A style
/// that does not arrive is reported and drawn flat.
class ReadySketches implements Sketches {
  final StudioAssets _assets;
  final Sketches _sketches;
  const ReadySketches(this._assets, this._sketches);

  SketchJob<T> _after<T>(Pack pack, SketchJob<T> Function() start, [Json? override]) {
    SketchJob<T>? job;
    late final SketchJob<T> ready;
    bool cancelled = false;
    Future<T> run() async {
      try {
        await _assets.fields(pack, override);
      } on AssetsUnavailable catch (error) {
        if (!error.name.startsWith('noise/')) rethrow;
        _assets.failed?.call(error);
      }
      if (cancelled) throw const SketchCancelled();
      final SketchJob<T> sketch = job = start();
      final T value = await sketch.result;
      ready.inputs = sketch.inputs;
      return value;
    }

    return ready = SketchJob<T>(run(), () {
      cancelled = true;
      job?.cancel();
    });
  }

  @override
  SketchJob<RegionSketch> region(RegionInput input, {void Function(RegionVolume land)? onLand}) =>
      _after<RegionSketch>(input.pack, () => _sketches.region(input, onLand: onLand));

  @override
  SketchJob<WorldMap> map(Pack pack, int seed, MapRequest request,
          {CaveWater? pools, Map<String, Json>? overrides}) =>
      _after<WorldMap>(
          pack, () => _sketches.map(pack, seed, request, pools: pools, overrides: overrides), overrides);

  @override
  SketchJob<NoiseGrid> noise(Pack pack, int seed, NoiseRequest request, {List<int>? solo, Json? override}) =>
      _after<NoiseGrid>(pack, () => _sketches.noise(pack, seed, request, solo: solo, override: override), override);

  @override
  SketchJob<Pixels> shade(NoiseGrid grid, NoiseLook look) => _sketches.shade(grid, look);

  @override
  SketchJob<CaveVolume> cave(Pack pack, int seed, CavePosition at, Json doc) =>
      _after<CaveVolume>(pack, () => _sketches.cave(pack, seed, at, doc), doc);

  @override
  SketchJob<CaveScene> dress(Pack pack, int seed, CaveVolume? cave, {CaveHome? home}) =>
      _after<CaveScene>(pack, () => _sketches.dress(pack, seed, cave, home: home));

  @override
  SketchJob<Parcel?> survey(Pack pack, Schemas schemas) => _sketches.survey(pack, schemas);

  @override
  void prepare() => _sketches.prepare();

  @override
  void stop() => _sketches.stop();
}
