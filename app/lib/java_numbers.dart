import 'dart:math' as math;

/// A Java long in two halves, because a browser has no 64-bit integers.
final class Long {
  final int high, low;
  const Long(this.high, this.low);

  factory Long.of(int value) => Long(((value - value % _half) ~/ _half) % _half, value % _half);

  /// From hexadecimal digits.
  factory Long.parse(String digits) {
    final String all = digits.padLeft(16, '0');
    return Long(int.parse(all.substring(0, 8), radix: 16), int.parse(all.substring(8), radix: 16));
  }

  static const int _half = 0x100000000;

  Long operator +(Long other) {
    final int sum = low + other.low;
    return Long((high + other.high + (sum >= _half ? 1 : 0)) % _half, sum % _half);
  }

  Long operator *(Long other) {
    // Four digits of 16 bits, so that no product leaves the exact numbers of a double.
    final int a0 = low & 0xffff, a1 = low >>> 16, a2 = high & 0xffff, a3 = high >>> 16;
    final int b0 = other.low & 0xffff, b1 = other.low >>> 16, b2 = other.high & 0xffff, b3 = other.high >>> 16;
    final int c0 = a0 * b0;
    final int c1 = c0 ~/ 0x10000 + a0 * b1 + a1 * b0;
    final int c2 = c1 ~/ 0x10000 + a0 * b2 + a1 * b1 + a2 * b0;
    final int c3 = c2 ~/ 0x10000 + a0 * b3 + a1 * b2 + a2 * b1 + a3 * b0;
    return Long((c3 % 0x10000) * 0x10000 + c2 % 0x10000, (c1 % 0x10000) * 0x10000 + c0 % 0x10000);
  }

  Long operator ^(Long other) => Long(_unsigned(high ^ other.high), _unsigned(low ^ other.low));
  Long operator |(Long other) => Long(_unsigned(high | other.high), _unsigned(low | other.low));
  Long operator &(Long other) => Long(_unsigned(high & other.high), _unsigned(low & other.low));

  Long operator >>>(int count) => count == 0
      ? this
      : count >= 32
      ? Long(0, high >>> (count - 32))
      : Long(high >>> count, (high % (1 << count)) * (1 << (32 - count)) + (low >>> count));

  Long operator <<(int count) => count == 0
      ? this
      : count >= 32
      ? Long((low * _power(count - 32)) % _half, 0)
      : Long((high * _power(count)) % _half + low ~/ _power(32 - count), (low * _power(count)) % _half);

  Long operator >>(int count) => high < 0x80000000
      ? this >>> count
      : (this >>> count) | (const Long(0xffffffff, 0xffffffff) << (64 - count));

  static int _power(int count) => math.pow(2, count).toInt();
  static int _unsigned(int value) => value % _half;

  /// The lower half with its sign, as a cast to int gives it.
  int toInt() => low >= 0x80000000 ? low - _half : low;

  double toDouble() => (high >= 0x80000000 ? high - _half : high) * 4294967296.0 + low;

  @override
  bool operator ==(Object other) => other is Long && other.high == high && other.low == low;

  @override
  int get hashCode => Object.hash(high, low);

  @override
  String toString() => '${high.toRadixString(16)}${low.toRadixString(16).padLeft(8, '0')}';
}

/// The numbers of java.util.Random for the same seed.
class JavaRandom {
  static const Long _factor = Long(0x5, 0xdeece66d), _bits = Long(0xffff, 0xffffffff);
  Long _state;
  JavaRandom(Long seed) : _state = (seed ^ _factor) & _bits;

  int _next(int bits) {
    _state = (_state * _factor + const Long(0, 11)) & _bits;
    return (_state >>> (48 - bits)).low;
  }

  double nextDouble() => (_next(26) * 0x8000000 + _next(27)) / 0x20000000000000;
  bool nextBool() => _next(1) == 1;
}

double hypotenuse(double a, double b) => math.sqrt(a * a + b * b);

/// Rounds a half to the even neighbour, as Math.rint does.
double roundHalfEven(double value) {
  final double low = value.floorToDouble(), over = value - low;
  if (over != .5) return over < .5 ? low : low + 1;
  return low.remainder(2) == 0 ? low : low + 1;
}
