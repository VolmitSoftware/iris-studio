import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';

import 'package:iris_studio/assets_unavailable.dart';
import 'package:iris_studio/bundle.dart';
import 'package:iris_studio/mojang_assets.dart';
import 'package:iris_studio/studio_assets.dart';
import 'package:iris_studio/vanilla_land.dart';
import 'package:web/web.dart' as web;

import 'mojang_web.dart';
import 'texture_cache.dart';

@JS('irisScript')
external JSPromise<JSAny?> _script(JSString name, JSNumber seconds);
@JS('irisData')
external JSPromise<JSUint8Array> _data(JSString name, JSNumber seconds);
@JS('irisPath')
external String _path(String name);

/// Where the build put [name]. Paths carry a hash of their contents.
String appFile(String name) => _path(name);

Future<Uint8List> appData(String name, {int seconds = 60}) async =>
    (await _data(name.toJS, seconds.toJS).toDart).toDart;

/// Runs the classic script [name].
Future<void> appScript(String name) => _script(name.toJS, 60.toJS).toDart;

/// Each script wraps its program in a function, because a script tag is the
/// only way to load code from disk.
enum WorkerScript {
  worker('irisWorker', 'sketch worker'),
  mesh('irisMesh', 'mesh worker'),
  mods('irisMods', 'mod worker');

  final String variable, title;
  const WorkerScript(this.variable, this.title);
}

final Map<WorkerScript, Future<JSFunction?>> _loading = <WorkerScript, Future<JSFunction?>>{};

/// Null when the script cannot load.
Future<JSFunction?> workerScript(WorkerScript script) => _loading[script] ??= _loadWorker(script);

Future<JSFunction?> _loadWorker(WorkerScript script) async {
  try {
    await _script(script.name.toJS, 20.toJS).toDart;
  } catch (error) {
    web.console.warn('The ${script.title} did not load: $error'.toJS);
  }
  return globalContext.getProperty<JSFunction?>(script.variable.toJS);
}

/// App data next to the page, and Minecraft media from Mojang.
class BrowserAssets implements AssetSource {
  const BrowserAssets();

  @override
  Future<Map<String, Uint8List>> bundle(String name) async => readBundle(await appData(name));

  @override
  Future<void> sketchCode() => workerScript(WorkerScript.worker);

  @override
  Future<StudioMedia> media() async {
    final MediaIndex index;
    try {
      index = MediaIndex.read(await bundle('media'));
    } catch (error) {
      throw AssetsUnavailable('media', error);
    }
    try {
      final Sha256? digest = browserDigest;
      final SpanStore store = SpanStore(index);
      final MojangMedia media = digest == null
          ? await MojangAssets.load(index, FetchRangeReader(), store)
          : await MojangAssets.load(index, FetchRangeReader(), store, digest: digest);
      return StudioMedia(media.textures, media.models, 'Minecraft ${index.version}');
    } catch (error) {
      web.console.warn('Mojang block textures unavailable: $error'.toJS);
      rethrow;
    }
  }
}

Future<VanillaLand>? _land;

/// The land of Minecraft that mods refer to. Without Mojang it is asked for again with the next mod.
Future<VanillaLand> minecraftLand() => _land ??= _openLand();

Future<VanillaLand> _openLand() async {
  final Map<String, Uint8List> files = await const BrowserAssets().bundle('land');
  try {
    return await VanillaLand.load(files, FetchRangeReader(), SpanStore(MediaIndex.read(files), 'iris-studio-land'), digest: browserDigest);
  } catch (error) {
    web.console.warn('The land of Minecraft is unavailable: $error'.toJS);
    _land = null;
    return VanillaLand.offline(files);
  }
}
