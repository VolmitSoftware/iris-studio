import 'dart:io';

import 'package:flutter/services.dart';

/// Hands over the `iris-studio://pair` links that macOS opens Studio with. One can arrive before
/// the editor is there.
class PairingLaunch {
  static const MethodChannel _channel = MethodChannel('iris.studio/pairing');
  int _generation = 0;

  Future<void> watch(void Function(String link)? open) async {
    if (!Platform.isMacOS) return;
    final int generation = ++_generation;
    if (open == null) {
      _channel.setMethodCallHandler(null);
      return;
    }
    _channel.setMethodCallHandler((MethodCall call) async {
      if (call.method == 'open' && call.arguments is String) open(call.arguments as String);
    });
    final String? waiting = await _channel.invokeMethod<String>('ready');
    if (waiting != null && generation == _generation) open(waiting);
  }
}
