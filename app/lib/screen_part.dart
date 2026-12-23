import 'package:arcane_ui/arcane_ui.dart';

/// A part of the screen that is built again only when its [inputs] change.
/// Whatever [build] shows has to be among them. A callback in there can use
/// the inputs, and reads anything else from the app when it runs.
class ScreenPart {
  final Object inputs;
  final Widget Function() build;
  const ScreenPart(this.inputs, this.build);
}

const Slot<ScreenPart> partSlot = Slot<ScreenPart>('iris.studio.part');

/// Names a list that shows what is typed. Other rows begin at the top, so a
/// list that was scrolled is mounted again for them.
class ListTop {
  Object? _shown;
  double _offset = 0;
  int _mounts = 0;

  Key keyFor(Object shown) {
    if (shown != _shown && _offset != 0) {
      _mounts++;
      _offset = 0;
    }
    _shown = shown;
    return ValueKey<int>(_mounts);
  }

  void scrolled(double offset) => _offset = offset;
}
