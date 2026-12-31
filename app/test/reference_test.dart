import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/bundle_io.dart';
import 'package:iris_studio/resources.dart';
import 'package:iris_studio/schema.dart';
import 'package:test/test.dart';

import '../../tool/docs/reference.dart';
import '../../tool/docs/reference.controls.dart';
import '../../tool/docs/reference.scenes.dart';
import '../../tool/docs/reference.settings.dart';

void main() {
  final ReferenceData data = ReferenceData.read('..');
  final SettingsReference settings = SettingsReference('..', data);

  test('a description becomes a whole sentence', () {
    expect(sentence('  the loot table \n of iris'), 'The loot table of Iris.');
    expect(sentence('Bends the wall \u2014 a little. Off at 0'), 'Bends the wall, a little. Off at 0.');
    expect(sentence('Which one? (both)'), 'Which one? (both)');
    expect(sentence('The colour of the neighbouring block:'), 'The color of the neighboring block.');
    expect(sentence('maxHeight is the top.'), 'maxHeight is the top.');
    expect(sentence('zoom 2 is wide.', keys: const <String>{'zoom'}), 'zoom 2 is wide.');
  });

  test('text cannot break a table or turn into markup', () {
    expect(plainText('a | b'), r'a \| b');
    expect(plainText('Use {x} and <block> here'), 'Use `{x}` and `<block>` here');
    expect(plainText('Like {"style":"FLAT","of":{"a":1}} does'), 'Like `{"style":"FLAT","of":{"a":1}}` does');
    expect(plainText('a * b_c_d'), r'a \* `b_c_d`');
    expect(plainText('`minecraft:stone` -> x'), '`minecraft:stone` to x');
    expect(plainText('lowers ponds.dryDrawdown. Then'), 'lowers `ponds.dryDrawdown`. Then');
  });

  test('an anchor keeps the key, and only avoids names that a wiki page takes', () {
    expect(anchor('dimensions', 'landChance', root: true), 'landChance');
    expect(anchor('biomes', 'name', root: true), 'biomes-name');
    expect(anchor('generatorstyle', 'zoom'), 'generatorstyle-zoom');
  });

  test('json fits on one line where it is short', () {
    expect(
      json(<String, dynamic>{
        'min': 1,
        'list': <dynamic>['a', 'b'],
        'long': <String, dynamic>{for (int i = 0; i < 9; i++) 'setting$i': i},
      }),
      '{\n  "min": 1,\n  "list": ["a", "b"],\n  "long": {\n'
      '${<String>[for (int i = 0; i < 9; i++) '    "setting$i": $i'].join(',\n')}\n  }\n}',
    );
  });

  test('every type and every shared object has exactly one place', () {
    final Schemas schemas = Schemas(repositoryBundle('..', 'iris/editor'));
    expect(settings.pages.keys, containsAll(schemas.types));
    final Set<String> anchors = <String>{};
    for (final Section section in <Section>{...settings.sections.values}) {
      expect(anchors.add('${section.page} ${section.id}'), isTrue, reason: section.id);
    }
  });

  test('every setting of a type is on its page with its limits and its default', () {
    final Map<String, String> bodies = <String, String>{for (final Page page in settings.build()) page.path: page.body};
    final String dimensions = bodies['settings/dimensions']!;
    expect(dimensions, contains('{#landChance}'));
    expect(dimensions, contains('**Land chance**'));
    expect(dimensions, contains('0 to 1'));
    expect(bodies['80-settings'], contains('](/iris/studio/settings/dimensions)'));
    for (final MapEntry<String, String> page in bodies.entries) {
      expect(page.value, isNot(contains('\u2014')), reason: page.key);
      expect(page.value, isNot(contains('null')), reason: page.key);
      final Iterable<String> ids = RegExp(r'\{#([^}]+)\}').allMatches(page.value).map((RegExpMatch m) => m[1]!);
      expect(ids.toSet().length, ids.length, reason: '${page.key} has an anchor twice');
    }
  });

  test('every link into the reference has a target', () {
    final Map<String, Set<String>> ids = <String, Set<String>>{
      for (final Page page in settings.build())
        page.path: RegExp(r'\{#([^}]+)\}').allMatches(page.body).map((RegExpMatch m) => m[1]!).toSet(),
    };
    for (final Page page in settings.build()) {
      for (final RegExpMatch link in RegExp(r'\]\(/iris/studio/((?:settings/|80-settings)[^)#]*)(?:#([^)]+))?\)').allMatches(page.body)) {
        expect(ids.keys, contains(link[1]), reason: '${page.path}: ${link[0]}');
        if (link[2] case final String id) expect(ids[link[1]], contains(id), reason: '${page.path}: ${link[0]}');
      }
      for (final RegExpMatch link in RegExp(r'\]\(#([^)]+)\)').allMatches(page.body)) {
        expect(ids[page.path], contains(link[1]), reason: '${page.path}: ${link[0]}');
      }
    }
  });

  test('a finger takes what it leaves out from its hand', () {
    final String parts = settings.build().singleWhere((Page page) => page.path == 'settings/procedural-parts').body;
    String row(String id) => parts.split('\n').singleWhere((String line) => line.contains('{#$id}'));
    expect(row('handthumb-curl'), contains('As [`pose`](#parthand-pose)'));
    expect(row('handfinger-curl'), contains('As [`hand`](#proceduralpart-hand)'));
  });

  test('a setting has the caption that Studio gives it', () {
    final Map<String, String> bodies = <String, String>{for (final Page page in settings.build()) page.path: page.body};
    expect(bodies['settings/structure-layouts'], contains('**Blocks to next site**<br>`apart`'));
    expect(bodies['settings/procedural-parts'], contains('**Apart**<br>`apart`'));
  });

  test('the examples are one pack that Studio exports without a complaint', () {
    final ResourceIndex index = PackInspector(settings.schemas).index(examplePackOf(data));
    expect(index.exportErrors, isEmpty);
    expect(index.warnings, isEmpty);
  });

  test('a page keeps its date while its text stays the same', () {
    const Page page = (path: '80-settings', title: 'T', description: 'D', tags: 'iris', body: 'Text.\n');
    final String first = written(page, null, DateTime.utc(2026, 12, 24));
    expect(written(page, first, DateTime.utc(2027)), first);
    final String next = written((path: page.path, title: 'T', description: 'D', tags: 'iris', body: 'Other.\n'), first, DateTime.utc(2027));
    expect(next, contains('date: 2027-01-01T00:00:00.000Z'));
    expect(next, contains('dateCreated: 2026-12-24T00:00:00.000Z'));
  });

  test('controls are found with their words, also through a helper and a loop', () {
    final List<Control> found = scanControls(<String, String>{
      'a.dart': '''
        Widget line(String title) => tool('Open \$title', go);
        void f() {
          final String add = list ? 'Add item' : 'Add property';
          stack([action(add, go), for (final String way in ['North', if (list) 'South']) tool(way, go, active: true), line('Graph'),
            rowItem('Choose it', go, text: 'Shape'), fields.number('landChance', 1), tool(name, go)]);
        }
        void create(String type) => action('Create \$type', go);
        void g(String type) => create(type);
      ''',
      'b.dart': 'void h() => create(kind);',
    });
    expect(found.map((Control control) => control.file).toSet(), <String>{'a.dart'});
    expect(
      <String>{for (final Control control in found) '${control.kind} ${control.name}'},
      <String>{'button Add item', 'button Add property', 'button North', 'button South', 'button Open Graph', 'row Shape', 'setting Land chance', 'button Create \u2026'},
    );
  });

  test('the names that Studio gives to kinds of files are used as they are', () {
    final List<Control> found = scanControls(<String, String>{
      'a.dart': '''
        void create(String type) => action('New \${typeNoun(type)}', go);
        void add(String type) => tool(importName(type), go);
        void f() { create('loot'); create(kind); add('images'); add('caves'); }
      ''',
      'b.dart': "void f(String type) => tool(importName(type), go);",
    });
    expect(
      <String>{for (final Control control in found) '${control.file} ${control.name}'},
      <String>{'a.dart New loot table', 'a.dart New \u2026', 'a.dart Import image', 'b.dart Import image', 'b.dart Import object'},
    );
  });

  test('the button below a list to choose from is found too', () {
    final List<Control> found = scanControls(<String, String>{
      'a.dart': "Object f() => (label: 'Other name', open: go); Object g() => (label: 'Not a button', key: 1);",
    });
    expect(<String>[for (final Control control in found) '${control.kind} ${control.name}'], <String>['button Other name']);
  });

  test('a function inside another one hides the helper of the same name', () {
    final List<Control> found = scanControls(<String, String>{
      'a.dart': '''
        class A { Widget row(String title) => tool(title, go); Widget b() => row('Shown'); }
        void f() {
          void row(String key) => write(key);
          row('not on screen');
        }
      ''',
    });
    expect(<String>[for (final Control control in found) control.name], <String>['Shown']);
  });

  test('a function inside another one that hands its words to a helper counts as that helper', () {
    final List<Control> found = scanControls(<String, String>{
      'a.dart': '''
        void f() {
          Widget toggle(String title, bool on) => _switch(label: title, value: on);
          Widget number(String key, {String? title}) => own.number(key, 0, title: title);
          stack([toggle('At night', night), number('minArea', title: 'Smallest')]);
        }
      ''',
    });
    expect(<String>{for (final Control control in found) '${control.kind} ${control.name}'}, <String>{'switch At night', 'setting Smallest'});
  });

  test('the words of tabs and menus are found, also in a list that another function gets', () {
    final List<Control> found = scanControls(<String, String>{
      'a.dart': '''
        Widget tabRow(List<String> names) => bar([for (final String name in names) tool(name, go, tab: true)]);
        void f() {
          final List<String> tabs = ['Map', if (named) 'Legend', ...['Bindings']];
          stack([tabRow(['Footprint', 'Side']), for (final String tab in tabs) tool(tab, go),
            _MenuTool('Sort', icon, items: [MenuItemRadio(label: 'By name'), MenuItemAction(label: 'More types')])]);
        }
      ''',
    });
    expect(
      <String>{for (final Control control in found) control.name},
      <String>{'Map', 'Legend', 'Bindings', 'Footprint', 'Side', 'Sort', 'By name', 'More types'},
    );
  });

  test('a control without a meaning and a meaning without a control are both reported', () {
    const Control known = (kind: 'button', name: 'Undo', file: 'a.dart', line: 1), other = (kind: 'button', name: 'Redo', file: 'a.dart', line: 2);
    final Json meanings = <String, dynamic>{
      'places': <String, dynamic>{
        'Top bar': <String, dynamic>{'page': '40-workspace', 'name': 'The workspace'},
      },
      'common': <String, dynamic>{'Remove \u2026': 'Takes it out.'},
      'files': <String, dynamic>{
        'a.dart': <String, dynamic>{
          'Top bar': <String, dynamic>{'Undo': 'Takes the last change back.', 'Cut': 'Gone.'},
        },
      },
    };
    const Control removal = (kind: 'button', name: 'Remove tier 2', file: 'b.dart', line: 3);
    expect(controlProblems(<Control>[known, other, removal], meanings), <String>[
      'a.dart:2 has the button "Redo", which has no line in reference.controls.json',
      'reference.controls.json explains "Cut" for a.dart, where nothing has that name',
    ]);
  });

  test('clips and pictures belong to a scene and to a page', () {
    const Map<String, String> scenes = <String, String>{
      '40-area.cjs': """
const start = async s => { await s.roll(); };
async function look(s, name) {
  await s.still('area/' + name);
}
module.exports = {
  'area/filmed': async s => { await start(s); await s.still(`big/\${name}-screen`); },
  'area/looked': {look: 'light', play: s => look(s, 'one')},
};
module.exports['area/late'] = s => s.roll();
""",
    };
    expect(readScenes(scenes), <Scene>[
      (id: 'area/filmed', file: '40-area.cjs', films: true),
      (id: 'area/looked', file: '40-area.cjs', films: false),
      (id: 'area/late', file: '40-area.cjs', films: true),
    ]);
    String clip(String id) => 'https://media.volmitsoftware.com/iris-assets/studio/$id-editor.webm';
    List<String> problems(String page, Set<String> pictures) => mediaProblems(scenes: scenes, pages: <String, String>{'a.md': page}, pictures: pictures);
    final String page = '${clip('area/filmed')} ${clip('area/late')} ![](/iris-assets/studio/area/one.webp) ![](/iris-assets/studio/big/map-screen.webp)';
    expect(problems(page, <String>{'area/one.webp', 'big/map-screen.webp'}), isEmpty);
    expect(problems(page, <String>{'area/one.webp', 'big/map-screen.webp', 'area/two.webp'}).single, startsWith('No page shows the picture area/two.webp.'));
    expect(problems(page, <String>{'area/one.webp'}).single, contains('big/map-screen.webp, which is not in iris-assets/studio'));
    expect(problems('$page ${clip('area/looked')}', <String>{'area/one.webp', 'big/map-screen.webp'}).single, contains('no scene in tool/docs/scenes films it'));
    expect(problems('$page ![](/iris-assets/studio/big/map.webp)', <String>{'area/one.webp', 'big/map-screen.webp', 'big/map.webp'}).single, contains('no scene in tool/docs/scenes takes it'));
    expect(problems(page.replaceFirst('late', 'filmed'), <String>{'area/one.webp', 'big/map-screen.webp'}).single, startsWith('No page shows the clip of the scene area/late in 40-area.cjs.'));
  });
}
