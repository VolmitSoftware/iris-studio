/// The clips and pictures of the documentation: what the scenes make, and what the pages show.
library;

/// A scene, by the name that its files get. [films] tells whether it makes a clip.
typedef Scene = ({String id, String file, bool films});

const String _media = 'https://media.volmitsoftware.com/iris-assets/studio/';

/// The scenes in the files of tool/docs/scenes.
List<Scene> readScenes(Map<String, String> files) => <Scene>[
  for (final MapEntry<String, String> file in files.entries) ..._scenesOf(file.key, file.value),
];

Iterable<Scene> _scenesOf(String file, String text) sync* {
  final List<String> parts = text.split(RegExp(r'^(?=\w)', multiLine: true));
  final Map<String, String> functions = <String, String>{
    for (final String part in parts)
      if (RegExp(r'^(?:async )?(?:function|const|let) (\w+)').firstMatch(part) case final RegExpMatch name) name[1]!: part,
  };
  // The recording can start in a function of the file that a scene calls.
  bool films(String code, Set<String> seen) =>
      code.contains('.roll(') ||
      functions.entries.any((MapEntry<String, String> function) =>
          !seen.contains(function.key) &&
          code.contains(RegExp('\\b${function.key}\\(')) &&
          films(function.value, <String>{...seen, function.key}));
  for (final String part in parts.where((String part) => part.startsWith(RegExp(r'module\.exports|Object\.assign\(module\.exports')))) {
    final List<RegExpMatch> names = RegExp(r"^(?:  |module\.exports\[)'([^']+)'(?:: ?|\] = )", multiLine: true).allMatches(part).toList();
    for (final (int i, RegExpMatch name) in names.indexed) {
      final String code = part.substring(name.end, i + 1 < names.length ? names[i + 1].start : part.length);
      yield (id: name[1]!, file: file, films: films(code, const <String>{}));
    }
  }
}

/// The names that the scenes give to pictures. What is worked out while filming matches anything.
Set<RegExp> pictureNames(Map<String, String> files) => <String>{
  for (final String text in files.values)
    for (final RegExpMatch name in RegExp(r"""(['`])([a-z0-9]+/[^'`\s]*)\1""").allMatches(text))
      name[2]!.split(RegExp(r'\$\{[^}]*\}')).map(RegExp.escape).join('.+').replaceFirstMapped(RegExp(r'[/-]$'), (Match end) => '${end[0]}.+'),
}.map((String name) => RegExp('^$name\$')).toSet();

/// What does not fit between the scenes, the pages and the [pictures] in iris-assets/studio.
List<String> mediaProblems({required Map<String, String> scenes, required Map<String, String> pages, required Set<String> pictures}) {
  final List<String> problems = <String>[];
  final List<Scene> made = readScenes(scenes);
  final Set<RegExp> names = pictureNames(scenes);
  final Set<String> clips = <String>{}, shown = <String>{};
  for (final MapEntry<String, String> page in pages.entries) {
    for (final RegExpMatch file in RegExp(r'iris-assets/studio/([\w./-]+)\.(webm|webp|png|jpg)').allMatches(page.value)) {
      final String name = file[1]!;
      if (file[2] == 'webm') {
        if (!clips.add(name)) continue;
        if (!made.any((Scene scene) => scene.films && '${scene.id}-editor' == name)) {
          problems.add('${page.key} shows the clip $name.webm, but no scene in tool/docs/scenes films it. '
              'Add the scene ${name.replaceFirst(RegExp(r'-editor$'), '')} or take the clip off the page.');
        }
      } else {
        if (!shown.add('$name.${file[2]}')) continue;
        if (!names.any((RegExp made) => made.hasMatch(name))) {
          problems.add('${page.key} shows the picture $name.${file[2]}, but no scene in tool/docs/scenes takes it. '
              "Add s.still('$name') to a scene or take the picture off the page.");
        }
        if (!pictures.contains('$name.${file[2]}')) {
          problems.add('${page.key} shows the picture $name.${file[2]}, which is not in iris-assets/studio. Film its scene and copy the picture there.');
        }
      }
    }
  }
  for (final Scene scene in made.where((Scene scene) => scene.films && !clips.contains('${scene.id}-editor'))) {
    problems.add('No page shows the clip of the scene ${scene.id} in ${scene.file}. Put $_media${scene.id}-editor.webm on a page or remove the scene.');
  }
  for (final String picture in pictures.where((String picture) => !shown.contains(picture))) {
    problems.add('No page shows the picture $picture. Put $_media$picture on a page, or delete it and the line of the scene that takes it.');
  }
  return problems;
}
