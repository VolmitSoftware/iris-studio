import 'package:iris_studio/atlas.dart';
import 'package:iris_studio/distribution.dart';
import 'package:iris_studio/export_limits.dart';
import 'package:test/test.dart';

Json _limit(String? topic, String text, [List<(String, String)> places = const <(String, String)>[]]) => <String, dynamic>{
  'id': 'ANY',
  'topic': ?topic,
  'text': text,
  'places': <Json>[
    for (final (String resource, String message) in places) <String, dynamic>{'resource': resource, 'message': message},
  ],
};

void main() {
  test('limits keep the topics and the words of Iris', () {
    final Map<String, List<ExportLimit>> found = exportLimits(<Json>[
      _limit('RIVERS', 'Rivers cross instead of joining', <(String, String)>[('dimensions/hills/hydrology', 'Tributaries cross')]),
      _limit('RIVERS', 'Rivers start in dry zones too'),
      _limit('CAVES', 'Caves hold no lava'),
    ]);
    expect(found.keys, <String>['Rivers', 'Caves']);
    expect(found['Rivers']!.map((ExportLimit each) => each.text), <String>[
      'Rivers cross instead of joining',
      'Rivers start in dry zones too',
    ]);
    expect(found['Rivers']!.first.places, <LimitPlace>[(resource: 'dimensions/hills/hydrology', message: 'Tributaries cross')]);
  });

  test('a limit without a topic is shown last, under Other', () {
    final Map<String, List<ExportLimit>> found = exportLimits(<Json>[
      _limit(null, 'Something new'),
      _limit('', 'Something else'),
      _limit('CAVES', 'Caves hold no lava'),
    ]);
    expect(found.keys, <String>['Caves', 'Other']);
    expect(found['Other']!.map((ExportLimit each) => each.text), <String>['Something new', 'Something else']);
  });

  test('a report without limits has none', () => expect(exportLimits(null), isEmpty));

  test('a limit is about a file or a part of one', () {
    const Set<String> files = <String>{'dimensions/hills.json', 'biomes/frozen/plains.json', 'objects/tree.iob'};
    expect(limitFile('dimensions/hills/hydrology', files.contains), 'dimensions/hills.json');
    expect(limitFile('biomes/frozen/plains', files.contains), 'biomes/frozen/plains.json');
    expect(limitFile('objects/tree', files.contains), 'objects/tree.iob');
    expect(limitFile('biomes/frozen', files.contains), isNull);
    expect(limitFile('', files.contains), isNull);
  });

  group('the notes of a limit', () {
    const Set<String> files = <String>{'dimensions/hills.json', 'biomes/plains.json', 'biomes/dunes.json'};
    LimitNotes of(List<(String, String)> places) =>
        limitNotes(exportLimits(<Json>[_limit('SURFACE', 'Blocks change', places)])['Surface']!.single.places, files.contains);

    test('keep every message of a file', () {
      final (:List<String> shared, :List<LimitNote> notes) = of(<(String, String)>[
        ('biomes/plains', 'Snow becomes stone'),
        ('biomes/dunes', 'Sand becomes stone'),
        ('biomes/plains', 'Ice becomes water'),
        ('biomes/plains', 'Snow becomes stone'),
      ]);
      expect(shared, isEmpty);
      expect(notes, hasLength(2));
      expect(notes.first.place, 'biomes/plains.json');
      expect(notes.first.file, isTrue);
      expect(notes.first.messages, <String>['Snow becomes stone', 'Ice becomes water']);
      expect(notes.last.messages, <String>['Sand becomes stone']);
    });

    test('keep what is about the dimension, about no file and about nothing in the pack', () {
      final List<LimitNote> notes = of(<(String, String)>[
        ('biomes/plains', 'Snow becomes stone'),
        ('dimensions/hills/hydrology', 'Rivers are water'),
        ('minecraft:stronghold', 'Strongholds stay where they are'),
        ('', 'Two files were left out'),
      ]).notes;
      expect(<String>[for (final LimitNote note in notes) note.place], <String>[
        'biomes/plains.json',
        'dimensions/hills.json',
        'minecraft:stronghold',
        '',
      ]);
      expect(<bool>[for (final LimitNote note in notes) note.file], <bool>[true, true, false, false]);
      expect(notes.map((LimitNote note) => note.messages.single), <String>[
        'Snow becomes stone',
        'Rivers are water',
        'Strongholds stay where they are',
        'Two files were left out',
      ]);
    });

    test('name a message once that holds for every place', () {
      final (:List<String> shared, :List<LimitNote> notes) = of(<(String, String)>[
        ('biomes/plains', 'Three blocks stay'),
        ('biomes/dunes', 'Three blocks stay'),
        ('biomes/dunes', 'Slopes are left out'),
      ]);
      expect(shared, <String>['Three blocks stay']);
      expect(notes.first.messages, isEmpty);
      expect(notes.last.messages, <String>['Slopes are left out']);
    });

    test('are empty for a limit without places', () => expect(of(const <(String, String)>[]).notes, isEmpty));
  });

  test('the limits of a datapack are asked for with its options and write no file', () {
    const ExportRequest request = ExportRequest(ExportKind.limits, ExportOptions(mode: 'preset', objects: false, version: '26.3'));
    expect(request.arguments, <String>['limits', '26.3', 'preset', 'iris_export', 'false']);
    expect(<ExportKind>[for (final ExportKind kind in ExportKind.values) if (kind.writes) kind], <ExportKind>[
      ExportKind.package,
      ExportKind.datapack,
    ]);
  });
}
