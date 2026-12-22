import 'dart:js_interop';
import 'dart:typed_data';

import 'package:iris_studio/bundle.dart';
import 'package:iris_studio/mojang_assets.dart';
import 'package:iris_studio/studio_assets.dart';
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

/// worker.js wraps its program in a function, because a script tag is the only
/// way to load code from disk.
@JS('irisWorker')
external JSFunction? get _worker;

Future<JSFunction?>? _loading;

/// Null when the script cannot load.
Future<JSFunction?> workerScript() => _loading ??= _loadWorker();

Future<JSFunction?> _loadWorker() async {
  try {
    await _script('worker'.toJS, 20.toJS).toDart;
  } catch (error) {
    web.console.warn('The sketch worker did not load: $error'.toJS);
  }
  return _worker;
}

/// App data next to the page, and Minecraft media from Mojang.
class BrowserAssets implements AssetSource {
  const BrowserAssets();

  @override
  Future<Map<String, Uint8List>> bundle(String name) async => readBundle(await appData(name));

  @override
  Future<Map<String, Uint8List>> noise(String style) async =>
      <String, Uint8List>{style: await appData('noise/$style')};

  @override
  Future<void> sketchCode() => workerScript();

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
