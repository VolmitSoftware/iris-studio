/// Lets queued events run before a long job goes on. Browsers clamp nested
/// timers to 4 ms, so the web host installs a turn that does not use one.
Future<void> Function() nextTurn = _timerTurn;

Future<void> _timerTurn() => Future<void>.delayed(Duration.zero);
