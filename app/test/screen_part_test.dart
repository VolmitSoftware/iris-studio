import 'package:iris_studio/screen_part.dart';
import 'package:test/test.dart';

void main() {
  test('a list keeps its place on screen until it was scrolled', () {
    final ListTop top = ListTop();
    final Object first = top.keyFor('oak');
    expect(top.keyFor('oak l'), first);
    top.scrolled(120);
    expect(top.keyFor('oak l'), first);
    final Object second = top.keyFor('oak');
    expect(second, isNot(first));
    expect(top.keyFor('birch'), second);
    top.scrolled(80);
    top.scrolled(0);
    expect(top.keyFor('spruce'), second);
  });
}
