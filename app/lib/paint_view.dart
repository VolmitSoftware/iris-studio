part of 'studio.dart';

/// Nothing to show yet. A host leaves its canvas alone.
final Pixels _unpainted = Pixels(0, 0);

/// Frames of a moving camera from other threads, one at a time. A camera that
/// moved on meanwhile gets one more.
class _Glances {
  bool _busy = false, _behind = false;
  int _id = 0;
  bool get busy => _busy;

  Future<void> ask(Future<void> Function(bool Function() active) paint) async {
    _behind = _busy;
    if (_busy) return;
    _busy = true;
    try {
      do {
        _behind = false;
        final int id = ++_id;
        await paint(() => _id == id);
      } while (_behind);
    } finally {
      _busy = false;
    }
  }

  /// Something newer is on screen.
  void drop() {
    _id++;
    _behind = false;
  }
}
