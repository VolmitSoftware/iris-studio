/// Writes the reference of the Iris Studio documentation: a page for every
/// kind of file from the data that Iris exports, and the list of controls from
/// Studio's source.
///
///     dart --packages=app/.dart_tool/package_config.json tool/docs/reference.dart [--check]
///
/// The docs repository is found next to the project. IRIS_DOCS names another one.
library;

import 'dart:convert';
import 'dart:io';

import 'package:iris_studio/atlas.dart' show Json;

import 'reference.controls.dart';
import 'reference.settings.dart';

/// A page below iris/studio/, without its front matter.
typedef Page = ({String path, String title, String description, String tags, String body});

/// What people wrote for the reference. Everything else comes from Iris and from the source.
class ReferenceData {
  final Json settings, controls;
  const ReferenceData(this.settings, this.controls);

  factory ReferenceData.read(String repository) {
    Json file(String name) => jsonDecode(File('$repository/tool/docs/$name').readAsStringSync()) as Json;
    return ReferenceData(file('reference.json'), file('reference.controls.json'));
  }
}

/// The checkout of the docs, or null when there is none around [repository].
Directory? docsFolder(String repository) {
  if (Platform.environment['IRIS_DOCS'] case final String named when named.isNotEmpty) return Directory(named);
  for (Directory at = Directory(repository).absolute; at.path != at.parent.path; at = at.parent) {
    final Directory docs = Directory('${at.parent.path}/docs');
    if (File('${docs.path}/iris.md').existsSync()) return docs;
  }
  return null;
}

List<Page> referencePages(String repository) {
  final ReferenceData data = ReferenceData.read(repository);
  final SettingsReference settings = SettingsReference(repository, data);
  final List<Control> controls = scanControls(studioSource(repository));
  final List<String> problems = controlProblems(controls, data.controls, settings.settingLink);
  List<Page> pages = const <Page>[];
  try {
    pages = settings.build();
  } on ReferenceProblems catch (other) {
    problems.insertAll(0, other.lines);
  }
  if (problems.isNotEmpty) throw ReferenceProblems(problems);
  return <Page>[...pages, controlsPage(controls, data.controls, settings.settingLink)];
}

/// The file of [page]. Its dates stay as they are in [old] while the rest is equal.
String written(Page page, String? old, DateTime now) {
  String file(String date, String created) => '---\n'
      'title: ${jsonEncode(page.title)}\n'
      'description: ${jsonEncode(page.description)}\n'
      'published: true\n'
      'date: $date\n'
      'tags: ${jsonEncode(page.tags)}\n'
      'editor: markdown\n'
      'dateCreated: $created\n'
      '---\n\n${page.body}';
  String? line(String name) => RegExp('^$name: (.+)\$', multiLine: true).firstMatch(old ?? '')?[1];
  final String today = DateTime.utc(now.year, now.month, now.day).toIso8601String();
  final String created = line('dateCreated') ?? today;
  final String same = file(line('date') ?? today, created);
  return same == old ? same : file(today, created);
}

/// The pages in [docs] that differ from [pages], and those that nothing writes any more.
Map<String, String?> staleFiles(List<Page> pages, Directory docs, DateTime now) {
  final Map<String, String?> stale = <String, String?>{};
  final Set<String> known = <String>{};
  for (final Page page in pages) {
    final File file = File('${docs.path}/iris/studio/${page.path}.md');
    known.add('${page.path}.md');
    final String? old = file.existsSync() ? file.readAsStringSync() : null;
    final String next = written(page, old, now);
    if (next != old) stale['${page.path}.md'] = next;
  }
  final Directory settings = Directory('${docs.path}/iris/studio/settings');
  if (settings.existsSync()) {
    for (final File file in settings.listSync().whereType<File>()) {
      final String name = 'settings/${file.uri.pathSegments.last}';
      if (!known.contains(name)) stale[name] = null;
    }
  }
  return stale;
}

void main(List<String> arguments) {
  final String repository = File.fromUri(Platform.script).parent.parent.parent.path;
  final Directory? docs = docsFolder(repository);
  if (docs == null) {
    stderr.writeln('No docs repository next to this project. Set IRIS_DOCS to its folder.');
    exit(2);
  }
  final Map<String, String?> stale;
  try {
    stale = staleFiles(referencePages(repository), docs, DateTime.now().toUtc());
  } on ReferenceProblems catch (problems) {
    stderr.writeln(problems);
    exit(1);
  }
  if (arguments.contains('--check')) {
    if (stale.isEmpty) return stdout.writeln('The reference is current.');
    stderr.writeln('Run tool/docs/reference.dart. These pages are not current:\n${stale.keys.join('\n')}');
    exit(1);
  }
  for (final MapEntry<String, String?> page in stale.entries) {
    final File file = File('${docs.path}/iris/studio/${page.key}');
    if (page.value case final String text) {
      file.parent.createSync(recursive: true);
      file.writeAsStringSync(text);
    } else {
      file.deleteSync();
    }
    stdout.writeln('${page.value == null ? 'Removed' : 'Wrote'} ${page.key}');
  }
  if (stale.isEmpty) stdout.writeln('The reference is current.');
}

/// Everything that is missing or left over, so that one run shows all of it.
class ReferenceProblems implements Exception {
  final List<String> lines;
  const ReferenceProblems(this.lines);
  @override
  String toString() => lines.join('\n');
}

const Map<String, String> _american = <String, String>{
  'colour': 'color', 'neighbour': 'neighbor', 'grey': 'gray', 'centre': 'center', 'behaviour': 'behavior', 'metre': 'meter',
};

/// A description of Iris as a whole sentence. A first word among [keys] keeps its small letter.
String sentence(String text, {Set<String> keys = const <String>{}}) {
  String said = text.trim().replaceAll(RegExp(r'\s+'), ' ').replaceAll(RegExp(r'\s*\u2014\s*'), ', ').replaceAll('\u2013', '-');
  said = said.replaceAllMapped(RegExp(_american.keys.join('|'), caseSensitive: false), (Match found) {
    final String word = _american[found[0]!.toLowerCase()]!;
    return found[0]![0] == word[0] ? word : '${word[0].toUpperCase()}${word.substring(1)}';
  });
  said = said.replaceAll(RegExp(r'\biris\b(?![:/_])'), 'Iris').replaceFirst(RegExp(r'[\s:,;]+$'), '');
  if (said.isEmpty) return said;
  final String first = RegExp(r'^\S+').firstMatch(said)![0]!;
  if (!keys.contains(first) && !first.contains(RegExp('[A-Z:_/]'))) said = '${said[0].toUpperCase()}${said.substring(1)}';
  return said.endsWith('.') || said.endsWith('!') || said.endsWith('?') || said.endsWith(')') ? said : '$said.';
}

final RegExp _token = RegExp(
  r'(?<url>https?://\S+)'
  r'|(?<id>[a-z0-9_.-]+:[a-z0-9_][a-z0-9_./-]*)'
  r'|(?<name>\b[A-Za-z0-9]+(?:_[A-Za-z0-9]+)+\b|\b(?:[a-z][A-Za-z0-9]*\.)*[a-z][a-z0-9]*(?:[A-Z][A-Za-z0-9]*)+\b(?:=\w+)?|\b[A-Z]{3,}\b)',
);

/// [text] for a table cell. Names from packs become code, and [link] can turn them into links.
String plainText(String text, {String? Function(String name)? link, Set<String> values = const <String>{}}) {
  final StringBuffer out = StringBuffer();
  void words(String part) {
    out.write(part.splitMapJoin(
      _token,
      onMatch: (Match found) {
        final RegExpMatch match = found as RegExpMatch;
        final String token = match[0]!;
        if (match.namedGroup('url') != null) return token;
        final String name = token.replaceFirst(RegExp(r'[.,]+$'), ''), rest = token.substring(name.length);
        if (match.namedGroup('name') != null && RegExp(r'^[A-Z]+$').hasMatch(name) && !values.contains(name)) return token;
        return '${link?.call(name) ?? '`$name`'}$rest';
      },
      onNonMatch: (String other) => other
          .replaceAll(RegExp(r'\s*->\s*'), ' to ')
          .replaceAllMapped(RegExp(r'[*\[\]]'), (Match found) => '\\${found[0]}')
          .replaceAll('|', r'\|'),
    ));
  }

  String code(String part) => '`${part.replaceAll('|', r'\|')}`';
  int at = 0, start = 0;
  while (at < text.length) {
    int end = -1;
    if (text[at] == '`') {
      end = text.indexOf('`', at + 1);
    } else if (text[at] == '{') {
      int depth = 0;
      for (int i = at; i < text.length && end < 0; i++) {
        if (text[i] == '{') depth++;
        if (text[i] == '}' && --depth == 0) end = i;
      }
    } else if (text[at] == '<') {
      end = at + (RegExp(r'^<[\w /-]+>').firstMatch(text.substring(at))?[0]!.length ?? 0) - 1;
      if (end < at) end = -1;
    }
    if (end < 0) {
      at++;
      continue;
    }
    words(text.substring(start, at));
    out.write(text[at] == '`' ? code(text.substring(at + 1, end)) : code(text.substring(at, end + 1)));
    at = start = end + 1;
  }
  words(text.substring(start));
  return out.toString();
}

/// Indented JSON that keeps short lists and objects on one line.
String json(Object? value, [String indent = '']) {
  String flat(Object? value) => switch (value) {
    final Map<String, dynamic> map when map.isNotEmpty =>
      '{${map.entries.map((MapEntry<String, dynamic> entry) => '${jsonEncode(entry.key)}: ${flat(entry.value)}').join(', ')}}',
    final List<dynamic> list => '[${list.map(flat).join(', ')}]',
    final double number when number == number.truncateToDouble() => '${number.toInt()}',
    _ => jsonEncode(value),
  };
  final String line = flat(value);
  if (line.length + indent.length <= 76 && indent.isNotEmpty || value is! Map && value is! List) return line;
  final String deeper = '$indent  ';
  return switch (value) {
    final Map<String, dynamic> map when map.isNotEmpty =>
      '{\n${map.entries.map((MapEntry<String, dynamic> entry) => '$deeper${jsonEncode(entry.key)}: ${json(entry.value, deeper)}').join(',\n')}\n$indent}',
    final List<dynamic> list when list.isNotEmpty => '[\n${list.map((Object? item) => '$deeper${json(item, deeper)}').join(',\n')}\n$indent]',
    _ => line,
  };
}
