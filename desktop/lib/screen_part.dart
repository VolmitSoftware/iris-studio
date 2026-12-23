import 'package:arcane_ui/arcane_ui.dart' as arcane show Widget;
import 'package:flutter/widgets.dart';
import 'package:iris_studio/screen_part.dart';

class NativePart extends StatefulWidget {
  final ScreenPart part;
  final Widget Function(arcane.Widget) render;
  const NativePart(this.part, this.render, {super.key});
  @override
  State<NativePart> createState() => _NativePartState();
}

class _NativePartState extends State<NativePart> {
  late Widget _child = _render();
  Widget _render() => widget.render(widget.part.build());

  @override
  void didUpdateWidget(NativePart oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.part.inputs != widget.part.inputs) _child = _render();
  }

  @override
  void reassemble() {
    super.reassemble();
    _child = _render();
  }

  @override
  Widget build(BuildContext context) => _child;
}
