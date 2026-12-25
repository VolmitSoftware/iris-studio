import 'dart:collection';
import 'dart:math' as math;

/// How the GPU draws a view.
enum RegionDetail {
  /// The whole mesh, moving or not.
  full,

  /// Half the mesh or half the pixels while the camera moves.
  half,

  /// Not at all.
  software,
}

/// What one view has learned from its own moving frames. A large region says
/// nothing about the small object next to it.
class RegionPace {
  /// Two display frames at 60 Hz, and a frame nobody can steer by.
  static const double slow = 32, stuck = 96;

  /// One display frame at 60 Hz with some room.
  static const double _easy = 20;
  static const int _limit = 8;
  RegionDetail _detail = RegionDetail.full;
  int _debt = 0, _fast = 0;

  /// How many fast frames bring the full mesh back.
  int _patience = 60;
  RegionDetail get detail => _detail;

  /// The GPU time of a frame drawn while the camera moved.
  void frame(double milliseconds) {
    if (_detail == RegionDetail.software) return;
    _fast = milliseconds <= _easy ? _fast + 1 : math.max(0, _fast - _limit);
    if (_detail == RegionDetail.half && _fast >= _patience) {
      _fast = _debt = 0;
      _patience *= 4;
      _detail = RegionDetail.full;
    }
    if (milliseconds <= slow) {
      if (_debt > 0) _debt--;
      return;
    }
    _debt += milliseconds > stuck ? _limit ~/ 2 : 1;
    if (_debt < _limit) return;
    _debt = 0;
    _detail = RegionDetail.values[_detail.index + 1];
  }
}

/// What the page has learned about its GPU.
class RegionSession {
  int _losses = 0, _failures = 0;
  bool _over = false;

  /// Whether the page has given up the GPU.
  bool get over => _over;

  void lost() {
    if (++_losses > 1) refuse();
  }

  void broken() {
    if (++_failures > 1) refuse();
  }

  void refuse() => _over = true;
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
