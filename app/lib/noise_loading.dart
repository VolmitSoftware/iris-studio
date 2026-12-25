part of 'studio.dart';

/// The atlas in Views, and the Design tab of a noise in Pack.
Widget drawNoise(State<Studio> studio, double w, double h) {
  final _Studio app = studio as _Studio;
  if (app.side == Side.views) return app.noiseAtlasView(w, h);
  return app.fileType == 'expressions' ? app.noiseDesign(w, h) : app.noiseDesigner(w, h, app.pack.read(app.path));
}

extension _NoiseLoading on _Studio {
  static bool _loaded = false;

  Widget noiseDesk(double w, double h) => _Loaded(
    'Loading noise…',
    h,
    () async {
      try {
        await noise_desk.loadLibrary().timeout(const Duration(seconds: 20));
        _loaded = true;
      } on Object catch (error) {
        throw AssetsUnavailable('noise', error);
      }
    },
    () => noise_desk.drawNoise(this, w, h),
    reload: host.reload,
    ready: _loaded,
  );
}
