import 'package:arcane_ui/arcane_ui.dart';
import 'package:iris_studio/choice_box.dart';
import 'package:iris_studio/choices.dart';
import 'package:iris_studio/studio_theme.dart';
import 'package:test/test.dart';

void main() {
  ChoiceBox box(int rows, String value, {double height = 354}) => ChoiceBox(
    title: 'Rows',
    cursor: ChoiceCursor(
      Choices.values([for (int i = 0; i < rows; i++) 'row_$i']),
      value,
    ),
    height: height,
    rowHeight: 30,
    colors: const StudioColors(true),
    pick: (_) {},
    row: (_) => const SizedBox.shrink(),
    footer: () => null,
    returns: () => true,
  );

  test('opens with the current value in the middle of the list', () {
    final ChoiceBox view = box(100, 'row_50');
    expect(view.listHeight, 300);
    expect(view.page, 10);
    expect(view.center, 50.5 * 30 - 150);
    expect(box(100, 'row_1').center, 0);
    expect(box(100, 'row_99').center, 2700);
    expect(box(100, '').center, 0);
    expect(box(3, 'row_2').center, 0);
  });

  test('scrolls only as far as the active row needs', () {
    final ChoiceBox view = box(100, 'row_50');
    expect(view.reveal(1400), 1400);
    expect(view.reveal(0), 51 * 30 - 300);
    expect(view.reveal(2000), 1500);
    view.cursor.type('row_9');
    expect(view.reveal(2000), 0);
  });

  test('keeps the rows in range small in a long list', () {
    final ChoiceBox view = box(4662, 'row_2000');
    final (int first, int end) = view.window(view.center);
    expect(first, lessThanOrEqualTo(2000 - 5));
    expect(end, greaterThan(2000 + 5));
    expect(end - first, lessThan(20));
    expect(view.window(0).$1, 0);
    view.cursor.type('row_4661');
    expect(view.window(0), (0, 1));
    expect(view.count, '1 choice');
  });
}
