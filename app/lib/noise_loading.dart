part of 'studio.dart';

/// The wall of every noise, and the Design tab of one.
Widget drawNoise(State<Studio> studio, double w, double h) {
  final _Studio app = studio as _Studio;
  if (app.tab == 'Noise') return app.noiseAtlasView(w, h);
  return app.fileType == 'expressions' ? app.noiseDesign(w, h) : app.noiseDesigner(w, h, app.pack.read(app.path));
}

extension _NoiseLoading on _Studio {
  Widget noiseDesk(double w, double h) => loadPart(_LaterPart.noise, h, () => noise_desk.drawNoise(this, w, h));
}
