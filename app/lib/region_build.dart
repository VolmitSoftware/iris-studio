import 'dart:async';

import 'mesh_server.dart';
import 'region_mesh.dart' show MeshPart;
import 'sketch_codec.dart';
import 'sketch_thread.dart';

/// The page's end of a mesh worker. A worker builds one volume and closes. One
/// that breaks or falls silent ends in a single [failed].
class RegionBuild {
  static const int _quietBeats = 2;
  final void Function(MeshSection) section;
  final void Function(MeshPart) finished;
  final void Function() failed;
  final Duration beat;
  SketchPort? _port;
  Timer? _pulse;
  int _quiet = 0;
  bool _over = false;

  /// The worker starts while the page still puts [request] together.
  RegionBuild(OpenPort open, Future<Parcel> request,
      {required this.section,
      required this.finished,
      required this.failed,
      this.beat = const Duration(seconds: 5)}) {
    unawaited(_start(open, request));
  }

  Future<void> _start(OpenPort open, Future<Parcel> request) async {
    SketchPort? port;
    try {
      port = await open(_receive, _fail);
    } catch (_) {
      port = null;
    }
    if (_over) return port?.close();
    if (port == null) return _fail();
    _port = port;
    final Parcel volume = await request;
    if (_over) return;
    port.post('mesh', 0, volume);
    // Beats are counted, not timed, so a sleeping computer is no failure.
    _pulse = Timer.periodic(beat, (Timer _) {
      if (++_quiet > _quietBeats) _fail();
    });
  }

  void _receive(String op, int id, Parcel parcel) {
    if (_over) return;
    _quiet = 0;
    if (op == 'section') return section(readSection(parcel));
    final MeshPart part = MeshPart.values[parcel.meta['part']];
    if (part == MeshPart.values.last) stop();
    finished(part);
  }

  void _fail() {
    if (_over) return;
    stop();
    failed();
  }

  void stop() {
    _over = true;
    _pulse?.cancel();
    _port?.close();
    _port = null;
  }
}
