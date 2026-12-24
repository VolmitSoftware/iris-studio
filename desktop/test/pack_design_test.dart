import 'package:iris_studio/atlas.dart' show Json;

import 'desktop_widgets.dart';
import 'editing.dart';

const Json _policy = <String, dynamic>{'rainfall': 1};

void main() {
  testWidgets('every editor is on the Design tab of Pack', (WidgetTester tester) async {
    final EditingDesk desk = EditingDesk(tester);
    await desk.openAll(editingPack());
    final List<String> wrong = <String>[];
    for (final Editing it in editings) {
      await desk.design(it.file, it.part);
      void check(String step) {
        final Object? error = tester.takeException();
        if (error != null) wrong.add('${it.name}: $step throws ${'$error'.split('\n').first}');
      }

      check('open');
      for (final String step in it.steps) {
        if (!desk.has(step)) {
          wrong.add('${it.name}: no $step');
          continue;
        }
        await desk.pressHere(step);
        check(step);
      }
    }
    expect(wrong, isEmpty);
    await desk.close();
  });

  testWidgets('the tab stays on the editor chosen last', (WidgetTester tester) async {
    final EditingDesk desk = EditingDesk(tester);
    await desk.openAll(editingPack());
    await desk.design('biomes/meadow.json', 'Materials');
    expect(desk.has('Layer 2'), isTrue);
    await desk.design('biomes/grotto.json');
    expect(desk.has('Cave ceiling'), isTrue);
    // A region has no palettes and starts with its first editor.
    await desk.design('regions/hills.json');
    expect(desk.has('Create biome'), isTrue);
    await desk.design('biomes/meadow.json');
    expect(desk.has('Layer 2'), isTrue);
    await desk.close();
  });

  testWidgets('water that comes from above leads to where it is set', (WidgetTester tester) async {
    final EditingDesk desk = EditingDesk(tester);
    final Map<String, Object> files = editingPack();
    files['biomes/meadow.json'] = <String, dynamic>{...files['biomes/meadow.json']! as Json, 'hydrologyPolicy': _policy};
    await desk.openAll(files);
    await desk.design('biomes/meadow.json', 'Water');
    await desk.pressHere('Hills');
    expect(desk.controls, contains('Region Hills'));
    expect(desk.has('Cave pools'), isTrue, reason: 'still the water editor');
    await desk.close();
  });
}
