import 'dart:js_interop';

import 'package:iris_studio/noise.dart';
import 'package:iris_studio/sketch_codec.dart';
import 'package:iris_studio/sketch_thread.dart';
import 'package:iris_studio/sketches.dart';
import 'package:web/web.dart' as web;

import 'app_data.dart';
import 'sketch_message.dart';

class WorkerSketches extends RemoteSketches {
  WorkerSketches(NoiseAtlas atlas)
    : super(LocalSketches(atlas), () => SketchThread(workerPort(WorkerScript.worker), atlas,
        onRefused: () => web.console.warn('Sketches run on the page: no worker'.toJS)));

}

class _WorkerPort implements SketchPort {
  final web.Worker _worker;
  const _WorkerPort(this._worker);
  @override
  void post(String op, int id, Parcel parcel) => sendParcel(
    (JSAny message, JSArray<JSObject> transfer) => _worker.postMessage(message, transfer), op, id, parcel);
  @override
  void close() => _worker.terminate();
}

OpenPort workerPort(WorkerScript script) => (SketchPost receive, void Function() broken) async {
  final JSFunction? source = await workerScript(script);
  if (source == null) return null;
  final String url = web.URL.createObjectURL(web.Blob(
    <web.BlobPart>['($source)()'.toJS].toJS, web.BlobPropertyBag(type: 'text/javascript')));
  try {
    return _WorkerPort(web.Worker(url.toJS)
      ..onmessage = ((web.Event event) {
        final SketchMessage message = SketchMessage.read(event);
        receive(message.op, message.id, message.parcel);
      }).toJS
      ..onerror = ((web.Event event) {
        event.preventDefault();
        final String reason =
            event.isA<web.ErrorEvent>() ? (event as web.ErrorEvent).message : 'no worker';
        web.console.warn('The ${script.title} stopped: $reason'.toJS);
        broken();
      }).toJS);
  } finally {
    web.URL.revokeObjectURL(url);
  }
};
