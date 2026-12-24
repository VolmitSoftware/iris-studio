/// Takes apart the line an issue is known by, to show it with names.
library;

import 'navigation.dart' show trailLabel;
import 'pack_kinds.dart';

final RegExp _separator = RegExp(r'^\s*[/•]?\s*'),
    _file = RegExp(r'[\w-]+(?:/[\w.-]+)+\.(?:json|iob|png)\b'),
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
  return (
    trail: <Object>[
      if (place.isNotEmpty)
        for (final String step in place.split(' › '))
          if (step.startsWith('#')) int.parse(step.substring(1)) - 1 else step,
    ],
    text: rest.substring(place.length).trim(),
  );
}

/// The first file that [text] mentions.
String? fileIn(String text) => _file.firstMatch(text)?[0];

/// [text] with what each file it mentions is and how it is called.
String withNames(String text, PackName Function(String file) nameOf) => text.replaceAllMapped(_file, (Match match) {
  final String file = match[0]!, inside = file.substring(file.indexOf('/') + 1);
  // A ZIP has the folder of the pack in front.
  final PackName name = nameOf(nameOf(file).kind == PackKind.other && inside.contains('/') ? inside : file);
  return '${name.what.toLowerCase()} ${name.full}';
});
