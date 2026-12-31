import 'dart:io';

import 'package:iris_studio/atlas.dart' show Json;
import 'package:test/test.dart';

import '../../tool/docs/reference.controls.dart';
import '../../tool/docs/reference.dart';
import '../../tool/docs/reference.scenes.dart';

const String _generate = 'dart --packages=app/.dart_tool/package_config.json tool/docs/reference.dart';

/// The files below [folder] that end in [ending], by their path inside it.
Map<String, File> _files(Directory folder, String ending) => <String, File>{
  if (folder.existsSync())
    for (final File file in folder.listSync(recursive: true).whereType<File>())
      if (file.path.endsWith(ending)) file.path.substring(folder.path.length + 1).replaceAll(r'\', '/'): file,
};

/// [name] in the title, in a heading or in bold.
RegExp _named(String name) {
  final String text = RegExp.escape(name);
  return RegExp('^(?:title: "?|#+ ).*(?<!\\w)$text(?!\\w)|\\*\\*$text\\*\\*', multiLine: true);
}

String _lines(Iterable<String> lines) => '\n${lines.join('\n')}\n';

/// Holds Studio against its documentation, which is a repository of its own.
void main() {
  final Directory? found = docsFolder('..');
  group('the documentation', skip: found == null ? 'There is no docs repository next to this one. IRIS_DOCS names its folder.' : false, () {
    final Directory docs = found ?? Directory('');
    late final Map<String, String> pages = <String, String>{
      for (final MapEntry<String, File> page in _files(Directory('${docs.path}/iris'), '.md').entries)
        'iris/${page.key}': page.value.readAsStringSync(),
      for (final String name in <String>['iris.md', 'home.md'])
        if (File('${docs.path}/$name') case final File file when file.existsSync()) name: file.readAsStringSync(),
    };

    test('has the settings and the controls of this Studio', () {
      final Map<String, String?> stale = staleFiles(referencePages('..'), docs, DateTime.now().toUtc());
      expect(stale.keys, isEmpty, reason: 'These pages are not current. Run this in the project folder:\n$_generate');
    });

    test('explains every place of the tree', () {
      final Json places = (ReferenceData.read('..').settings['pages'] as Json)['']['views'] as Json;
      final Map<String, String> shown = studioPlaces();
      expect(shown, isNotEmpty);
      final List<String> problems = <String>[
        for (final MapEntry<String, String>(key: String place, value: String name) in shown.entries)
          if (places[place] case final String page) ...<String>[
            if (pages['iris/studio/$page.md']?.contains(_named(name)) != true) 'iris/studio/$page.md does not name "$name". Explain it there.',
          ] else
            'The place "$place" has no page. Write one and name it under "views" in tool/docs/reference.json.',
        for (final String place in places.keys)
          if (!shown.containsKey(place)) 'tool/docs/reference.json names the place "$place", which Studio does not have. Remove it there and on its page.',
      ];
      expect(problems, isEmpty, reason: _lines(problems));
    });

    test('explains every step of a design', () {
      final String wizard = <String>[
        for (final MapEntry<String, String> page in pages.entries)
          if (page.key.contains('-wizard-')) page.value,
      ].join('\n');
      final List<String> problems = <String>[
        for (final String step in designSteps(studioSource('..')))
          if (!wizard.contains(RegExp('^(?:title: "?|#+ ).*\\b$step\\b', multiLine: true)))
            'No page iris/studio/3*-wizard-*.md has a title or a heading with the design step "$step". Explain it there.',
      ];
      expect(problems, isEmpty, reason: _lines(problems));
    });

    test('shows what the scenes film, and all of it', () {
      const String assets = 'iris-assets/studio';
      final List<String> problems = mediaProblems(
        scenes: _files(Directory('../tool/docs/scenes'), '.cjs').map((String name, File file) => MapEntry<String, String>(name, file.readAsStringSync())),
        pages: pages,
        pictures: <String>{
          for (final String name in _files(Directory('${docs.path}/$assets'), '').keys)
            if (!name.endsWith('.webm') && !name.split('/').last.startsWith('.')) name,
        },
      );
      expect(problems, isEmpty, reason: _lines(problems));
    });
  });
}
