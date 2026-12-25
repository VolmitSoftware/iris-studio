import 'dart:async';
import 'dart:isolate';

import 'package:iris_studio/mesh_server.dart';
import 'package:iris_studio/sketch_codec.dart';
import 'package:iris_studio/sketch_thread.dart';

typedef _Message = (String op, int id, Parcel parcel);

/// Opens an isolate that finds the visible faces of one volume.
Future<SketchPort> meshIsolate(SketchPost receive, void Function() broken) async {
  final RawReceivePort answers = RawReceivePort();
  final Completer<SendPort> opened = Completer<SendPort>();
  answers.handler = (Object? message) {
    switch (message) {
      case (final String op, final int id, final Parcel parcel):
        receive(op, id, parcel);
      case final SendPort out:
        opened.complete(out);
      default:
        answers.close();
        broken();
    }
  };
  final Isolate isolate = await Isolate.spawn(_serve, answers.sendPort, onExit: answers.sendPort, debugName: 'Mesh');
  return _MeshPort(isolate, answers, await opened.future);
}

class _MeshPort implements SketchPort {
  final Isolate _isolate;
  final RawReceivePort _answers;
  final SendPort _out;
  const _MeshPort(this._isolate, this._answers, this._out);

  @override
  void post(String op, int id, Parcel parcel) => _out.send((op, id, parcel));

  @override
  void close() {
    _answers.close();
    _isolate.kill(priority: Isolate.immediate);
  }
}

void _serve(SendPort page) {
  final RawReceivePort port = RawReceivePort();
  port.handler = (_Message message) {
    port.close();
    serveMesh(message.$3, (String op, int id, Parcel parcel) => page.send((op, id, parcel)));
  };
  page.send(port.sendPort);
}
