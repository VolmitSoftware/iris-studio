import 'package:flutter/widgets.dart' show EditableText;
import 'package:iris_studio/atlas.dart' show Json;

import 'desktop_widgets.dart';
import 'editing.dart';

extension on EditingDesk {
  /// Makes a new [kind] called [name] that starts with [template].
  Future<void> make(String kind, String template, String name) async {
    await press('Pack');
    if (has('Back to Pack')) await press('Back to Pack');
    await press('New');
    await press(kind);
    await tester.enterText(find.byType(EditableText).last, name);
    await settle();
    await press('Choose start');
    await press(template);
    await press('Create');
  }

  Set<String> get files => pack.files.keys.toSet();
}

void main() {
  testWidgets('a building starts from a template by its name', (WidgetTester tester) async {
    final EditingDesk desk = EditingDesk(tester, engine: false);
    await desk.openAll(editingPack());
    for (final (String template, String name, String file) in const <(String, String, String)>[
      ('Cottage', 'My home', 'procedural/my-home.json'),
      ('Stone tower', 'Old tower', 'procedural/old-tower.json'),
      ('Ruined house', 'Oak', 'procedural/oak-2.json'),
    ]) {
      final Set<String> before = desk.files;
      await desk.make('Recipe', template, name);
      expect(desk.files.difference(before), <String>{file});
      expect(((desk.pack.read(file)['parts'] as List<dynamic>).first as Json).keys, contains('building'));
      expect(desk.has('Hierarchy'), isTrue, reason: '$template opens on Design');
    }
    await desk.close();
  });

  testWidgets('a structure starts from a template with what it places', (WidgetTester tester) async {
    final EditingDesk desk = EditingDesk(tester, engine: false);
    // One of the recipes is there already, so the hamlet takes the next key.
    await desk.openAll(<String, Object>{...editingPack(), 'procedural/my-hamlet/well.json': editingPack()['procedural/oak.json']!});
    for (final (String kind, String template, String key, Set<String> recipes) in const <(String, String, String, Set<String>)>[
      ('Structure', 'Stone circle', 'my-stone-circle', <String>{'stone', 'altar'}),
      ('Town', 'Hamlet', 'my-hamlet-2', <String>{'cottage', 'tower', 'well', 'lamp'}),
      ('Castle', 'Border fort', 'my-border-fort', <String>{'tower', 'cottage', 'well'}),
      ('Dungeon', 'Crypt', 'my-crypt', <String>{}),
    ]) {
      final Set<String> before = desk.files;
      await desk.make(kind, template, 'My ${template.toLowerCase()}');
      expect(desk.files.difference(before), <String>{
        'structures/$key.json',
        for (final String recipe in recipes) 'procedural/$key/$recipe.json',
      });
      expect(desk.has('Structure templates'), isTrue, reason: '$template opens on Design');
    }
    await desk.close();
  });

  testWidgets('a structure of pieces starts from a kit', (WidgetTester tester) async {
    final EditingDesk desk = EditingDesk(tester, engine: false);
    await desk.openAll(editingPack());
    final Set<String> before = desk.files;
    await desk.make('Structure', 'Basic dungeon', 'Vault');
    expect(desk.files.difference(before), containsAll(<String>['structures/vault-2.json', 'jigsaw-pools/vault-2/entrance.json', 'objects/vault-2/start.iob']));
    expect(desk.has('Edit start pool'), isTrue);
    await desk.close();
  });

  testWidgets('a closed row names what it refers to', (WidgetTester tester) async {
    final EditingDesk desk = EditingDesk(tester, engine: false);
    await desk.openAll(editingPack());
    await desk.design('structures/village.json');
    await desk.press('Open Buildings');
    expect(desk.has('Open Buildings 1'), isTrue);
    expect(desk.text('procedural/oak'), findsNothing);
    expect(desk.text('Oak'), findsWidgets);
    await desk.close();
  });
}
