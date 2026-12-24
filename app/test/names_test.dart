import 'package:iris_studio/atlas.dart';
import 'package:iris_studio/bundle_io.dart';
import 'package:iris_studio/choices.dart';
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/file_groups.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/resources.dart';
import 'package:iris_studio/schema.dart';
import 'package:iris_studio/setting_options.dart';
import 'package:iris_studio/studio.dart';
import 'package:iris_studio/surface.dart';
import 'package:test/test.dart';

void main() {
  test('a key reads as words, with its capitals and numbers in one piece', () {
    expect(
      <String>[
        for (final String key in <String>[
          'terrain3D', 'undergroundYShift', 'worldYRange', 'maxY', 'fluidHeight', 'image-maps', 'NBTData', 'sha256Hash', '',
        ])
          words(key),
      ],
      <String>['Terrain 3D', 'Underground Y shift', 'World Y range', 'Max Y', 'Fluid height', 'Image maps', 'NBT data', 'Sha256 hash', ''],
    );
  });

  test('a folder is named by what one of its files holds', () {
    expect(
      <String>[
        for (final String folder in <String>[
          'biomes', 'entities', 'image-maps', 'jigsaw-pools', 'loot', 'procedural', 'snippet/biome-palette', 'snippet/cave-field-module',
        ])
          resourceName(folder),
      ],
      <String>['biome', 'entity', 'image map', 'jigsaw pool', 'loot table', 'procedural object', 'biome palette', 'cave field module'],
    );
  });

  test('the first entry of a list is number one in every problem', () {
    final Pack pack = (Creation(Foundation.blank)..key = 'coast'..name = 'Coast').build().write('regions/starter.json', <String, Object>{
      'landBiomes': <Object>['starter', <String, Object>{'biome': 'gone'}],
    });
    final ResourceIndex index = PackInspector(Schemas(repositoryBundle('..', 'iris/editor'))).index(pack);
    expect(index.exportErrors, contains('regions/starter.json  /  landBiomes › #2 › biome needs biomes/gone.json'));
    expect(index.exportErrors.where((String text) => RegExp(r'› \d').hasMatch(text)), isEmpty);
  });

  test('a choice without a value has a name that can be searched', () {
    final Choices choices = Choices.of(const <Choice>[
      Choice('', '', 'dimensions/coast.json', 'Whole dimension'),
      Choice('coast', '', 'regions/coast.json'),
    ]);
    expect(choices.items.map((Choice choice) => choice.name), <String>['Whole dimension', 'coast']);
    expect(choices.match('whole').single.key, '');
    expect(choices.find('')!.name, 'Whole dimension');
  });

  test('a list moves only for rows that are out of sight', () {
    double reveal(double offset, int branch, int from, int to) =>
        revealRows(offset, height: 360, extent: 36, branch: branch, from: from, to: to);
    expect(reveal(100, 4, 5, 5), 100, reason: 'on the screen');
    expect(reveal(0, 30, 30, 33), 28 * 36, reason: 'a branch begins under two rows of its parent');
    expect(reveal(0, 30, 34, 34), 28 * 36, reason: 'near enough to the start of its branch');
    expect(reveal(0, 30, 60, 60), 55 * 36, reason: 'far down in its branch');
    expect(reveal(900, 0, 0, 40), 0);
  });

  test('a view opens with the zoom and the middle that it had', () {
    final TerrainLens lens = TerrainLens()..keep(800, 600, 4, -1200, -700);
    final (double x, double y) = lens.shift(800, 600);
    expect((lens.zoom, x, y), (4, -1200, -700));
    final (double wide, double tall) = lens.shift(400, 300);
    expect((wide, tall), (-600, -350));
    lens.fit();
    expect((lens.zoom, lens.shift(800, 600)), (1, (0, 0)));
  });

  test('two forms of a setting never share a label', () {
    final Schemas schemas = Schemas(repositoryBundle('..', 'iris/editor'));
    final Json node = schemas.at('biomes', null, <String>['biomeStyle']);
    final List<String> labels = <String>[for (final Setting form in schemas.forms(node)) form.label];
    expect(labels.toSet(), hasLength(labels.length));
    expect(labels.where((String label) => label.startsWith('Snippet')), hasLength(1));
  });

  test('a list starts with every entry that Iris gives it', () {
    final Schemas schemas = Schemas(repositoryBundle('..', 'iris/editor'));
    int checked = 0;
    void visit(Json node, Set<String> seen) {
      for (final Setting form in schemas.forms(node)) {
        if (form['default'] case final List<dynamic> usual when usual.isNotEmpty && form['type'] == 'array') {
          expect(schemas.initial(form), hasLength(usual.length));
          checked++;
        }
        if (form.definition case final String name when !seen.add(name)) continue;
        for (final Object? child in (form['properties'] as Json? ?? const <String, dynamic>{}).values) {
          visit(child! as Json, seen);
        }
        if (form['items'] case final Json item) visit(item, seen);
      }
    }

    for (final String type in schemas.types) {
      visit(schemas.root(type), <String>{});
    }
    expect(checked, greaterThan(20));
  });
}
