part of 'studio.dart';

/// Where the speed test is opened from.
extension _SpeedView on _Studio {
  /// Null where Studio has no engine of its own.
  Widget? speedTool() => host.createSpeedWorker() == null
      ? null
      : tool('Speed test', showSpeed, icon: ArcaneIcon.gauge, padding: 5, active: speedUI?.running ?? false);

  void showSpeed() => panel('Speed test', (double w, double h) => loadPart(_LaterPart.speed, h, () => speed_desk.drawSpeed(this, w, h)));

  void stopSpeed() {
    speedUI?.stop();
    speedUI = null;
  }
}
