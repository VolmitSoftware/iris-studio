import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iris_studio_desktop/pairing_launch.dart';

void main() {
  const MethodChannel channel = MethodChannel('iris.studio/pairing');
  final TestDefaultBinaryMessenger messenger = TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  Future<void> link(String text) => messenger.handlePlatformMessage(
    channel.name,
    channel.codec.encodeMethodCall(MethodCall('open', text)),
    (_) {},
  );

  test('the link Studio was opened with comes first, then each that follows', () async {
    messenger.setMockMethodCallHandler(channel, (MethodCall call) async => call.method == 'ready' ? 'iris-studio://pair/a' : null);
    final List<String> links = <String>[];
    final PairingLaunch launch = PairingLaunch();
    await launch.watch(links.add);
    await link('iris-studio://pair/b');
    expect(links, <String>['iris-studio://pair/a', 'iris-studio://pair/b']);
    await launch.watch(null);
    await link('iris-studio://pair/c');
    expect(links, hasLength(2));
  }, testOn: 'mac-os');
}
