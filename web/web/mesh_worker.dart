import 'dart:js_interop';

import 'package:iris_studio/mesh_server.dart';
import 'package:iris_studio/sketch_codec.dart';
import 'package:web/web.dart' as web;

import 'sketch_message.dart';

@JS('self')
external web.DedicatedWorkerGlobalScope get _scope;

void main() {
  _scope.onmessage = ((web.Event event) => serveMesh(SketchMessage.read(event).parcel, _send)).toJS;
}

void _send(String op, int id, Parcel parcel) => sendParcel(
  (JSAny message, JSArray<JSObject> transfer) => _scope.postMessage(message, transfer), op, id, parcel);
