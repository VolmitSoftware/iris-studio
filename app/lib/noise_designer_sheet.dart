import 'package:arcane_ui/arcane_ui.dart';

import 'noise_designer_layout.dart' show Spot;

/// Straight pieces between [points], with round corners.
typedef SheetLine = ({List<Spot> points, Color color, double width});

/// A sheet that the host moves and scales as one piece, with lines under the
/// [child]. Children can lie anywhere on it.
class NoiseSheet {
  final double x, y, zoom;
  final List<SheetLine> lines;
  final Widget child;
  const NoiseSheet(this.x, this.y, this.zoom, this.lines, this.child);

  static const double _bend = 7;

  /// Calls [move] for the first point, then [line] and [turn] along the way.
  /// A turn names its corner first.
  static void trace(
    List<Spot> points, {
    required void Function(double x, double y) move,
    required void Function(double x, double y) line,
    required void Function(double cx, double cy, double x, double y) turn,
  }) {
    move(points.first.x, points.first.y);
    for (int i = 1; i < points.length - 1; i++) {
      final Spot before = points[i - 1], corner = points[i], after = points[i + 1];
      Spot towards(Spot other) {
        final double dx = other.x - corner.x, dy = other.y - corner.y;
        final double length = dx.abs() + dy.abs();
        final double part = length < 2 * _bend ? .5 : _bend / length;
        return (x: corner.x + dx * part, y: corner.y + dy * part);
      }

      final Spot into = towards(before), out = towards(after);
      line(into.x, into.y);
      turn(corner.x, corner.y, out.x, out.y);
    }
    line(points.last.x, points.last.y);
  }
}

const Slot<NoiseSheet> noiseSheetSlot = Slot<NoiseSheet>('iris.studio.noiseSheet');
