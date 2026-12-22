import 'dart:math' as math;

import 'package:arcane_ui/arcane_ui.dart';

import 'choices.dart';
import 'studio_theme.dart';

typedef RenderWidget<H> = H Function(Widget child);

/// One opening of the picker. The host draws the field and the visible rows
/// and keeps the keyboard, focus and roles native to its platform.
class ChoiceBox {
  final String title;
  final ChoiceCursor cursor;
  final double height, rowHeight;
  final StudioColors colors;
  final void Function(String value) pick;
  final Widget Function(int index) row;

  /// Follows the typed text, so the host builds it again after a keystroke.
  final Widget? Function() footer;

  /// Whether the control that opened the picker is in front again after it
  /// closes. Another dialog can take its place.
  final bool Function() returns;
  const ChoiceBox({
    required this.title,
    required this.cursor,
    required this.height,
    required this.rowHeight,
    required this.colors,
    required this.pick,
    required this.row,
    required this.footer,
    required this.returns,
  });

  static const String field = 'Search choices';
  static const String empty = 'No matching choices.';
  static const double fieldHeight = 28, lineHeight = 16, footerHeight = 28;
  static const double gap = 5;

  static double frame({required bool footer}) =>
      fieldHeight + lineHeight + gap * 2 + (footer ? footerHeight + gap : 0);

  double get listHeight =>
      math.max(rowHeight, height - frame(footer: footer() != null));

  int get page => math.max(1, listHeight ~/ rowHeight);

  String get count {
    final int rows = cursor.rows.length;
    return rows == 1 ? '1 choice' : '$rows choices';
  }

  double _limit(double top) =>
      top.clamp(0, math.max(0, cursor.rows.length * rowHeight - listHeight));

  /// The offset that shows the active row in the middle of the list.
  double get center =>
      _limit((cursor.active + .5) * rowHeight - listHeight / 2);

  /// The nearest offset that shows the whole active row.
  double reveal(double top) {
    if (cursor.active < 0) return _limit(top);
    final double row = cursor.active * rowHeight;
    return _limit(top.clamp(math.min(row, row + rowHeight - listHeight), row));
  }

  /// The rows on screen, with [spare] rows more on each side.
  (int, int) window(double top, {int spare = 3}) => (
    math.max(0, top ~/ rowHeight - spare),
    math.min(
      cursor.rows.length,
      ((top + listHeight) / rowHeight).ceil() + spare,
    ),
  );
}

const Slot<ChoiceBox> choiceSlot = Slot<ChoiceBox>('iris.studio.choices');
