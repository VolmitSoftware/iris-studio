part of 'resources.dart';

final RegExp _subject = RegExp(r"^([A-Z][\w ]*) '"),
    _recipe = RegExp(r'invalid object (\S+)'),
    _ending = RegExp(r'\.(?:json|iob|png)\b'),
    // What stands before the name of a file in a sentence.
    _before = RegExp(r'''^[\s:,'"“(\[]?|[\s:,'"“(\[]'''),
    // A plain word is only a setting where Iris puts one.
    _steps = RegExp(r'(?<![\w.$-])[A-Za-z_][\w-]*(?:\[\d+\]|\.[\w-]+)+|(?<=^|\bfield )[A-Za-z_][\w-]*'),
    _step = RegExp(r'\[(\d+)\]|([\w-]+)'),
    _gap = RegExp(r'^[\s.:\u2014]+'),
    // Iris names a setting again, from the pack or from the settings of the water.
    _again = RegExp(r'^: |^ does not compile: Hydrology ');
const String _malformed = 'is not a procedural object that Iris can read';

extension EngineFindings on ResourceIndex {
  /// The issue that says [text] of [at]. [placeOf] knows its place from here on.
  String issueAt(SettingLocation at, String text) {
    final String issue = at.trail.isEmpty ? '${at.file}  /  $text' : '${at.file}  /  ${trailLabel(at.trail)}   $text';
    _told[issue] = at;
    return issue;
  }

  /// What Iris says is wrong with the pack, as an issue with its file and setting in front when it names them.
  String engineIssue(String message) {
    final (String file, String rest) = _named(message.trim());
    if (file.isEmpty) return message.trim();
    SettingLocation at = (file: file, trail: const <dynamic>[]);
    String text = rest.replaceFirst(_gap, '');
    Iterable<Object> base = const <Object>[];
    final Object? document = _document(file);
    while (true) {
      final (SettingLocation place, int start, int end)? found = _mentioned(file, document, base, text);
      if (found == null) break;
      at = found.$1;
      if (found.$2 > 0) break;
      text = text.substring(found.$3);
      final String? more = _again.firstMatch(text)?[0];
      if (more == null) break;
      text = text.substring(more.length);
      base = more.length > 2 ? <Object>['hydrology'] : const <Object>[];
    }
    return issueAt(at, text.replaceFirst(_gap, '').replaceFirst(RegExp(r'\.$'), ''));
  }

  /// The errors of the checks that say what [issue] of Iris says.
  List<IssueGroup> knownAs(String issue) {
    final SettingLocation? at = placeOf(issue);
    if (at == null) return const <IssueGroup>[];
    bool same(String error) {
      final SettingLocation? place = placeOf(error);
      if (place == null || place.file != at.file) return false;
      final int steps = math.min(place.trail.length, at.trail.length);
      if (steps == 0) return place.trail.length == at.trail.length;
      return trailLabel(place.trail.take(steps)) == trailLabel(at.trail.take(steps));
    }

    // A message of the whole file means an error of one setting when it has the same name in it.
    bool repeats(String text) {
      final String? name = RegExp('“([^”]+)”').firstMatch(text)?[1] ?? switch (fileIn(text)) {
        final String file => loadKey(file),
        null => null,
      };
      return name != null && RegExp('(?<![\\w/-])${RegExp.escape(name)}(?![\\w/-])').hasMatch(issue.substring(at.file.length));
    }

    // It is malformed by what is written there, not by a name that Iris does not know.
    final bool malformed = issue.endsWith(_malformed);
    bool says(IssueGroup group) =>
        group.issues.any(same) || at.trail.isEmpty && (malformed ? !group.text.startsWith('Unknown ') : repeats(group.text));
    return errorGroups.where((IssueGroup group) => group.files.contains(at.file) && says(group)).toList();
  }

  /// The file that a message starts with or mentions, and what follows it there.
  (String, String) _named(String message) {
    if (_recipe.firstMatch(message)?[1] case final String recipe when pack.files.containsKey('$recipe.json')) {
      return ('$recipe.json', _malformed);
    }
    if (_subject.firstMatch(message) case final RegExpMatch match) {
      final List<String> words = _letters(match[1]!);
      final List<String> folders = <String>[
        for (final String type in byType.keys)
          if (words.any(_letters(type.split('/').last).join().startsWith)) type,
      ];
      for (int end = message.indexOf("'", match.end); end > 0; end = message.indexOf("'", end + 1)) {
        for (final String type in folders) {
          final String file = '$type/${message.substring(match.end, end)}.json';
          if (pack.files.containsKey(file)) return (file, message.substring(end + 1));
        }
      }
      return ('', message);
    }
    for (int end = message.indexOf('.'); end > 0; end = message.indexOf('.', end + 1)) {
      final String file = '${message.substring(0, end)}.json';
      if (pack.files.containsKey(file)) return (file, message.substring(message.startsWith('.json', end) ? end + 5 : end));
    }
    return (_fileIn(message) ?? '', message);
  }

  /// The first file of the pack that [text] mentions.
  String? _fileIn(String text) {
    for (final RegExpMatch end in _ending.allMatches(text)) {
      for (final RegExpMatch start in _before.allMatches(text.substring(0, end.start))) {
        final String file = text.substring(start.end, end.end);
        if (pack.files.containsKey(file)) return file;
      }
    }
    return null;
  }

  static List<String> _letters(String words) =>
      <String>[for (final String word in words.toLowerCase().split(' ')) word.replaceAll(RegExp('[^a-z0-9]'), '')];

  /// The first setting under [base] that [text] names, and where its name starts and ends.
  (SettingLocation, int, int)? _mentioned(String file, Object? document, Iterable<Object> base, String text) {
    for (final RegExpMatch match in _steps.allMatches(text)) {
      final List<Object> steps = <Object>[
        ...base,
        for (final RegExpMatch step in _step.allMatches(match[0]!))
          if (step[1] case final String index) int.parse(index) else step[2]!,
      ];
      // The profile of a shared file has its usual name in front.
      for (final List<Object> known in <List<Object>>[steps, if (match.start == 0) steps.sublist(1)]) {
        final SettingLocation at = _follow(file, document, known);
        if (at.file != file || at.trail.length > base.length) return (at, match.start, match.end);
      }
    }
    return null;
  }

  /// The setting at [steps] of [file], in the shared file that holds it. It stops at the first one that is not written.
  SettingLocation _follow(String file, Object? document, List<Object> steps) {
    Object? cursor = document;
    final List<Object> trail = <Object>[];
    for (final (int i, Object step) in steps.indexed) {
      if (linkAt(file, trail) case final Link link when link.type.startsWith('snippet/') && pack.files.containsKey(link.to)) {
        return _follow(link.to, _document(link.to), steps.sublist(i));
      }
      cursor = Schemas.entry(cursor, step);
      if (cursor == null) break;
      trail.add(step);
    }
    return (file: file, trail: trail);
  }

  Object? _document(String file) {
    try {
      return jsonDecode(utf8.decode(pack.files[file]!));
    } on FormatException {
      return null;
    }
  }
}
