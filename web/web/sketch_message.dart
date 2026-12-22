import 'dart:convert';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:iris_studio/sketch_codec.dart';
import 'package:web/web.dart' as web;

/// Page to worker: start, ping, noise tiles, pack, models, cancel and the jobs.
/// Worker to page: ready, pong, done, failed, models.
extension type SketchMessage._(JSObject _) implements JSObject {
  external factory SketchMessage({String op, int id, String meta, JSArray<JSAny?> arrays});
  external String get op;
  external int get id;
  external String get meta;
  external JSArray<JSAny?> get arrays;

  factory SketchMessage.read(web.Event event) => (event as web.MessageEvent).data! as SketchMessage;

  Parcel get parcel => Parcel(jsonDecode(meta), <TypedData>[
    for (final JSAny? array in arrays.toDart) array.dartify()! as TypedData,
  ]);
}

/// Hands every array over. The sender's lists are empty afterwards.
void sendParcel(void Function(JSAny message, JSArray<JSObject> transfer) post, String op, int id, Parcel parcel) {
  final Set<ByteBuffer> buffers = Set<ByteBuffer>.identity()
    ..addAll(<ByteBuffer>[for (final TypedData array in parcel.arrays) array.buffer]);
  post(
    SketchMessage(
      op: op,
      id: id,
      meta: jsonEncode(parcel.meta),
      arrays: <JSAny?>[for (final TypedData array in parcel.arrays) array.jsify()].toJS,
    ),
    <JSObject>[for (final ByteBuffer buffer in buffers) buffer.toJS].toJS,
  );
}
