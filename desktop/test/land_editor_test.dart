import 'package:iris_studio/atlas.dart' show Json;

import 'desk.dart';
import 'desktop_widgets.dart';

void main() {
  testWidgets('a bend that still waits is written when its page closes, unless the land is gone', (WidgetTester tester) async {
    const String region = 'regions/starter.json';
    const Json plain = <String, dynamic>{'name': 'Starter', 'landBiomes': <String>['starter']};
    const Json land = <String, dynamic>{'dimension': 'minecraft:overworld'};
    final Desk desk = Desk(tester);
    await desk.open(region, plain, part: 'Geography');
    expect(await desk.host.agent.draft!.edit!(desk.pack, desk.pack.write(region, const <String, dynamic>{'name': 'Starter', 'land': land})), isNull);
    await desk.settle();
    Future<void> bend() async {
      await tester.ensureVisible(desk.named('Bend').last);
      await tester.pump();
      await tester.drag(desk.named('Bend').last, const Offset(60, 0));
      await tester.pump(const Duration(milliseconds: 20));
    }

    await bend();
    expect(desk.pack.read(region)['land'], land);
    await desk.settle();
    expect(desk.pack.read(region)['land'], <String, dynamic>{...land, 'bend': isNot(.5)});
    await desk.press('Undo');
    expect(desk.pack.read(region)['land'], land);
    await bend();
    // Another file opens before the slider has rested.
    desk.host.agent.draft!.reveal('biomes/starter.json', 'Design');
    await desk.settle();
    expect(desk.pack.read(region)['land'], <String, dynamic>{...land, 'bend': isNot(.5)});
    await desk.press('Undo');
    expect(desk.pack.read(region)['land'], land);
    await desk.design(region, 'Geography');
    await bend();
    await tester.tap(desk.named('Undo').last);
    await desk.settle();
    expect(desk.pack.read(region), plain);
    await desk.close();
  });
}
