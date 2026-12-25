part of 'noise.dart';

/// An endless tile: turned pieces of it on a lattice, mixed by rank so every value stays as common.
class _Quilt {
  static const int _looks = 8, _kept = 512;
  final Uint8List _tile;
  final int _size, _pitch, _band;

  /// The parts between four pieces by their looks, and how often a missing one was read.
  final Map<int, Uint8List> _parts = <int, Uint8List>{};
  final Uint16List _wanted = Uint16List(_looks * _looks * _looks * _looks);

  _Quilt(Uint8List tile) : this._(tile, math.sqrt(tile.length).round());
  _Quilt._(this._tile, this._size) : _pitch = _size * 9 ~/ 20, _band = _size * 9 ~/ 40;

  /// Cells keep their value to the edge. Smooth noise changes at every step.
  late final bool cells = () {
    int same = 0;
    for (int i = 1; i < _tile.length; i++) {
      if (_tile[i] == _tile[i - 1]) same++;
    }
    return same > _tile.length ~/ 2;
  }();

  /// Whether mixed pieces look like the tile. That holds for clouds, not for lines, cells, waves or a figure that comes again.
  late final bool seamless = () {
    _order();
    if (_gathered) return false;
    final Float64List level = _level;
    final Float64List energy = Float64List(8), seen = Float64List(8);
    double square = 0, fourth = 0, own = 0, bent = 0, both = 0;
    int flat = 0;
    const int curve = 2;
    for (int z = curve; z < _size - curve; z++) {
      for (int x = curve; x < _size - curve; x++) {
        final int at = z * _size + x;
        final double v = level[at], u = level[at + 1] - v, w = level[at + _size] - v, steep = u * u + w * w;
        if (steep == 0) flat++;
        square += steep;
        fourth += u * u * u * u + w * w * w * w;
        // Eighths of a bell curve.
        final int part = v < 0 ? (v < -.674 ? (v < -1.15 ? 0 : 1) : (v < -.319 ? 2 : 3)) : (v < .674 ? (v < .319 ? 4 : 5) : (v < 1.15 ? 6 : 7));
        energy[part] += steep;
        seen[part]++;
        final double bend = level[at - curve] + level[at + curve] + level[at - curve * _size] + level[at + curve * _size] - 4 * v;
        own += v * v;
        bent += bend * bend;
        both += v * bend;
      }
    }
    final int count = (_size - 2 * curve) * (_size - 2 * curve);
    if (square == 0 || flat > .1 * count || 2 * count * fourth / (square * square) > 8 || both < -.88 * math.sqrt(own * bent)) return false;
    double low = double.infinity, high = 0;
    for (int part = 0; part < 8; part++) {
      if (seen[part] < count / 80) continue;
      final double mean = energy[part] / seen[part] * count / square;
      low = math.min(low, mean);
      high = math.max(high, mean);
    }
    if (high - low >= 1.3 || _repeats()) return false;
    _turn();
    return true;
  }();

  bool _repeats() {
    final Float64List level = _level;
    for (final (int dx, int dz) in const <(int, int)>[(1, 0), (0, 1), (1, 1), (-1, 1)]) {
      for (int lag = _size ~/ 4; lag <= _size ~/ 2; lag++) {
        final int right = dx * lag, down = dz * lag;
        double same = 0, here = 0, there = 0;
        for (int z = 0; z < _size - down; z += 5) {
          for (int x = math.max(0, -right) + z % 4; x < _size - math.max(0, right); x += 4) {
            final double a = level[z * _size + x], b = level[(z + down) * _size + x + right];
            same += a * b;
            here += a * a;
            there += b * b;
          }
        }
        if (same > .45 * math.sqrt(here * there)) return true;
      }
    }
    return false;
  }

  /// Whether the pattern runs in one direction, so a quarter turn would show.
  late final bool _directed = () {
    double across = 0, down = 0, slanted = 0;
    for (int z = 1; z < _size; z++) {
      for (int x = 1; x < _size; x++) {
        final int here = _tile[z * _size + x];
        final int u = here - _tile[z * _size + x - 1], v = here - _tile[(z - 1) * _size + x];
        across += u * u;
        down += v * v;
        slanted += u * v;
      }
    }
    return math.max((across - down).abs(), 2 * slanted.abs()) > .2 * (across + down);
  }();

  /// The middle of each look in the tile, and the way to the next pixel to the east and to the south in it.
  final Int32List _middles = Int32List(_looks), _easts = Int32List(_looks), _souths = Int32List(_looks);
  void _turn() {
    final int middle = _size ~/ 2, reach = middle - (_pitch + _band) ~/ 2 - _sway.ceil() - 1;
    for (int i = 0; i < _looks; i++) {
      final int turn = _directed ? i ~/ 4 * 3 : i;
      final int left = i == 0 ? middle : i & 1 == 0 ? middle - reach : middle + reach, top = i == 0 ? middle : i & 2 == 0 ? middle - reach : middle + reach;
      _middles[i] = top * _size + left;
      _easts[i] = (turn & 1 == 0 ? 1 : -1) * (turn & 4 == 0 ? 1 : _size);
      _souths[i] = (turn & 2 == 0 ? 1 : -1) * (turn & 4 == 0 ? _size : 1);
    }
  }

  static const int _steps = 1024;

  /// The rank of every pixel on a bell curve, and the value of every rank.
  late final Float64List _level = Float64List(_tile.length);
  late final Uint8List _value = Uint8List(_steps + 1);

  /// Whether the values gather in two heaps. A mix would fill the gap between them.
  bool _gathered = false;
  void _order() {
    final Float64List share = Float64List(_steps + 1), rank = Float64List(256), value = Float64List(_steps + 1);
    double total = 0;
    for (int i = 0; i <= _steps; i++) {
      final double t = (i / _steps - .5) * 8;
      total += math.exp(-t * t / 2);
      share[i] = total;
    }
    final Uint32List count = Uint32List(256);
    for (final int v in _tile) {
      count[v]++;
    }
    int step = 0, last = -1;
    double below = 0;
    for (int v = 0; v < 256; v++) {
      if (count[v] == 0) continue;
      final double middle = (below + count[v] / 2) / _tile.length * total;
      final int from = step;
      while (step < _steps && share[step] < middle) {
        step++;
      }
      rank[v] = (step / _steps - .5) * 8;
      for (int i = from; i <= step; i++) {
        value[i] = last < 0 || step == from ? v.toDouble() : last + (v - last) * (i - from) / (step - from);
      }
      last = v;
      below += count[v];
    }
    value.fillRange(step, _steps + 1, last.toDouble());
    // The rarest values fill the tops of the tile only, and would stand as spikes on the slopes of a mixed piece.
    const int middle = _steps ~/ 2, near = _steps ~/ 8;
    final double most = 1.25 * (value[middle + near] - value[middle - near]) / (2 * near);
    for (int i = 1; i <= middle; i++) {
      final double above = math.min(value[middle + i], value[middle + i - 1] + most);
      final double below = math.max(value[middle - i], value[middle - i + 1] - most);
      if (i <= near && (value[middle + i] - above > 2 || below - value[middle - i] > 2)) _gathered = true;
      value[middle + i] = above;
      value[middle - i] = below;
    }
    for (int i = 0; i < _tile.length; i++) {
      _level[i] = rank[_tile[i]];
    }
    for (int i = 0; i <= _steps; i++) {
      _value[i] = value[i].round();
    }
  }

  /// How far a joint swings to both sides. A straight one shows in the shading of a map.
  static const double _sway = 8;

  /// How much of the eastern piece shows at each pixel of a part, and what brings a mix back to the spread of the tile.
  static final Map<int, (Float64List, Float64List)> _joints = <int, (Float64List, Float64List)>{};
  late final Float64List _east = _joint().$1, _spread = _joint().$2;
  (Float64List, Float64List) _joint() => _joints.putIfAbsent(_pitch, () {
    final int wide = _pitch + 1;
    final Float64List east = Float64List(wide * wide), spread = Float64List(wide * wide);
    for (int z = 0; z < wide; z++) {
      final double start = _sway * math.sin(z / _pitch * 2 * math.pi) + (_pitch - _band) / 2;
      for (int x = 0; x < wide; x++) {
        final double t = ((x - start) / _band).clamp(0.0, 1.0);
        east[z * wide + x] = t * t * (3 - 2 * t);
      }
    }
    for (int z = 0; z < wide; z++) {
      for (int x = 0; x < wide; x++) {
        final double u = east[z * wide + x], v = east[x * wide + z];
        spread[z * wide + x] = _steps / 8 / math.sqrt((u * u + (1 - u) * (1 - u)) * (v * v + (1 - v) * (1 - v)));
      }
    }
    return (east, spread);
  });

  /// The value at a pixel of the part between four pieces.
  int _mixed(int looks, int x, int z) {
    final int wide = _pitch + 1, at = z * wide + x;
    final double u = _east[at], v = _east[x * wide + z];
    double level(int look, int x, int z) => _level[_middles[look] + x * _easts[look] + z * _souths[look]];
    double sum = 0;
    if (v < 1) {
      if (u < 1) sum += (1 - u) * (1 - v) * level(looks >> 9, x, z);
      if (u > 0) sum += u * (1 - v) * level(looks >> 6 & 7, x - _pitch, z);
    }
    if (v > 0) {
      if (u < 1) sum += (1 - u) * v * level(looks >> 3 & 7, x, z - _pitch);
      if (u > 0) sum += u * v * level(looks & 7, x - _pitch, z - _pitch);
    }
    final int rank = (sum * _spread[at] + _steps / 2 + .5).toInt();
    return _value[rank < 0 ? 0 : rank > _steps ? _steps : rank];
  }

  /// A part is only worth its drawing once enough of its pixels were read.
  Uint8List? _part(int looks) {
    final Uint8List? kept = _parts[looks];
    if (kept != null) return kept;
    final int wide = _pitch + 1;
    if ((_wanted[looks] += 4) < wide * wide) return null;
    _wanted[looks] = 0;
    if (_parts.length >= _kept) _parts.clear();
    return _parts[looks] = Uint8List.fromList(<int>[
      for (int z = 0; z < wide; z++)
        for (int x = 0; x < wide; x++) _mixed(looks, x, z),
    ]);
  }

  /// The field of one [salt]. The tile lies at the origin of the first one.
  Sample at(int salt) {
    final int key = salt & 0x7fffffff, wide = _pitch + 1;
    final double pitch = _pitch.toDouble(), step = _size / NoiseAtlas._extent;
    final double left = key % 1009 / 1009 * pitch, top = key % 997 / 997 * pitch;
    int look(int column, int row) {
      int roll = (column * 73856093 ^ row * 19349663 ^ (key & 0xffff) * 83492791) & 0x7fffffff;
      roll = (roll ^ roll >> 13) * 1103 & 0x7fffffff;
      return (roll >> 5 ^ roll >> 17) & _looks - 1;
    }

    // Neighbouring pixels lie in the same part.
    double lastColumn = double.nan, lastRow = double.nan;
    int looks = 0;
    Uint8List? part;
    return (double x, double z) {
      if (!x.isFinite || !z.isFinite) return double.nan;
      final double a = x * step + left, b = z * step + top;
      final double column = (a / pitch).floorToDouble(), row = (b / pitch).floorToDouble();
      if (column != lastColumn || row != lastRow) {
        lastColumn = column;
        lastRow = row;
        final int i = column.toInt(), j = row.toInt();
        looks = ((look(i, j) * _looks + look(i + 1, j)) * _looks + look(i, j + 1)) * _looks + look(i + 1, j + 1);
        part = null;
      }
      final double u = math.min(math.max(a - column * pitch, 0), pitch), v = math.min(math.max(b - row * pitch, 0), pitch);
      final int i = math.min(u.toInt(), _pitch - 1), j = math.min(v.toInt(), _pitch - 1);
      final double dx = u - i, dz = v - j;
      final int nw, ne, sw, se;
      // A null check costs a browser far less than a test for the type.
      final Uint8List? drawn = part ??= _part(looks);
      if (drawn != null) {
        final int k = j * wide + i;
        nw = drawn[k];
        ne = drawn[k + 1];
        sw = drawn[k + wide];
        se = drawn[k + wide + 1];
      } else {
        nw = _mixed(looks, i, j);
        ne = _mixed(looks, i + 1, j);
        sw = _mixed(looks, i, j + 1);
        se = _mixed(looks, i + 1, j + 1);
      }
      return ((nw * (1 - dx) + ne * dx) * (1 - dz) + (sw * (1 - dx) + se * dx) * dz) / 255;
    };
  }
}
