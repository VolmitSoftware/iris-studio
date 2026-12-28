import 'dart:typed_data';

import 'desktop_widgets.dart';
import 'server_desk.dart';

void main() {
  late ServerDesk desk;

  Future<void> start(WidgetTester tester) async {
    desk = ServerDesk(tester, ServerHost(MemoryIris(<String, Map<String, Uint8List>>{'frost': madePack('frost', 'Frost')})));
    await desk.begin();
    await desk.openPack('frost');
  }

  Future<void> apply() async {
    await desk.page('Server changes');
    await desk.press('Apply to server');
    await desk.rest(16);
  }

  testWidgets('an Apply shows why a studio world did not reload and opens the setting', (WidgetTester tester) async {
    await start(tester);
    desk.iris.hotload = <String>["Studio pack update is invalid: Dimension 'frost' regions must list a region."];
    await desk.rename('One');
    expect(desk.iris.applied, 0);
    await apply();
    expect(desk.nameThere('frost'), 'One');
    expect(desk.has('Applied'), isTrue);
    expect(desk.has('Studio world not reloaded   ·   1'), isTrue);
    await desk.press('Edit Dimension One Regions');
    expect(desk.has('Studio world not reloaded   ·   1'), isFalse);

    desk.iris.hotload = <String>[];
    await desk.rename('Two');
    await apply();
    expect(desk.has('Studio world reloaded'), isTrue);
    desk.iris.hotload = null;
    await desk.rename('Three');
    await apply();
    expect(desk.nameThere('frost'), 'Three');
    expect(desk.shows('Studio world'), isFalse);
    await desk.close();
  });

  testWidgets('a refused Apply names what does not load', (WidgetTester tester) async {
    await start(tester);
    desk.iris.refuse = <String, Object?>{
      'code': 'invalid-pack',
      'problems': <String>["Dimension 'frost' regions must list a region."],
    };
    await desk.rename('One');
    await apply();
    expect(desk.nameThere('frost'), 'Frost');
    expect(desk.has('The pack does not load.'), isTrue);
    await desk.press('Edit Dimension One Regions');
    expect(desk.has('The pack does not load.'), isFalse);
    await desk.close();
  });

  testWidgets('files that run commands come with the command for another pairing', (WidgetTester tester) async {
    await start(tester);
    desk.iris.refuse = <String, Object?>{
      'code': 'scope-missing',
      'scope': 'apply:commands',
      'files': <String>['dimensions/frost.json'],
    };
    await desk.rename('One');
    await apply();
    expect(desk.shows('Apply files that run console commands'), isTrue);
    await desk.press('Copy');
    expect(desk.server.copied, <String>['/iris editor pair scopes=read,monitor,pregen,apply,apply:commands pack=frost']);
    await desk.close();
  });
}
