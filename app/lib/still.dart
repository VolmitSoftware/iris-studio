import 'package:arcane_ui/arcane_ui.dart';

/// Size of the region pictures. The sharp copy, '[name]-2x', has twice as many pixels.
const int stillWidth = 1024, stillHeight = 696;

/// A picture from assets/stills, made by app/tool/gallery.dart.
class Still {
  final String name, label;
  final double width, height;

  /// Position in a strip of square pictures. A strip of one is a region.
  final int index, count;

  /// Receives fractions of the picture's own size.
  final void Function(double u, double v)? press;
  final void Function(bool focused)? focus;
  final void Function() failed;
  const Still(
    this.name,
    this.label, {
    required this.width,
    required this.height,
    required this.failed,
    this.index = 0,
    this.count = 1,
    this.press,
    this.focus,
  });

  bool get region => press != null;

  /// Screen pixels per picture pixel, as the region view fits its frame.
  double fit(double ratio) {
    final double across = width / stillWidth, down = height / stillHeight;
    return (across < down ? across : down) * ratio;
  }

  /// Report a press at [x], [y] inside the view.
  void pressAt(double x, double y) {
    final double scale = fit(1);
    press!(.5 + (x - width / 2) / (stillWidth * scale), .5 + (y - height / 2) / (stillHeight * scale));
  }

  Widget widget() => SizedBox(
    width: region ? null : width,
    height: height,
    child: PlatformSlot(stillSlot, this, fallback: const SizedBox.shrink()),
  );
}

const Slot<Still> stillSlot = Slot<Still>('iris.studio.still');
