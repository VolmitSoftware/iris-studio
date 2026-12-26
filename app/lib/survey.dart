part of 'resources.dart';

/// Reads the documents of [pack] for [PackInspector.prepare] on another
/// thread. [editor] is the bundle behind [Schemas].
Future<Parcel> surveyPack(
  Pack pack,
  Map<String, Uint8List> editor, [
  bool Function() active = _always,
]) async {
  final PackInspector inspector = PackInspector(Schemas(editor));
  final WordWriter out = WordWriter();
  final List<Uint8List> searched = <Uint8List>[];
  final Stopwatch turn = Stopwatch()..start();
  for (final MapEntry<String, Uint8List> file in pack.files.entries) {
    final MapEntry(key: String path, value: Uint8List bytes) = file;
    if (!path.endsWith('.json') || path.startsWith('.')) continue;
    out.text(path);
    final bool checked = inspector._checks(path);
    out.add(checked ? 1 : 0);
    if (checked) {
      inspector._read(path, bytes, Schemas.forPath(path))._write(out);
      final bool settings = inspector.search.knows(bytes);
      out.add(settings ? 1 : 0);
      if (settings) searched.add(bytes);
    }
    if (turn.elapsedMilliseconds < 30) continue;
    await nextTurn();
    if (!active()) throw const SketchCancelled();
    turn.reset();
  }
  final (List<List<Object>> texts, List<TypedData> arrays) = inspector.search.hand(searched);
  return Parcel.lists(<List<Object>>[...texts, out.texts], <TypedData>[...arrays, out.words]);
}

bool _always() => true;

extension _Survey on PackInspector {
  Future<void> _adopt(Pack pack, Parcel survey) async {
    final WordReader input = WordReader(survey.arrays.last as Int32List, survey.list<String>(4));
    final List<Uint8List> searched = <Uint8List>[];
    final Map<String, Json> documents = <String, Json>{};
    final Stopwatch turn = Stopwatch()..start();
    while (!input.done) {
      final String path = input.text();
      final Uint8List bytes = pack.files[path]!;
      if (input.next() == 1) {
        final ResourceFacts facts = _Record._read(input, path, documents);
        (_facts[bytes] ??= <String, ResourceFacts>{})[path] ??=
            facts.._unlistedIn(schemas.values.registries, path);
        if (input.next() == 1) searched.add(bytes);
      }
      if (turn.elapsedMilliseconds < 8) continue;
      await nextTurn();
      turn.reset();
    }
    await nextTurn();
    search.adopt(searched, survey);
  }
}

extension _Record on ResourceFacts {
  void _write(WordWriter out) {
    void document(Json? value) => out.optional(value == null ? null : jsonEncode(value));
    out.add(links.length);
    for (final Link link in links) {
      out
        ..text(link.to)
        ..text(link.type)
        ..text(link.key)
        ..add(link.optional ? 1 : 0)
        ..trail(link.trail);
    }
    out.add(_placed.length);
    for (final (:String block, :Json? data, :List<dynamic> trail) in _placed) {
      out.text(block);
      document(data);
      out.trail(trail);
    }
    out.add(locations.length);
    locations.forEach((String text, SettingLocation location) {
      out
        ..text(text)
        ..trail(location.trail);
    });
    <Iterable<String>>[blocks, unrecognized, issues, observations, unplanned, setup, design, grown, _withoutLand].forEach(out.list);
    out
      ..add(passages ? 1 : 0)
      ..add(tree ? 1 : 0)
      ..add(land ? 1 : 0)
      ..add(variants)
      ..optional(plan)
      ..optional(name);
    <Json?>[waterPolicy, _height, _water, _bindings?.dimension].forEach(document);
    out.optional(fillingFluids == null ? null : jsonEncode(fillingFluids!.toList()));
    out.add(_disabled.length);
    for (final (String key, int at) in _disabled) {
      out
        ..text(key)
        ..add(at);
    }
  }

  /// [documents] keeps equal ones together, such as the states of a log.
  static ResourceFacts _read(WordReader input, String path, Map<String, Json> documents) {
    Json? document() {
      final String? text = input.optional();
      return text == null ? null : documents[text] ??= jsonDecode(text) as Json;
    }

    final ResourceFacts facts = ResourceFacts();
    for (int left = input.next(); left > 0; left--) {
      final String to = input.text(), type = input.text(), key = input.text();
      final bool optional = input.next() == 1;
      facts.links.add(Link(path, to, type, key, input.trail(), optional: optional));
    }
    for (int left = input.next(); left > 0; left--) {
      facts._placed.add((block: input.text(), data: document(), trail: input.trail()));
    }
    for (int left = input.next(); left > 0; left--) {
      facts.locations[input.text()] = (file: path, trail: input.trail());
    }
    facts.blocks.addAll(input.list());
    facts.unrecognized.addAll(input.list());
    facts.issues.addAll(input.list());
    facts.observations.addAll(input.list());
    facts.unplanned.addAll(input.list());
    facts.setup.addAll(input.list());
    facts.design.addAll(input.list());
    facts.grown.addAll(input.list());
    facts._withoutLand.addAll(input.list());
    facts
      ..passages = input.next() == 1
      ..tree = input.next() == 1
      ..land = input.next() == 1
      ..variants = input.next()
      ..plan = input.optional()
      ..name = input.optional()
      ..waterPolicy = document()
      .._height = document()
      .._water = document();
    if (document() case final Json dimension) facts._bindings = MapBindings(dimension);
    if (input.optional() case final String fluids) {
      facts.fillingFluids = (jsonDecode(fluids) as List<dynamic>).cast<String>().toSet();
    }
    for (int left = input.next(); left > 0; left--) {
      facts._disabled.add((input.text(), input.next()));
    }
    return facts;
  }
}
