import 'dart:math' as math;
import 'dart:typed_data';

const List<int> _runs = <int>[
  3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, 31, 35, 43, 51, 59, 67, 83, 99, 115, 131, 163, 195, 227, 258,
];
const List<int> _runBits = <int>[
  0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2, 3, 3, 3, 3, 4, 4, 4, 4, 5, 5, 5, 5, 0,
];
const List<int> _steps = <int>[
  1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33, 49, 65, 97, 129, 193, 257, 385, 513, 769, //
  1025, 1537, 2049, 3073, 4097, 6145, 8193, 12289, 16385, 24577,
];
const List<int> _stepBits = <int>[
  0, 0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 7, 8, 8, 9, 9, 10, 10, 11, 11, 12, 12, 13, 13,
];
const List<int> _order = <int>[16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15];

const FormatException _damaged = FormatException('Damaged compressed data');

/// The content of raw deflate data. With a [size] it ends there and may not
/// be shorter.
Uint8List inflate(Uint8List data, [int? size]) {
  // One bit pair writes at most 258 bytes, so a larger size is false.
  if (size != null && size > data.length * 1032) throw _damaged;
  return _Inflater(data, size).run();
}

/// Every value of the next [bits] bits names a symbol and its own length.
class _Codes {
  final int bits;
  final Uint16List table;
  _Codes._(this.bits, this.table);

  factory _Codes(Uint8List lengths, int from, int to) {
    final Uint16List count = Uint16List(16), next = Uint16List(16);
    for (int i = from; i < to; i++) {
      count[lengths[i]]++;
    }
    int bits = 15;
    while (bits > 1 && count[bits] == 0) {
      bits--;
    }
    int code = 0;
    for (int length = 1; length <= bits; length++) {
      next[length] = code;
      code = code + count[length] << 1;
    }
    if (code > 2 << bits) throw _damaged;
    final Uint16List table = Uint16List(1 << bits);
    for (int i = from; i < to; i++) {
      final int length = lengths[i];
      if (length == 0) continue;
      int turned = 0;
      for (int bit = 0, rest = next[length]++; bit < length; bit++, rest >>= 1) {
        turned = turned << 1 | rest & 1;
      }
      for (int at = turned; at < table.length; at += 1 << length) {
        table[at] = i - from << 4 | length;
      }
    }
    return _Codes._(bits, table);
  }

  static final _Codes fixed = _Codes(_plain, 0, 288), fixedSteps = _Codes(_plain, 288, 318);
  static final Uint8List _plain = Uint8List(318)
    ..fillRange(0, 144, 8)
    ..fillRange(144, 256, 9)
    ..fillRange(256, 280, 7)
    ..fillRange(280, 288, 8)
    ..fillRange(288, 318, 5);
}

class _Inflater {
  final Uint8List _data;
  final int? _size;
  Uint8List _out;
  int _end = 0, _at = 0, _held = 0, _bits = 0;
  _Inflater(this._data, this._size) : _out = Uint8List(_size ?? math.max(64, _data.length * 4));

  bool get _full => _end == _size;

  int _take(int count) {
    while (_bits < count) {
      if (_at >= _data.length) throw _damaged;
      _held |= _data[_at++] << _bits;
      _bits += 8;
    }
    final int value = _held & (1 << count) - 1;
    _held >>= count;
    _bits -= count;
    return value;
  }

  int _symbol(_Codes codes) {
    while (_bits < codes.bits && _at < _data.length) {
      _held |= _data[_at++] << _bits;
      _bits += 8;
    }
    final int found = codes.table[_held & codes.table.length - 1], length = found & 15;
    if (length == 0 || length > _bits) throw _damaged;
    _held >>= length;
    _bits -= length;
    return found >> 4;
  }

  Uint8List run() {
    bool last = false;
    while (!last && !(_full && _end > 0)) {
      last = _take(1) == 1;
      switch (_take(2)) {
        case 0:
          _stored();
        case 1:
          _packed(_Codes.fixed, _Codes.fixedSteps);
        case 2:
          final (_Codes codes, _Codes steps) = _read();
          _packed(codes, steps);
        default:
          throw _damaged;
      }
    }
    if (_size != null && !_full) throw _damaged;
    return _full ? _out : Uint8List.fromList(Uint8List.sublistView(_out, 0, _end));
  }

  /// Makes room for [count] more bytes and returns how many of them count.
  int _room(int count) {
    if (_size case final int size?) return math.min(count, size - _end);
    if (_end + count > _out.length) {
      _out = Uint8List(math.max(_end + count, _out.length * 2))..setRange(0, _end, _out);
    }
    return count;
  }

  void _stored() {
    _at -= _bits >> 3;
    _held = _bits = 0;
    if (_at + 4 > _data.length) throw _damaged;
    final int length = _data[_at] | _data[_at + 1] << 8;
    if (length ^ (_data[_at + 2] | _data[_at + 3] << 8) != 0xffff) throw _damaged;
    _at += 4;
    if (_at + length > _data.length) throw _damaged;
    final int count = _room(length);
    _out.setRange(_end, _end + count, _data, _at);
    _end += count;
    _at += length;
  }

  (_Codes, _Codes) _read() {
    final int codes = _take(5) + 257, steps = _take(5) + 1, given = _take(4) + 4;
    final Uint8List lengths = Uint8List(320);
    for (int i = 0; i < given; i++) {
      lengths[_order[i]] = _take(3);
    }
    final _Codes packed = _Codes(lengths, 0, 19);
    lengths.fillRange(0, 19, 0);
    for (int i = 0; i < codes + steps;) {
      final int symbol = _symbol(packed);
      if (symbol < 16) {
        lengths[i++] = symbol;
        continue;
      }
      if (symbol == 16 && i == 0) throw _damaged;
      final int value = symbol == 16 ? lengths[i - 1] : 0;
      final int end = i + (symbol == 16 ? _take(2) + 3 : symbol == 17 ? _take(3) + 3 : _take(7) + 11);
      if (end > codes + steps) throw _damaged;
      lengths.fillRange(i, end, value);
      i = end;
    }
    return (_Codes(lengths, 0, codes), _Codes(lengths, codes, codes + steps));
  }

  /// Codes are looked up with more bits than they have, so the last ones
  /// look a little beyond the end.
  int _past(int at) => at < _data.length + 8 ? 0 : throw _damaged;

  @pragma('dart2js:index-bounds:trust')
  void _packed(_Codes codes, _Codes steps) {
    final Uint8List data = _data;
    final Uint16List table = codes.table, stepTable = steps.table;
    final int mask = table.length - 1, stepMask = stepTable.length - 1;
    int at = _at, held = _held, bits = _bits, end = _end;
    while (true) {
      while (bits < 15) {
        held |= (at < data.length ? data[at] : _past(at)) << (bits & 31);
        at++;
        bits += 8;
      }
      int found = table[held & mask], length = found & 15;
      if (length == 0) throw _damaged;
      held >>= length;
      bits -= length;
      int symbol = found >> 4;
      if (symbol < 256) {
        if (end == _out.length) {
          _end = end;
          if (_room(1) == 0) break;
        }
        _out[end++] = symbol;
        continue;
      }
      if (symbol == 256) break;
      if ((symbol -= 257) > 28) throw _damaged;
      int extra = _runBits[symbol];
      while (bits < 15 + extra) {
        held |= (at < data.length ? data[at] : _past(at)) << (bits & 31);
        at++;
        bits += 8;
      }
      int run = _runs[symbol] + (held & (1 << extra) - 1);
      held >>= extra;
      bits -= extra;
      found = stepTable[held & stepMask];
      length = found & 15;
      if (length == 0) throw _damaged;
      held >>= length;
      bits -= length;
      if ((symbol = found >> 4) > 29) throw _damaged;
      extra = _stepBits[symbol];
      while (bits < extra) {
        held |= (at < data.length ? data[at] : _past(at)) << (bits & 31);
        at++;
        bits += 8;
      }
      final int from = end - _steps[symbol] - (held & (1 << extra) - 1);
      held >>= extra;
      bits -= extra;
      if (from < 0) throw _damaged;
      _end = end;
      run = _room(run);
      final Uint8List out = _out;
      for (int i = 0; i < run; i++) {
        out[end + i] = out[from + i];
      }
      end += run;
      if (end == _size) break;
    }
    _at = at - (bits >> 3);
    if (_at > data.length) throw _damaged;
    _bits = bits & 7;
    _held = held & (1 << _bits) - 1;
    _end = end;
  }
}
