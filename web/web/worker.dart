import 'dart:async';
import 'dart:js_interop';

import 'package:iris_studio/sketch_codec.dart';
import 'package:iris_studio/sketch_server.dart';
import 'package:iris_studio/turn.dart';
import 'package:web/web.dart' as web;

import 'archive_streams.dart';
import 'block_streams.dart';
import 'channel_turn.dart';
import 'noise_module.dart';
import 'sketch_message.dart';

@JS('self')
external web.DedicatedWorkerGlobalScope get _scope;

void main() {
  nextTurn = channelTurn;
  final ModuleRequest module = ModuleRequest(_send);
  final SketchServer server = SketchServer(_send, module.open, fresh: () => module.open(fresh: true));
  _scope.onmessage = ((web.Event event) {
    final SketchMessage message = SketchMessage.read(event);
    switch (message.op) {
      case 'unzip' || 'zip':
        unawaited(_answer(message.id, () => runArchive(message.op, message.parcel)));
      case 'blocks':
        unawaited(_answer(message.id, () => runBlocks(message.parcel)));
      case ModuleRequest.op:
        module.receive(message.parcel);
      default:
        server.receive(message.op, message.id, message.parcel);
    }
  }).toJS;
}

Future<void> _answer(int id, Future<Parcel> Function() work) async {
  try {
    _send('done', id, await work());
  } catch (error) {
    _send('failed', id, Parcel.failure(error));
  }
}

void _send(String op, int id, Parcel parcel) => sendParcel(
  (JSAny message, JSArray<JSObject> transfer) => _scope.postMessage(message, transfer), op, id, parcel);
