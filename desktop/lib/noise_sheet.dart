import 'package:flutter/widgets.dart';
import 'package:iris_studio/noise_designer_sheet.dart';

Widget nativeNoiseSheet(NoiseSheet sheet, Widget child) => Transform(
  transform: Matrix4.identity()
    ..translateByDouble(sheet.x, sheet.y, 0, 1)
    ..scaleByDouble(sheet.zoom, sheet.zoom, 1, 1),
  child: CustomPaint(painter: _Lines(sheet.lines), child: child),
);

class _Lines extends CustomPainter {
  final List<SheetLine> lines;
  const _Lines(this.lines);

  @override
  void paint(Canvas canvas, Size size) {
    for (final SheetLine line in lines) {
      final Path path = Path();
      NoiseSheet.trace(line.points, move: path.moveTo, line: path.lineTo, turn: path.quadraticBezierTo);
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = line.width
          ..color = Color(line.color.value),
      );
    }
  }

  @override
  bool shouldRepaint(_Lines old) => old.lines != lines;
}
