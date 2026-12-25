import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
// ignore: unused_import
import 'package:iris_studio/java_numbers.dart' deferred as any;

/// flutter_test answers every request with 400. A clean checkout still has to
/// download the Minecraft textures these tests draw with.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = null;
  // Dart loads all deferred libraries with the first one, and later loads wait in the zone of that one.
  // Each test has its own clock, so this zone gives the work to the zone that waits.
  await runZoned(any.loadLibrary, zoneSpecification: ZoneSpecification(
    scheduleMicrotask: (Zone self, ZoneDelegate parent, Zone zone, void Function() work) =>
        Zone.current == self ? parent.scheduleMicrotask(zone, work) : Zone.current.scheduleMicrotask(work),
  ));
  await testMain();
}
