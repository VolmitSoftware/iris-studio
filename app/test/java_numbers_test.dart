import 'dart:math' as math;

import 'package:iris_studio/java_numbers.dart';
import 'package:test/test.dart';

BigInt big(Long value) => (BigInt.from(value.high) << 32) + BigInt.from(value.low);

void main() {
  test('A long counts as in Java', () {
    final math.Random random = math.Random(5);
    final BigInt all = (BigInt.one << 64) - BigInt.one;
    for (int round = 0; round < 500; round++) {
      final Long a = Long(random.nextInt(0x100000000), random.nextInt(0x100000000)),
          b = Long(random.nextInt(0x100000000), random.nextInt(0x100000000));
      final int count = random.nextInt(63) + 1;
      expect(big(a + b), (big(a) + big(b)) & all);
      expect(big(a * b), (big(a) * big(b)) & all);
      expect(big(a ^ b), big(a) ^ big(b));
      expect(big(a | b), big(a) | big(b));
      expect(big(a & b), big(a) & big(b));
      expect(big(a >>> count), big(a) >> count, reason: '$a >>> $count');
      expect(big(a << count), (big(a) << count) & all, reason: '$a << $count');
      expect(big(a >> count), (big(a).toSigned(64) >> count) & all, reason: '$a >> $count');
      expect(a.toInt(), big(a).toSigned(32).toInt());
      expect(Long.parse(big(a).toRadixString(16)), a);
    }
    expect(Long.of(-3), const Long(0xffffffff, 0xfffffffd));
    expect(Long.of(-3).toDouble(), -3);
  });

  test('A half rounds to the even neighbour', () {
    expect(<double>[.5, 1.5, -.5, -1.5, 2.4, -2.6].map(roundHalfEven), <double>[0, 2, 0, -2, 2, -3]);
  });
}
