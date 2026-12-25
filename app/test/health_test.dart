import 'dart:typed_data';

import 'package:iris_studio/bundle_io.dart';
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/iob.dart';
import 'package:iris_studio/issue_text.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/materials.dart';
import 'package:iris_studio/navigation.dart' show trailLabel;
import 'package:iris_studio/preview.dart' show Voxel;
import 'package:iris_studio/resources.dart';
import 'package:iris_studio/schema.dart';
import 'package:test/test.dart';

import 'smooth_iris.dart';

void main() {
  final inspector = PackInspector(
    Schemas(repositoryBundle('..', 'iris/editor')),
  );
  final input =
      (Creation(Foundation.blank)
            ..key = 'coast'
            ..name = 'Coast')
          .build();
  test('only reachable links are repaired, preserving weights and history', () {
    final source = input
        .write('regions/starter.json', {
          'landBiomes': [
            'lost',
            {'biome': 'lost', 'weight': 4},
          ],
          'future': 'kept',
        })
        .write('regions/draft.json', {
          'landBiomes': ['lost'],
        });
    final index = inspector.index(source);
    expect(index.exportErrors, hasLength(2));
    final issue = index.broken.values.first;
    expect(index.matchingIssues(issue), hasLength(2));
    expect(() => index.repair(issue, source.dimension), throwsStateError);
    const target = 'biomes/starter.json';
    final single = index.repair(issue, target);
    expect(inspector.index(single).exportErrors, hasLength(1));
    final repaired = index.repair(issue, target, all: true);
    expect(repaired.read('regions/starter.json'), {
      'landBiomes': [
        'starter',
        {'biome': 'starter', 'weight': 4},
      ],
      'future': 'kept',
    });
    expect(
      repaired.files['regions/draft.json'],
      same(source.files['regions/draft.json']),
    );
    expect(inspector.index(repaired).exportErrors, isEmpty);
    final history = History(source)
      ..edit(repaired)
      ..undo();
    expect(history.current, same(source));
  });
  test('a placed object that Iris cannot load is a problem', () {
    Pack placing(String object) => input
        .write('objects/old.iob', Uint8List.fromList(<int>[0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0, 0]))
        .write('objects/new.iob', encodeFixedObject(1, 1, 1, <Voxel>[(x: 0, y: 0, z: 0, block: 'minecraft:stone')]))
        .write('biomes/starter.json', <String, dynamic>{
          ...input.read('biomes/starter.json'),
          'objects': <Object>[<String, Object>{'place': <String>[object]}],
        });
    expect(inspector.index(placing('new')).exportErrors, isEmpty);
    final ResourceIndex index = inspector.index(placing('old'));
    expect(index.exportErrors, <String>{'objects/old.iob  /  is not an object that Iris can load'});
    expect(index.locations[index.exportErrors.single]?.file, 'objects/old.iob');
  });
  test('state warnings link to their setting and allow export', () {
    const file = 'biomes/starter.json';
    final source = input.write(file, {
      'layers': [
        {
          'palette': [
            {
              'block': 'minecraft:oak_stairs[facing=west]',
              'data': {'half': 'sideways'},
            },
            {'block': 'minecraft:missing_material'},
            {'block': 'minecraft:oak_stairs[facing=sideways]'},
            {'block': 'custom:roof'},
          ],
        },
      ],
      'extraField': true,
    });
    final index = inspector.index(source);
    expect(index.exportErrors, isEmpty);
    expect(index.compatibility, hasLength(3));
    expect(index.locations[index.compatibility.first]!.trail, [
      'layers',
      0,
      'palette',
      0,
      'data',
      'half',
    ]);
    expect(index.unrecognized.keys, contains(file));
    expect(inspector.index(input).compatibility, isEmpty);
    expect(inspector.index(source).compatibility, hasLength(3));
  });
  test('replacing a missing object preserves a procedural permutation', () {
    final source = input
        .write('biomes/starter.json', {
          'objects': [
            {
              'place': ['procedural/oak#2'],
            },
          ],
        })
        .write('procedural/elm.json', {'parts': []});
    final index = inspector.index(source);
    final repaired = index.repair(
      index.broken.values.single,
      'procedural/elm.json',
    );
    expect(repaired.read('biomes/starter.json')['objects'][0]['place'], [
      'procedural/elm#2',
    ]);
    expect(inspector.index(repaired).exportErrors, isEmpty);
  });

  test('reusable block chains inherit states and diagnose reachable loops', () {
    final linked = input
        .write('biomes/starter.json', {
          'layers': [
            {
              'palette': [
                {
                  'block': 'roof',
                  'data': {'facing': 'west'},
                },
              ],
            },
          ],
        })
        .write('blocks/roof.json', {
          'block': 'steps',
          'data': {'half': 'top'},
        })
        .write('blocks/steps.json', {
          'block': 'minecraft:oak_stairs',
          'data': {'facing': 'east'},
        });
    final view = resolveBlock(linked, 'roof', {'facing': 'west'});
    expect(view.id, 'minecraft:oak_stairs');
    expect(view.states, {'half': 'top', 'facing': 'west'});
    expect(inspector.index(linked).reachable, contains('blocks/steps.json'));
    final sample = PaletteSample(linked, linked.read('biomes/starter.json')['layers'], 1, smoothNoise());
    expect(sample.counts.keys.single, view.key);
    final cycle = linked.write('blocks/steps.json', {'block': 'roof'});
    expect(resolveBlock(cycle, 'roof').cyclic, isTrue);
    expect(
      inspector.index(cycle).exportErrors.single,
      contains('circular block reference'),
    );
    expect(inspector.index(linked).exportErrors, isEmpty);
  });

  const String land = 'biomes/starter.json';
  ResourceIndex withLand(Map<String, dynamic> settings, [String file = land]) => inspector.index(
    input.write(file, <String, dynamic>{...input.read(land), ...settings}),
  );
  void expectError(ResourceIndex index, String text, List<Object> trail, [String file = land]) {
    expect(index.exportErrors, <String>{'$file  /  ${trailLabel(trail)}   $text'});
    final SettingLocation at = index.locations[index.exportErrors.single]!;
    expect(at.file, file);
    expect(at.trail, trail);
    expect(index.warnings, isEmpty);
  }

  test('a noise style that Iris does not have is an error at its setting', () {
    final Map<String, dynamic> shape = <String, dynamic>{
      'terrain3D': <String, dynamic>{'densityStyle': <String, dynamic>{'style': 'GLOB_IRIS_THICK'}},
    };
    const List<Object> trail = <Object>['terrain3D', 'densityStyle', 'style'];
    expectError(withLand(shape), 'Unknown noise style “GLOB_IRIS_THICK”', trail);
    expect(withLand(<String, dynamic>{'terrain3D': <String, dynamic>{'densityStyle': <String, dynamic>{'style': 'SIMPLEX'}}}).exportErrors, isEmpty);
  });
  test('findings that say the same are one, with every place', () {
    Pack pack = input;
    for (final String name in <String>['starter', 'hills', 'marsh']) {
      pack = pack.write('biomes/$name.json', <String, dynamic>{
        ...input.read(land),
        'layers': <Object>[
          <String, dynamic>{'style': <String, dynamic>{'style': 'PERLIN'}},
          if (name == 'hills') <String, dynamic>{'style': <String, dynamic>{'style': 'PERLIN'}},
          if (name == 'marsh') <String, dynamic>{'style': <String, dynamic>{'style': 'IRIS_HALF'}},
        ],
      });
    }
    final ResourceIndex index = inspector.index(pack);
    expect(index.exportErrors, hasLength(5));
    expect(<(String, int)>[for (final IssueGroup group in index.errorGroups) (group.text, group.issues.length)], <(String, int)>[
      ('Unknown noise style “PERLIN”', 4),
      ('Unknown noise style “IRIS_HALF”', 1),
    ]);
    expect(index.errorGroups.first.files, <String>{'biomes/hills.json', 'biomes/marsh.json', land});
  });
  test('a number outside its range names the range', () {
    final ResourceIndex index = withLand(<String, dynamic>{
      'decorators': <Object>[<String, dynamic>{'stackMin': 0, 'stackMax': 5000}],
    });
    expect(index.exportErrors, isEmpty);
    expect(index.warnings, <String>{
      '$land  /  decorators › #1 › stackMin   0 is below the minimum of 1',
      '$land  /  decorators › #1 › stackMax   5000 is above the maximum of 2032',
    });
  });
  test('a number outside its range is an error where Iris refuses it', () {
    expectError(
      withLand(<String, dynamic>{'terrain3D': <String, dynamic>{'amplitude': 1000}}),
      '1000 is above the maximum of 128',
      const <Object>['terrain3D', 'amplitude'],
    );
    expectError(
      withLand(<String, dynamic>{
        'structures': <Object>[<String, dynamic>{'spacing': 0}],
      }),
      '0 is below the minimum of 1',
      const <Object>['structures', 0, 'spacing'],
    );
    const String cave = 'caves/tube.json';
    expect(
      inspector.index(input.write(cave, <String, dynamic>{'tunnel': <String, dynamic>{'width': 0}})).exportErrors,
      contains('$cave  /  tunnel › width   0 is below the minimum of 1'),
    );
  });
  test('an unknown key is a note, unless it looks like a real one or Iris refuses it', () {
    final ResourceIndex index = withLand(<String, dynamic>{
      'author': 'me',
      'chidlren': <Object>[],
      'layers': <Object>[<String, dynamic>{'minHieght': 2}],
      'terrain3D': <String, dynamic>{'author': 'me'},
    });
    expect(index.unrecognized, <String, Set<String>>{land: <String>{'null/author'}});
    expect(index.exportErrors, <String>{'$land  /  terrain3D › author   Unknown key “author”, which Iris refuses'});
    expect(index.locations[index.exportErrors.single]?.trail, <Object>['terrain3D', 'author']);
    expect(index.warnings, <String>{
      '$land  /  chidlren   Unknown key “chidlren”, perhaps “children”',
      '$land  /  layers › #1 › minHieght   Unknown key “minHieght”, perhaps “minHeight”',
    });
    // Iris reads the right one and never the slip beside it.
    expect(withLand(<String, dynamic>{'chidlren': 1, 'children': <Object>[]}).warnings, hasLength(1));
  });
  test('missing files that only unused files name are notes', () {
    final ResourceIndex index = inspector.index(
      input.write('regions/draft.json', <String, dynamic>{'landBiomes': <String>['lost']}),
    );
    expect(index.notes, <String>['Unused resources refer to biomes/lost.json']);
    expect(index.warnings, isEmpty);
    expect(index.exportErrors, isEmpty);
  });
}
