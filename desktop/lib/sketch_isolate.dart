import 'dart:async';
import 'dart:isolate';

import 'package:iris_studio/sketch_codec.dart';
import 'package:iris_studio/sketch_server.dart';
import 'package:iris_studio/sketch_thread.dart';

typedef _Message = (String op, int id, Parcel parcel);

class _IsolatePort implements SketchPort {
  final Isolate _isolate;
  final SendPort _out;
  final RawReceivePort _in;
  const _IsolatePort(this._isolate, this._out, this._in);

  @override
  void post(String op, int id, Parcel parcel) => _out.send((op, id, parcel));

  @override
  void close() {
    _in.close();
    _isolate.kill(priority: Isolate.immediate);
  }
}

/// An [OpenPort] for a long-lived isolate.
Future<SketchPort?> sketchIsolate(SketchPost receive, void Function() broken) async {
  final RawReceivePort port = RawReceivePort();
  final Completer<SendPort> opened = Completer<SendPort>();
  port.handler = (Object? message) {
    switch (message) {
      case (final String op, final int id, final Parcel parcel):
        receive(op, id, parcel);
      case final SendPort out:
        opened.complete(out);
      default:
        port.close();
        broken();
    }
  };
  final Isolate isolate =
      await Isolate.spawn(_serve, port.sendPort, onExit: port.sendPort, debugName: 'Sketches');
  return _IsolatePort(isolate, await opened.future, port);
}

void _serve(SendPort page) {
  final SketchServer server =
      SketchServer((String op, int id, Parcel parcel) => page.send((op, id, parcel)));
  final RawReceivePort port = RawReceivePort();
  port.handler = (_Message message) => server.receive(message.$1, message.$2, message.$3);
  page.send(port.sendPort);
}
