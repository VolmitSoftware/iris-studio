import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart' as flutter;

export 'package:flutter_test/flutter_test.dart' hide testWidgets;

/// flutter_test reports Android, which gives controls 44 px touch targets.
/// Studio is a desktop app.
void testWidgets(
  String name,
  flutter.WidgetTesterCallback body, {
  bool? skip,
  flutter.Timeout? timeout,
}) => flutter.testWidgets(
  name,
  body,
  skip: skip,
  timeout: timeout,
  variant: flutter.TargetPlatformVariant.only(TargetPlatform.macOS),
);
