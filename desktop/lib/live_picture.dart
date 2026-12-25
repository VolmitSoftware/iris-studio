import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:iris_studio/pixels.dart';
import 'package:iris_studio/surface.dart';

import 'region_stage.dart';

/// The picture that a stage paints for one view, and when it has to paint again.
class LivePicture extends ChangeNotifier {
  LiveCamera? _live;
  bool _stale = true;
  RegionWindow? _window;

  /// The last picture of this view, and where it lies in the coordinates that the view zooms and moves.
  ({ImageStage stage, ui.Image image, Rect source, Rect place})? _last;
  Timer? _rest;

  /// Whether the view shows pictures of a stage, or software has not replaced the last one yet.
  bool get shows => _live != null || _last != null;

  /// Follows the camera of a stage, or none while software draws.
  void take(LiveCamera? camera) {
    final LiveCamera? live = camera?.stage is ImageStage ? camera : null;
    if (live == _live) return;
    _leave();
    _live = live;
    _stale = true;
    live?.redraw = () {
      _stale = true;
      _rest?.cancel();
      live.picture = null;
      notifyListeners();
    };
  }

  /// Software has drawn what the view shows now.
  void leave() {
    if (_live != null) return;
    _last?.stage.hide();
    _last = null;
  }

  void _leave() {
    _rest?.cancel();
    _live?.redraw = null;
  }

  /// A view that opens with the same camera starts with this copy.
  void _copy(LiveCamera live, TerrainFrame frame) => unawaited((live.stage as ImageStage)
      .copy(live, frame.widthUnits, frame.heightUnits)
      .then((Pixels? image) {
    if (image != null && (_live != live || !_stale)) live.picture = () => image;
  }));

  /// Closes the view of [frame].
  void close(TerrainFrame frame) {
    final LiveCamera? live = _live;
    _leave();
    if (live != null && live.walk == null && !live.moving && !_stale && live.picture == null) _copy(live, frame);
    super.dispose();
  }

  /// Paints what the view shows now, unless the last picture is of that.
  void _paint(TerrainFrame frame, RegionWindow window, Rect place) {
    final LiveCamera? live = _live;
    if (live == null) return;
    final ImageStage stage = live.stage as ImageStage;
    if ((_stale || window != _window) && stage.paint(live, window) == Painted.done) {
      _stale = false;
      _window = window;
      _last = (stage: stage, image: stage.image!, source: stage.source, place: place);
      _rest?.cancel();
      if (live.walk == null && !live.moving && live.picture == null) {
        _rest = Timer(const Duration(milliseconds: 300), () => _copy(live, frame));
      }
    }
  }
}

/// Draws every pixel of the display once, however far the view is zoomed in.
class LivePainter extends CustomPainter {
  final LivePicture picture;
  final TerrainFrame frame;
  final TransformationController camera;
  final double ratio;

  /// Draws until the stage has painted for this view.
  final CustomPainter before;
  LivePainter(this.picture, this.frame, this.camera, this.ratio, this.before)
    : super(repaint: Listenable.merge(<Listenable>[picture, camera]));

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final double zoom = camera.value.getMaxScaleOnAxis();
    final Offset shift = Offset(camera.value.entry(0, 3), camera.value.entry(1, 3));
    final double fit = math.min(size.width / frame.widthUnits, size.height / frame.heightUnits);
    final double scale = zoom * ratio;
    final RegionWindow window = (
      width: (size.width * ratio).ceil(),
      height: (size.height * ratio).ceil(),
      scale: fit * scale,
      x: (size.width - fit * frame.widthUnits) / 2 * scale + shift.dx * ratio,
      y: (size.height - fit * frame.heightUnits) / 2 * scale + shift.dy * ratio,
    );
    picture._paint(frame, window,
        Rect.fromLTWH(-shift.dx / zoom, -shift.dy / zoom, window.width / scale, window.height / scale));
    if (picture._last case (stage: _, :final ui.Image image, :final Rect source, :final Rect place)?) {
      // A view between two pixels must not hit the border of texels everywhere.
      canvas.drawImageRect(image, source, place.translate(.01 / scale, .01 / scale), Paint());
    } else {
      before.paint(canvas, size);
    }
  }

  @override
  bool shouldRepaint(LivePainter old) =>
      picture != old.picture || frame.live != old.frame.live || ratio != old.ratio;
}
