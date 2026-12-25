import 'atlas.dart' show Json;
import 'pack_kinds.dart' show words;
import 'pack_paths.dart' show extensionFor;
import 'schema.dart' show Schemas;

/// Where a limit shows, and what Iris says there.
typedef LimitPlace = ({String resource, String message});

/// Something that a world from a datapack does differently than Iris.
class ExportLimit {
  final String text;
  final List<LimitPlace> places;
  const ExportLimit(this.text, this.places);
}

/// The limits of an export [report] by topic, in the order that Iris gives them.
Map<String, List<ExportLimit>> exportLimits(Object? report) {
  final Map<String, List<ExportLimit>> found = <String, List<ExportLimit>>{};
  final List<ExportLimit> other = <ExportLimit>[];
  for (final Json limit in List<Json>.from(report as List<dynamic>? ?? const <dynamic>[])) {
    final String topic = limit['topic'] as String? ?? '';
    (topic.isEmpty ? other : found[words(topic.toLowerCase())] ??= <ExportLimit>[]).add(
      ExportLimit(limit['text'] as String, <LimitPlace>[
        for (final Json place in List<Json>.from(limit['places'] as List<dynamic>))
          (resource: place['resource'] as String, message: place['message'] as String),
      ]),
    );
  }
  if (other.isNotEmpty) found['Other'] = other;
  return found;
}

/// The file that [resource] names, itself or as a part of it, if it [exists].
String? limitFile(String resource, bool Function(String file) exists) {
  String name = resource;
  while (name.contains('/')) {
    final String file = '$name.${extensionFor(Schemas.forPath(name))}';
    if (exists(file)) return file;
    name = name.substring(0, name.lastIndexOf('/'));
  }
  return null;
}

/// A file of the pack with what Iris says about it, or a place that is no file: a Minecraft structure, or ''.
typedef LimitNote = ({String place, bool file, List<String> messages});

/// Everything that Iris says about a limit: [shared] holds for every place, [notes] have the rest.
typedef LimitNotes = ({List<String> shared, List<LimitNote> notes});

/// What [places] say, each place and each of its messages once.
LimitNotes limitNotes(List<LimitPlace> places, bool Function(String file) exists) {
  final Map<String, Set<String>> said = <String, Set<String>>{};
  final Set<String> files = <String>{};
  for (final LimitPlace place in places) {
    final String? file = limitFile(place.resource, exists);
    if (file != null) files.add(file);
    final Set<String> messages = said[file ?? place.resource] ??= <String>{};
    if (place.message.isNotEmpty) messages.add(place.message);
  }
  final Set<String> shared = said.length < 2
      ? const <String>{}
      : said.values.reduce((Set<String> all, Set<String> next) => all.intersection(next));
  return (
    shared: shared.toList(),
    notes: <LimitNote>[
      for (final MapEntry<String, Set<String>>(key: String place, value: Set<String> messages) in said.entries)
        (place: place, file: files.contains(place), messages: messages.difference(shared).toList()),
    ],
  );
}
