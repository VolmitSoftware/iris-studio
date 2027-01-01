import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:iris_studio/surface.dart' show DragRows;

class NativeDragRows extends StatefulWidget {
  final DragRows rows;
  final Widget child;
  const NativeDragRows(this.rows, this.child, {super.key});

  @override
  State<NativeDragRows> createState() => _NativeDragRowsState();
}

class _NativeDragRowsState extends State<NativeDragRows> {
  bool _drags = false;

  void _start(DragStartDetails details) {
    if (widget.rows.take(details.localPosition.dy)) setState(() => _drags = true);
  }

  void _update(DragUpdateDetails details) {
    if (!_drags) return;
    final Offset at = details.localPosition;
    widget.rows.move(at.dy, over: at.dx >= 0 && at.dx < context.size!.width);
  }

  void _end({required bool dropped}) {
    if (!_drags) return;
    setState(() => _drags = false);
    widget.rows.release(dropped: dropped);
  }

  @override
  Widget build(BuildContext context) => RawGestureDetector(
    excludeFromSemantics: true,
    gestures: <Type, GestureRecognizerFactory>{
      _RowPan: GestureRecognizerFactoryWithHandlers<_RowPan>(_RowPan.new, (_RowPan pan) {
        pan
          ..onStart = _start
          ..onUpdate = _update
          ..onEnd = (_) => _end(dropped: pan._lifted);
      }),
    },
    child: Stack(
      fit: StackFit.passthrough,
      children: <Widget>[
        widget.child,
        if (_drags)
          const Positioned.fill(
            // The wheel has to reach the rows below.
            child: MouseRegion(cursor: SystemMouseCursors.grabbing, hitTestBehavior: HitTestBehavior.translucent),
          ),
      ],
    ),
  );
}

/// A drag with the left mouse button. Another button or a lost window ends it without a drop.
class _RowPan extends PanGestureRecognizer {
  bool _lifted = false;
  _RowPan() : super(supportedDevices: const <PointerDeviceKind>{PointerDeviceKind.mouse}) {
    dragStartBehavior = DragStartBehavior.down;
  }

  @override
  bool hasSufficientGlobalDistanceToAccept(PointerDeviceKind pointerDeviceKind, double? deviceTouchSlop) =>
      globalDistanceMoved > DragRows.slack;

  @override
  void handleEvent(PointerEvent event) {
    _lifted = event is PointerUpEvent;
    super.handleEvent(event);
  }
}
