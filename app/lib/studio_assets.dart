import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'assembly_templates.dart';
import 'assets_unavailable.dart';
import 'atlas.dart';
import 'creation.dart' show Foundation;
import 'iris_data.dart';
import 'iris_release.dart';
import 'landscapes.dart';
import 'mod_content.dart';
import 'samples.dart';
import 'schema.dart';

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

  Future<StudioMedia> media();

  /// Fetches the code of StudioHost.createSketches ahead of its first job.
  Future<void> sketchCode();
}

/// App data, loaded when a view needs it. Fields hold empty data until then,
/// so everything can be drawn at any time.
class StudioAssets {
  final AssetSource _source;
  final Map<String, Future<void>> _loads = <String, Future<void>>{};
  final Map<Foundation, TerrainSamples> _samples = <Foundation, TerrainSamples>{};
  StudioMedia? _media;
  Timer? _pending, _retry;

  /// How long missing media rests before each new attempt. The last pause repeats.
  final List<Duration> _pauses;
  int _attempts = 0;
  bool _closed = false;

  /// Media arrived for something that is already drawn.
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
  AssemblyTemplates? get assemblies => _assemblies;
  AssemblyTemplates? _assemblies;

  /// The connected server, whose ids stand in for the ones in the app data.
  LiveCatalog? get server => _server;
  LiveCatalog? _server;

  List<ModContent> _mods = const <ModContent>[];
  Map<String, Uint8List> _modMedia = const <String, Uint8List>{};

  /// The models of the game, which mods build on and a resource pack may leave out.
  Map<String, String> _gameModels = const <String, String>{};

  /// Why there are no block images. Null while they load and once they are here.
  String? get mediaProblem => _mediaProblem;
  String? _mediaProblem;

  static const String _vanilla = 'Minecraft $minecraftVersion';

  StudioAssets(
    this._source, {
    this._pauses = const <Duration>[Duration(seconds: 5), Duration(seconds: 20), Duration(minutes: 1), Duration(minutes: 5)],
  });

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
      mods: media == null || media.models.isNotEmpty || _modMedia.isEmpty
          ? _modMedia
          : <String, Uint8List>{
              for (final MapEntry<String, String> model in _gameModels.entries) model.key: utf8.encode(model.value),
              ..._modMedia,
            },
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
      if (_media != null || _closed) return;
      _retry?.cancel();
      _retry = Timer(_pauses[math.min(_attempts++, _pauses.length - 1)], () => unawaited(media()));
      final String problem = switch (error.cause) {
        MediaProblem(:final String message) => message,
        AssetsUnavailable() => AssetsUnavailable.text,
        _ => 'Studio could not reach Mojang for Minecraft Java $minecraftVersion block textures.',
      };
      if (problem == _mediaProblem) return;
      _mediaProblem = problem;
      _draw();
      _notify();
      if (error.cause case final AssetsUnavailable missing) failed?.call(missing);
    }
  }

  void useMedia(StudioMedia media) {
    _media = media;
    _retry?.cancel();
    if (media.models.isNotEmpty) _gameModels = media.models;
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

  /// The mods of the open project. [media] has the pictures and models of their jars.
  void useMods(List<ModContent> mods, Map<String, Uint8List> media) {
    if (identical(mods, _mods) || mods.isEmpty && _mods.isEmpty) return;
    _schemas.values.mods = _mods = mods;
    if (media.isNotEmpty || _modMedia.isNotEmpty) {
      _modMedia = media;
      _draw();
    }
    _notify();
  }

  /// What the property editors and offline sketches need.
  Future<void> editor() => _once('editor', () async {
    _source.sketchCode().ignore();
    _schemas = Schemas(await _source.bundle('iris/editor'));
    _schemas.values
      ..server = _server
      ..mods = _mods;
  });

  Future<void> landscapes() => _once('landscapes', () async {
    _catalog = LandscapeCatalog(await _source.bundle('landscapes'));
  });

  /// The structures of saved objects that a new one can start from.
  Future<void> assembled() => _once('assemblies', () async {
    _assemblies = AssemblyTemplates(await _source.bundle('assemblies'));
    _notify();
  });

  /// Everything a project shows, except media, which follows on its own.
  Future<void> project() async {
    unawaited(media());
    await Future.wait(<Future<void>>[shapes(), editor()]);
  }

  Future<void> samples(Foundation type) => _once('samples/${type.name}', () async {
    _samples[type] = TerrainSamples(await _source.bundle('samples/${type.name}'));
  });

  TerrainSamples? sampled(Foundation type) => _samples[type];

  void dispose() {
    _closed = true;
    _retry?.cancel();
    _pending?.cancel();
    changed = null;
    failed = null;
  }
}
