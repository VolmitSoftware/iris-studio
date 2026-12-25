/// Takes apart the line an issue is known by, to show it with names.
library;

import 'dart:math' as math;

import 'navigation.dart' show trailLabel;
import 'pack_kinds.dart';

// A name in a pack can have almost any letter. These end it in a sentence.
const String _ends = r'''\s\\:,'"“”()\[\]''';
final RegExp _separator = RegExp(r'^\s*[/•]?\s*'),
    _file = RegExp('[^$_ends/]+(?:/[^$_ends/]+)+\\.(?:json|iob|png)\\b'),
    // What follows a longer place starts after a gap of three spaces.
    _place = RegExp(r'^([\w#-]+(?: › [\w#-]+)*)   ');

/// The setting that [issue] of [file] is about and what is wrong there. [trail] is the
/// setting that opens for it, which can be a part of the one in the line.
({List<Object> trail, String text}) issueParts(String issue, String file, List<dynamic> trail) {
  if (!issue.startsWith(file)) return (trail: <Object>[], text: issue);
  final String rest = issue.substring(file.length).replaceFirst(_separator, '');
  final String known = trailLabel(trail);
  final String place = trail.isEmpty
      ? ''
      : _place.firstMatch(rest)?[1] ?? (rest.startsWith('$known ') ? known : '');
  return (trail: _trail(place), text: rest.substring(place.length).trim());
}

List<Object> _trail(String place) => <Object>[
  if (place.isNotEmpty)
    for (final String step in place.split(' › '))
      if (step.startsWith('#')) int.parse(step.substring(1)) - 1 else step,
];

/// The setting that [issue] of [file] names, or nothing.
List<Object> placeIn(String issue, String file) =>
    issue.startsWith(file) ? _trail(_place.firstMatch(issue.substring(file.length).replaceFirst(_separator, ''))?[1] ?? '') : <Object>[];

/// The first file that [text] mentions.
String? fileIn(String text) => _file.firstMatch(text)?[0];

/// [text] with what each file it mentions is and how it is called.
String withNames(String text, PackName Function(String file) nameOf) => text.replaceAllMapped(_file, (Match match) {
  final String file = match[0]!, inside = file.substring(file.indexOf('/') + 1);
  // A ZIP has the folder of the pack in front.
  final PackName name = nameOf(nameOf(file).kind == PackKind.other && inside.contains('/') ? inside : file);
  return '${name.what.toLowerCase()} ${name.full}';
});

/// The issues that say the same [text] of different places in [files].
typedef IssueGroup = ({String text, bool error, List<String> issues, Set<String> files});

/// [issues] by what they say, in their order. [place] is where an issue lies, and nothing for one of the whole pack.
List<IssueGroup> groupIssues(Iterable<String> issues, ({String file, List<dynamic> trail})? Function(String issue) place, {required bool error}) {
  final Map<String, IssueGroup> groups = <String, IssueGroup>{};
  for (final String issue in issues) {
    final ({String file, List<dynamic> trail})? at = place(issue);
    final String text = at == null ? issue : issueParts(issue, at.file, at.trail).text;
    final IssueGroup group = groups[text] ??= (text: text, error: error, issues: <String>[], files: <String>{});
    group.issues.add(issue);
    if (at != null) group.files.add(at.file);
  }
  return groups.values.toList();
}

/// The one of [names] that [text] looks like a slip of, or null.
String? closestName(String text, Iterable<String> names) {
  final String typed = _letters(text);
  // Short words are one slip away from words with another meaning.
  int best = typed.length < 4 ? 1 : typed.length < 7 ? 2 : 3;
  String? found;
  for (final String name in names) {
    final int slips = _slips(typed, _letters(name), best);
    if (slips >= best) continue;
    best = slips;
    found = name;
  }
  return found;
}

String _letters(String text) => text.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');

/// How many letters are wrong, missing, left over or swapped in [a] for [b], counted up to [limit].
int _slips(String a, String b, int limit) {
  if ((a.length - b.length).abs() >= limit) return limit;
  List<int> before = const <int>[], row = <int>[for (int j = 0; j <= b.length; j++) j];
  for (int i = 1; i <= a.length; i++) {
    final List<int> next = <int>[i];
    for (int j = 1; j <= b.length; j++) {
      final int wrong = row[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1);
      int least = math.min(wrong, math.min(row[j], next[j - 1]) + 1);
      if (i > 1 && j > 1 && a[i - 1] == b[j - 2] && a[i - 2] == b[j - 1]) least = math.min(least, before[j - 2] + 1);
      next.add(least);
    }
    before = row;
    row = next;
  }
  return math.min(row.last, limit);
}
