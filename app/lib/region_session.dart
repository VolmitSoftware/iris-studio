import 'dart:collection';

/// How a page draws volumes. It only ever steps down.
enum RegionDetail {
  /// The whole mesh, moving or not.
  full,

  /// Half the mesh or half the pixels while the camera moves.
  half,

  software,
}

/// What the page has learned about its GPU. Every view shares one session, so
/// the next one does not repeat a mode that was too slow.
class RegionSession {
  /// Two display frames at 60 Hz, and a frame nobody can steer by.
  static const double slow = 32, stuck = 96;
  static const int _limit = 8;
  RegionDetail _detail = RegionDetail.full;
  int _debt = 0, _losses = 0, _failures = 0;
  RegionDetail get detail => _detail;

  /// The GPU time of a frame drawn while the camera moved.
  void frame(double milliseconds) {
    if (milliseconds <= slow) {
      if (_debt > 0) _debt--;
      return;
    }
    _debt += milliseconds > stuck ? _limit ~/ 2 : 1;
    if (_debt < _limit || _detail == RegionDetail.software) return;
    _debt = 0;
    _detail = RegionDetail.values[_detail.index + 1];
  }

  void lost() {
    if (++_losses > 1) refuse();
  }

  void broken() {
    if (++_failures > 1) refuse();
  }

  void refuse() => _detail = RegionDetail.software;
}

/// One budget for everything the open views keep on the GPU.
class RegionMemory<T extends Object> {
  final int limit;
  final LinkedHashMap<T, int> _bytes = LinkedHashMap<T, int>.identity();
  RegionMemory({required this.limit});
  int get total => _bytes.values.fold<int>(0, (int sum, int bytes) => sum + bytes);

  /// Marks [owner] as the latest one in use. Returns the owners that have to
  /// free their share, which no longer counts.
  List<T> use(T owner, int bytes) {
    _bytes
      ..remove(owner)
      ..[owner] = bytes;
    final List<T> out = <T>[];
    for (int left = total; left > limit && _bytes.length > 1;) {
      final T oldest = _bytes.keys.first;
      left -= _bytes.remove(oldest)!;
      out.add(oldest);
    }
    return out;
  }

  void release(T owner) => _bytes.remove(owner);
}
