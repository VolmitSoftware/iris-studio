import 'package:flutter/gestures.dart' show PointerSignalEvent;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:iris_studio/still.dart';
import 'package:iris_studio/surface.dart' show studioRadius;

import 'surface.dart';

class NativeStill extends StatelessWidget {
  final Still data;
  const NativeStill(this.data, {super.key});

  void _center() => data.pressAt(data.width / 2, data.height / 2);

  KeyEventResult _key(FocusNode _, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    switch (event.logicalKey) {
      case LogicalKeyboardKey.enter || LogicalKeyboardKey.space ||
          LogicalKeyboardKey.arrowLeft || LogicalKeyboardKey.arrowRight ||
          LogicalKeyboardKey.arrowUp || LogicalKeyboardKey.arrowDown:
        _center();
        return KeyEventResult.handled;
      default:
        return KeyEventResult.ignored;
    }
  }

  @override
  Widget build(BuildContext context) {
    final double fit = data.fit(MediaQuery.devicePixelRatioOf(context));
    final bool sharp = data.region && fit > 1;
    final Widget image = Image.asset(
      'packages/iris_studio/assets/stills/${data.name}${sharp ? '-2x' : ''}.webp',
      width: data.width,
      height: data.height,
      fit: data.region ? BoxFit.contain : BoxFit.cover,
      alignment: Alignment(data.count < 2 ? 0 : 2 * data.index / (data.count - 1) - 1, 0),
      filterQuality: data.region && fit / (sharp ? 2 : 1) >= 1 ? FilterQuality.none : FilterQuality.low,
      semanticLabel: data.region ? null : data.label,
      excludeFromSemantics: data.region,
      gaplessPlayback: true,
    );
    if (!data.region) return image;
    return NativePreviewCanvas(
      data.label,
      child: Semantics(
        label: data.label,
        image: true,
        child: Focus(
          onKeyEvent: _key,
          onFocusChange: data.focus,
          child: Listener(
            behavior: HitTestBehavior.opaque,
            onPointerDown: (PointerDownEvent event) =>
                data.pressAt(event.localPosition.dx, event.localPosition.dy),
            onPointerSignal: (PointerSignalEvent event) => _center(),
            child: ClipRRect(borderRadius: BorderRadius.circular(studioRadius), child: image),
          ),
        ),
      ),
    );
  }
}
