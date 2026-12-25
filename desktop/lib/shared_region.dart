import 'dart:async';
import 'dart:typed_data';

import 'package:iris_studio/host.dart';

/// A region that a page reads part by part. Asking for the next part means the last one arrived.
class SharedRegion {
  final int id;
  final void Function() _cancel;

  /// How long a page may stay silent. Then it is gone.
  final Duration patience;

  /// Done once the generator is, whatever came of it.
  late final Future<void> ended;
  Completer<Uint8List> _ready = Completer<Uint8List>();
  Completer<void> _taken = Completer<void>();
  Timer? _silent;
  bool _over = false;
  int _part = 0;

  SharedRegion(this.id, Future<void> Function(RegionTake take) generate, this._cancel, {this.patience = const Duration(minutes: 2)}) {
    ended = generate((Uint8List part) {
      _silent = Timer(patience, _cancel);
      _ready.complete(part);
      return _taken.future;
    }).then((_) => _end().complete(Uint8List(0)), onError: (Object error, StackTrace stack) => _end().completeError(error, stack));
  }

  Completer<Uint8List> _end() {
    _silent?.cancel();
    _over = true;
    if (_ready.isCompleted) _ready = Completer<Uint8List>();
    return _ready..future.ignore();
  }

  /// Null when it is not the turn of [part]. An empty one ends the region.
  Future<Uint8List>? read(int part) {
    if (part != _part) return null;
    if (_part++ > 0 && !_over) {
      _silent?.cancel();
      _ready = Completer<Uint8List>();
      final Completer<void> taken = _taken;
      _taken = Completer<void>();
      taken.complete();
    }
    return _ready.future;
  }

  Future<void> cancel() {
    _cancel();
    return ended;
  }
}
