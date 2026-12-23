import 'dart:convert';
import 'dart:math';

import 'package:iris_studio/bundle_io.dart';
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/file_tree.dart';
import 'package:iris_studio/landscapes.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/project_search.dart';
import 'package:test/test.dart';

void main() {
  const file = 'biomes/woods.json';
  final source = Pack('valley', {
    'dimensions/valley.json': encodeDocument({'fluidHeight': 65, 'offset': -3}),
    file: encodeDocument({
      'layers': [
        {
          'palette': [
            {'block': 'minecraft:oak_stairs'},
            {'block': 'minecraft:oak_stairs'},
          ],
        },
      ],
      'custom_key': true,
      'flags': ['oak', 'birch'],
    }),
    'biomes/bad.json': utf8.encode('{'),
    'images/bg.png': utf8.encode('{"ignore":true}'),
  });
  final search = ProjectSearch();
  test(
    'nested keys, values and list positions preserve exact resource trails',
    () {
      final hits = search
          .find(source, source.files.keys, 'oak stairs')
          .toList();
      expect(hits, hasLength(2));
      expect(hits.first.file, file);
      expect(hits.first.hit.steps, ['layers', 0, 'palette', 0, 'block']);
      expect(hits.last.hit.label, 'layers › #1 › palette › #2 › block');
      expect(
        search.find(source, [file], 'palette #2 block').single.hit,
        hits.last.hit,
      );
      expect(search.find(source, [file], 'birch').single.hit.steps, [
        'flags',
        1,
      ]);
      expect(
        search.find(source, source.files.keys, 'fluid height').single.hit.value,
        '65',
      );
      expect(search.find(source, [file], 'customKey').single.hit.value, 'true');
      expect(search.find(source, source.files.keys, 'ignore'), isEmpty);
      expect(
        search.find(source, source.files.keys, '-3').single.hit.value,
        '-3',
      );
    },
  );
  test(
    'edited files alone invalidate existing hits and undo restores them',
    () {
      final before = search.find(source, source.files.keys, 'customKey').single;
      final next = source.write(file, {'newSetting': 'hello'});
      expect(search.find(next, next.files.keys, 'customKey'), isEmpty);
      expect(
        search.find(next, next.files.keys, 'hello').single.hit.label,
        'newSetting',
      );
      expect(
        search.find(source, source.files.keys, 'customKey').single.hit,
        before.hit,
      );
      expect(search.find(next.remove(file), [file], 'hello'), isEmpty);
    },
  );

  // The rules written out for one setting at a time.
  int score(List<dynamic> steps, String value, String query) {
    String fold(dynamic step) =>
        ProjectSearch.normalize(step is int ? '#${step + 1}' : '$step');
    final String key = fold(steps.last), text = ProjectSearch.normalize(value);
    final String path = ProjectSearch.normalize(
      steps.map((s) => s is int ? '#${s + 1}' : s).join(' › '),
    );
    if (key == query) return 0;
    if (text == query) return 1;
    if (key.startsWith(query)) return 2;
    if (key.contains(query) || text.contains(query)) return 3;
    return key.isNotEmpty && query.endsWith(key) && path.endsWith(query)
        ? 4
        : -1;
  }

  test('one pass over a pack finds what a look at each setting finds', () {
    final Pack world =
        (Creation(
                Foundation.overworld,
                catalog: LandscapeCatalog(
                  repositoryBundle('..', 'landscapes'),
                ),
              )
              ..key = 'valley'
              ..name = 'Valley')
            .build();
    final List<String> files = FileTree(world.files.keys).visible;
    final List<(String, List<dynamic>, String)> settings = <(String, List<dynamic>, String)>[];
    void visit(String file, dynamic node, List<dynamic> steps) {
      if (steps.isNotEmpty) {
        settings.add((file, steps, node is Map || node is List ? '' : '$node'));
      }
      if (node is Map) {
        node.forEach((key, value) => visit(file, value, <dynamic>[...steps, key]));
      } else if (node is List) {
        for (final (int i, value) in node.indexed) {
          visit(file, value, <dynamic>[...steps, i]);
        }
      }
    }

    for (final String file in files.where((String name) => name.endsWith('.json'))) {
      visit(file, world.read(file), const <dynamic>[]);
    }
    final Random random = Random(5);
    final List<String> queries = <String>['', ' ', 'e', '-', '#1', 'generators #1 max', '0'];
    while (queries.length < 60) {
      final (_, List<dynamic> steps, String value) = settings[random.nextInt(settings.length)];
      final String words = steps
          .skip(random.nextInt(steps.length))
          .map((s) => s is int ? '#${s + 1}' : '$s')
          .join(' ');
      final String text = random.nextInt(3) == 0 ? value : words;
      if (text.isEmpty) continue;
      queries.add(text.substring(random.nextInt(min(3, text.length))));
    }
    int found = 0;
    for (final String query in queries) {
      final String folded = ProjectSearch.normalize(query);
      final List<String> expected = <String>[
        for (int rank = 0; rank < SettingHits.ranks && folded.isNotEmpty; rank++)
          for (final (String file, List<dynamic> steps, String value) in settings)
            if (score(steps, value, folded) == rank) '$rank $file $steps $value',
      ];
      final SettingHits hits = search.find(world, files, query);
      expect(hits.length, expected.length, reason: query);
      expect(<String>[
        for (final SettingMatch match in hits)
          '${match.rank} ${match.file} ${match.hit.steps} ${match.hit.value}',
      ], expected, reason: query);
      found += hits.length;
    }
    expect(found, greaterThan(2000));
  });

  test('a folder lists its folders and then its files', () {
    final FileTree tree = FileTree(<String>[
      'biomes/hot/dry/sand.json',
      'biomes/hot.json',
      'biomes/hot-dry/b.json',
      'biomes/hot/a.json',
      'biomes/Zone.json',
      'pack.json',
      'a/b/c/d.json',
      '.git/config',
      'biomes/.hidden/a.json',
      '__MACOSX/biomes/a.json',
      'biomes/__macosx/a.json',
      'notes/readme.md',
      'readme.md',
      'pack.code-workspace',
    ]);
    expect(tree.children, <String, List<String>>{
      '': <String>['a', 'biomes', 'notes', 'pack.json'],
      'a': <String>['a/b'],
      'a/b': <String>['a/b/c'],
      'a/b/c': <String>['a/b/c/d.json'],
      'biomes': <String>['biomes/hot', 'biomes/hot-dry', 'biomes/Zone.json', 'biomes/hot.json'],
      'biomes/hot': <String>['biomes/hot/dry', 'biomes/hot/a.json'],
      'biomes/hot/dry': <String>['biomes/hot/dry/sand.json'],
      'biomes/hot-dry': <String>['biomes/hot-dry/b.json'],
      'notes': <String>['notes/readme.md'],
    });
  });

  test('a folder lists its folders and then its files by name', () {
    final FileTree tree = FileTree(<String>[
      'b/c/z.json',
      'b/c-d/z.json',
      'b/c.json',
      'b/a.json',
      'b/B.json',
      'pack.json',
      'a/x/y/z.json',
      '.iris/schema/a.json',
    ]);
    final Map<String, List<String>> folders = <String, List<String>>{
      '': <String>['a', 'b', 'pack.json'],
      'a': <String>['a/x'],
      'a/x': <String>['a/x/y'],
      'a/x/y': <String>['a/x/y/z.json'],
      'b': <String>['b/c', 'b/c-d', 'b/B.json', 'b/a.json', 'b/c.json'],
      'b/c': <String>['b/c/z.json'],
      'b/c-d': <String>['b/c-d/z.json'],
    };
    expect(tree.children, folders);
    expect(tree.change(<String>['b/b.json'], <String>['a/x/y/z.json']).children, <String, List<String>>{
      '': <String>['b', 'pack.json'],
      'b': <String>['b/c', 'b/c-d', 'b/B.json', 'b/a.json', 'b/b.json', 'b/c.json'],
      'b/c': folders['b/c']!,
      'b/c-d': folders['b/c-d']!,
    });
  });

  test('files match by name first and by folder last', () {
    final FileTree tree = FileTree(<String>[
      'biomes/oak/forest.json',
      'biomes/forest.json',
      'biomes/old-forest.json',
      'regions/forest-edge.json',
      'biomes/Hill.json',
    ]);
    List<List<String>> named(String query) => <List<String>>[
      for (final List<int> rank in search.files(tree, ProjectSearch.normalize(query)))
        <String>[for (final int i in rank) tree.visible[i]],
    ];
    expect(named('forest'), <List<String>>[
      <String>['biomes/forest.json', 'biomes/oak/forest.json'],
      <String>['regions/forest-edge.json'],
      <String>['biomes/old-forest.json'],
      <String>[],
    ]);
    expect(named('biomes oak')[3], <String>['biomes/oak/forest.json']);
    for (final String query in <String>['', 'b', 'bi', 'bio', 'HILL', 'hills', 'for', 'fo']) {
      expect(
        tree.matching(query),
        tree.visible.where((String p) => p.toLowerCase().contains(query.toLowerCase())),
      );
    }
    expect(tree.matching(''), tree.visible);
  });
}
