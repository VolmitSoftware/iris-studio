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

  testWidgets('house shortcuts edit only their own param and undo restores the range', (WidgetTester tester) async {
    final desk = EditingDesk(tester, engine: false);
    await desk.openAll(editingPack());
    for (final (template, key) in [('Crooked house', 'crooked'), ('Domed tower', 'domed')]) {
      await desk.make('Recipe', template, key);
      await desk.press('Params');
      Object? value(String name) {
        final params = desk.pack.read('procedural/$key.json')['params'] as List<dynamic>;
        return params.firstWhere((p) => p['name'] == name)['value'];
      }
      expect(value('crookedness'), key == 'domed' ? 0 : [0, 2]);
      final roof = value('roof_bend');
      dynamic lean() => (desk.pack.read('procedural/$key.json')['params'] as List<dynamic>).firstWhere((p) => p['name'] == 'crookedness')['formula'];
      await desk.press('Weighted');
      expect(lean()['operation'], 'PICK');
      expect(lean()['enabled'], isTrue);
      await desk.press('Slight');
      expect(value('crookedness'), 1);
      expect(lean()['enabled'], isFalse);
      await desk.press('Far wall');
      expect(value('layout'), 2);
      await desk.press('Bare');
      expect(value('decor'), 0);
      expect(value('roof_bend'), roof);
      await desk.press('Undo');
      expect(value('decor'), [1, 3]);
      expect(value('layout'), 2);
      Json param(String name) => (desk.pack.read('procedural/$key.json')['params'] as List<dynamic>).firstWhere((p) => p['name'] == name);
      await desk.press('Bent');
      expect(value('roof_bend'), 4);
      if (key == 'crooked') expect(value('roof_tilt'), 1);
      await desk.press('Level');
      expect(value('roof_bend'), 0);
      if (key == 'crooked') expect(value('roof_tilt'), 0);
      await desk.press('Gentle');
      expect(value('roof_bend'), 1);
      await desk.press('Vary roof');
      expect(value('roof_bend'), [2, 4]);
      final walls = param('crookedness');
      final before = param('roof_bend');
      Json house() => desk.pack.read('procedural/$key.json')['parts'][0]['building'];
      expect(house()['roofSalt'], 1);
      expect(house()['furnitureSalt'], 1);
      await desk.press('Reroll roof');
      expect(house()['roofSalt'], 2);
      expect(house()['furnitureSalt'], 1);
      final rerolled = param('roof_bend');
      expect(rerolled['formula']['salt'], 1);
      expect(param('decor').containsKey('formula'), isFalse);
      await desk.press('Reroll decor');
      expect(house()['roofSalt'], 2);
      expect(house()['furnitureSalt'], 2);
      expect(param('decor')['formula']['salt'], 1);
      expect(param('layout').containsKey('formula'), isFalse);
      expect(param('roof_bend'), rerolled);
      expect(param('crookedness'), walls);
      await desk.press('Undo');
      expect(param('decor').containsKey('formula'), isFalse);
      await desk.press('Undo');
      expect(param('roof_bend'), before);
      expect(house()['roofSalt'], 1);
      expect(house()['furnitureSalt'], 1);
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
      expect(desk.has('Block replacements'), isTrue, reason: '$template opens on Design');
    }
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
