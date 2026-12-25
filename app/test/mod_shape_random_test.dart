import 'package:iris_studio/mod_shape_blocks.dart';
import 'package:iris_studio/mod_shape_random.dart';
import 'package:test/test.dart';

void main() {
  test('gives the numbers of java.util.Random', () {
    final ShapeRandom random = ShapeRandom.of(42);
    expect(<int>[for (int i = 0; i < 6; i++) random.nextInt(10)], <int>[0, 3, 8, 4, 0, 5]);
    expect(ShapeRandom.of(42).nextFine(), closeTo(0.7275636800328681, 1e-16));
    expect(ShapeRandom.of(42).nextGaussian(), closeTo(1.1419053154730547, 1e-15));
    expect(ShapeRandom.of(42).nextBool(), isTrue);
  });

  test('gives other numbers for another text and the same for the same', () {
    List<int> of(String seed) {
      final ShapeRandom random = ShapeRandom(seed);
      return <int>[for (int i = 0; i < 4; i++) random.nextInt(1000)];
    }

    expect(of('test:a/1'), of('test:a/1'));
    expect(<String>{for (int i = 0; i < 50; i++) '${of('test:a/$i')}'}, hasLength(50));
  });

  test('knows what is solid and what can be replaced', () {
    for (final String each in <String>['sand', 'red_sand', 'gravel', 'white_concrete_powder', 'stone', 'oak_sign', 'cobweb', 'oak_leaves', 'mud']) {
      expect(isSolid('minecraft:$each'), isTrue, reason: each);
    }
    for (final String each in <String>['snow[layers=8]', 'short_grass', 'rail', 'torch', 'water[level=0]', 'red_carpet']) {
      expect(isSolid('minecraft:$each'), isFalse, reason: each);
    }
    expect(isReplaceable('minecraft:snow[layers=5]'), isTrue);
  });
}
