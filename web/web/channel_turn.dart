import 'dart:async';
import 'dart:collection';
import 'dart:js_interop';

import 'package:web/web.dart' as web;

final Queue<Completer<void>> _waiting = Queue<Completer<void>>();
final web.MessageChannel _channel = web.MessageChannel()
  ..port1.onmessage = ((web.Event _) => _waiting.removeFirst().complete()).toJS;

/// A real event loop turn. Timers would cost 4 ms each once nested.
Future<void> channelTurn() {
  final Completer<void> turn = Completer<void>();
  _waiting.add(turn);
  _channel.port2.postMessage(null);
  return turn.future;
}
