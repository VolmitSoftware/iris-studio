import 'dart:async';
import 'dart:js_interop';

import 'package:iris_studio/mod_read.dart';
import 'package:iris_studio/mod_work.dart';
import 'package:iris_studio/sketch_codec.dart';
import 'package:web/web.dart' as web;

import 'sketch_message.dart';

@JS('self')
external web.DedicatedWorkerGlobalScope get _scope;

/// Reads the files of mods and builds what Iris makes of them.
void main() {
  _scope.onmessage = ((web.Event event) {
    final SketchMessage message = SketchMessage.read(event);
    switch (message.op) {
      case 'start':
        _send('ready', message.id, const Parcel(<String, dynamic>{}));
      case 'ping':
        _send('pong', message.id, const Parcel(<String, dynamic>{}));
      case 'read':
        unawaited(_answer(message.id, () => runMod(message.parcel)));
      case 'climates':
        unawaited(_answer(message.id, () async => runClimates(message.parcel)));
      case 'build':
        unawaited(_answer(message.id, () async => runJob(message.parcel)));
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
