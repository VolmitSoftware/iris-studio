import 'package:iris_studio/atlas.dart';
import 'package:iris_studio/bundle_io.dart';
import 'package:iris_studio/choices.dart';
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/pack_kinds.dart';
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
          typeNoun(folder),
      ],
      <String>['biome', 'creature', 'image map', 'pool', 'loot table', 'recipe', 'shared biome palette', 'shared cave field module'],
    );
  });

  test('a row of furniture says its spot, and a material its role', () {
    const Map<String, Object> chest = <String, Object>{'fixture': <String, Object>{'block': 'minecraft:chest'}};
    expect(summary(<String, Object>{'at': 'CORNER', 'blocks': <Object>[chest]}), 'CORNER  ·  minecraft:chest');
    expect(summary(<String, Object>{'at': 'MIDDLE', 'blocks': <Object>[<String, Object>{'form': 'FENCE', 'up': 1}]}), 'MIDDLE  ·  FENCE');
    expect(summary(<String, Object>{'role': 'roof', 'block': 'minecraft:spruce_planks'}), 'roof  ·  spruce_planks');
    // Blocks of the pack have names.
    expect(
      summary(<String, Object>{'role': 'roof', 'block': 'moss'}, named: (List<Object> at, String text) => at.last == 'block' ? 'Moss' : null),
      'roof  ·  Moss',
    );
  });

  test('a map of numbers says them, and a map of blocks names the blocks', () {
    expect(summary(<String, Object>{'x': 4, 'y': -2}), 'X 4  ·  Y -2');
    expect(summary(<String, Object>{'startHour': 20, 'endHour': 5}), 'Start hour 20  ·  End hour 5');
    expect(summary(<String, Object>{'minecraft:oak_log': 'moss', 'create:brass_block': 'dirt'}), 'oak_log, create:brass_block');
    expect(summary(<String, Object>{'x': 1, 'y': 2, 'z': 3, 'w': 4}), 'X, Y, Z');
  });

  test('blocks of one name are told apart by the states that differ', () {
    expect(
      stateDifferences(<String>[
        'minecraft:oak_log[axis=x]', 'minecraft:oak_log[axis=y]', 'minecraft:stone', 'minecraft:oak_stairs[facing=north,half=top]',
        'minecraft:oak_leaves[distance=1,persistent=true]', 'minecraft:oak_leaves[distance=2,persistent=true]',
      ]),
      <String, String>{
        'minecraft:oak_log[axis=x]': 'axis=x',
        'minecraft:oak_log[axis=y]': 'axis=y',
        'minecraft:oak_leaves[distance=1,persistent=true]': 'distance=1',
        'minecraft:oak_leaves[distance=2,persistent=true]': 'distance=2',
      },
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
