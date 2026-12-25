import 'dart:async';
import 'dart:js_interop';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:iris_studio/assets_unavailable.dart';
import 'package:iris_studio/iris_noise.dart';
import 'package:iris_studio/sketch_codec.dart';
import 'package:iris_studio/sketch_thread.dart';
import 'package:iris_studio/sketches.dart';
import 'package:web/web.dart' as web;

import 'app_data.dart';
import 'noise_module.dart';
import 'sketch_message.dart';

class WorkerSketches extends RemoteSketches {
  WorkerSketches()
    : super(LocalSketches(_pageNoise), () => SketchThread(workerPort(WorkerScript.worker),
        onRefused: () => web.console.warn('Sketches run on the page: no worker'.toJS)),
        // The page needs a processor of its own.
        threads: math.min(4, web.window.navigator.hardwareConcurrency - 1));
}

final Map<bool, Future<Uint8List>> _modules = <bool, Future<Uint8List>>{};

/// The noise code of Iris in the build that a browser with or without [wasm] runs.
Future<Uint8List> _module(bool wasm) async {
  try {
    return await (_modules[wasm] ??= appData(wasm ? 'noise/wasm' : 'noise/script'));
  } catch (_) {
    _modules.remove(wasm);
    rethrow;
  }
}

/// For a browser that starts no workers.
Future<IrisNoise> _pageNoise() async {
  try {
    await appScript('noise/loader');
    return await startNoise(await _module(noiseRunsWasm));
  } catch (error) {
    throw AssetsUnavailable('noise', error);
  }
}

class _WorkerPort implements SketchPort {
  final web.Worker _worker;
  const _WorkerPort(this._worker);
  @override
  void post(String op, int id, Parcel parcel) => sendParcel(
    (JSAny message, JSArray<JSObject> transfer) => _worker.postMessage(message, transfer), op, id, parcel);
  @override
  void close() => _worker.terminate();

  Future<void> answer(Parcel request) async {
    try {
      final Uint8List bytes = await _module(request.meta['wasm']);
      // The worker takes the buffer it is sent, and the next one needs these bytes too.
      post(ModuleRequest.op, 0, Parcel(<String, dynamic>{}, <TypedData>[Uint8List.fromList(bytes)]));
    } catch (error) {
      post(ModuleRequest.op, 0, Parcel.failure(AssetsUnavailable('noise', error)));
    }
  }
}

OpenPort workerPort(WorkerScript script) => (SketchPost receive, void Function() broken) async {
  final JSFunction? source = await workerScript(script);
  if (source == null) return null;
  final String url = web.URL.createObjectURL(web.Blob(
    <web.BlobPart>['($source)()'.toJS].toJS, web.BlobPropertyBag(type: 'text/javascript')));
  try {
    final web.Worker worker = web.Worker(url.toJS);
    final _WorkerPort port = _WorkerPort(worker);
    worker
      ..onmessage = ((web.Event event) {
        final SketchMessage message = SketchMessage.read(event);
        if (message.op == ModuleRequest.op) {
          unawaited(port.answer(message.parcel));
        } else {
          receive(message.op, message.id, message.parcel);
        }
      }).toJS
      ..onerror = ((web.Event event) {
        event.preventDefault();
        final String reason =
            event.isA<web.ErrorEvent>() ? (event as web.ErrorEvent).message : 'no worker';
        web.console.warn('The ${script.title} stopped: $reason'.toJS);
        broken();
      }).toJS;
    return port;
  } finally {
    web.URL.revokeObjectURL(url);
  }
};
