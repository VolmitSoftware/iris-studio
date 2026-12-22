import 'dart:async';
import 'dart:js_interop';

import 'package:iris_studio/region.dart' show RegionCrop;
import 'package:iris_studio/surface.dart';
import 'package:web/web.dart' as web;

import 'app_data.dart';
import 'region_stage.dart' deferred as gpu;

enum Painted {
  done,

  /// The GPU still works on the last frame.
  later,

  missing,
}

/// A stage that paints into a canvas of the page.
abstract interface class CanvasStage implements RegionStage {
  /// Draws [crop] of the frame of [camera], or all of it as [width] x [height].
  Painted paint(web.HTMLCanvasElement target, LiveCamera camera, RegionCrop? crop, int width, int height);
}

/// Loads the GPU view with the first volume, so a visit without one stays small.
class GpuHost implements RegionHost {
  @override
  Future<RegionStage?> open(void Function() changed) async {
    try {
      unawaited(workerScript(WorkerScript.mesh));
      await gpu.loadLibrary().timeout(const Duration(seconds: 20));
      return gpu.openStage(changed);
    } catch (error) {
      web.console.warn('Volumes are drawn without the GPU: $error'.toJS);
      return null;
    }
  }
}
