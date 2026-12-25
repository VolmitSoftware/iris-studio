import 'dart:convert';

import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/iob.dart';
import 'package:iris_studio/preview.dart';

import 'desk.dart';
import 'desktop_widgets.dart';

void main() {
  /// The picture of a saved biome with a barrel on [ground].
  Future<String> saved(WidgetTester tester, String ground) async {
    final Desk desk = Desk(tester);
    await desk.open('biomes/meadow.json', <String, dynamic>{
      'name': 'Meadow',
      'layers': <dynamic>[
        <String, dynamic>{
          'palette': <dynamic>[<String, dynamic>{'block': ground}],
        },
      ],
      'objects': <dynamic>[
        <String, dynamic>{'place': <String>['barrel']},
      ],
    }, others: <String, Object>{
      'objects/barrel.iob': encodeFixedObject(1, 1, 1, <Voxel>[(x: 0, y: 0, z: 0, block: 'minecraft:barrel')]),
    });
    if (!desk.has('Save as template')) await desk.press('Manage resource');
    await desk.press('Save as template');
    await desk.press('Save template');
    for (int i = 0; i < 200 && desk.host.saved['templates'] == null; i++) {
      await tester.pump(const Duration(milliseconds: 10));
    }
    final Json library = jsonDecode(desk.host.saved['templates']!) as Json;
    await desk.close();
    return (library.values.single as Json)['preview'] as String;
  }

  testWidgets('a saved biome shows its land and not only what stands on it', (WidgetTester tester) async {
    expect(await saved(tester, 'minecraft:grass_block'), isNot(await saved(tester, 'minecraft:sand')));
  });
}
