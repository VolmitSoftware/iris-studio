part of 'studio.dart';

/// Where the speed test is opened from.
extension _SpeedView on _Studio {
  void stopSpeed() {
    speedUI?.stop();
    speedUI = null;
  }
}
