/// What becomes of the builds that somebody brings in: where they go, and which of their blocks
/// this Minecraft does not have.
library;

import 'dart:typed_data';

import 'iris_data.dart' show Registries;
import 'iris_options.dart' show renamedBlocks;
import 'object_build.dart';
import 'pack.dart' show identifier;
import 'pack_keys.dart' show slug, stemOf;

/// A file from outside of the pack.
typedef NamedFile = ({String name, Uint8List bytes});

/// One file of an import. It has a [build] once it was read, or a [problem].
class BuildFile {
  final String name;
  final Uint8List bytes;
  ObjectBuild? build;
  String problem = '';

  /// The blocks of the build that this Minecraft does not have.
  Map<String, int> unknown = const <String, int>{};
  BuildFile(this.name, this.bytes);

  bool get isRead => build != null || problem.isNotEmpty;

  /// An object file is taken as it is.
  bool get isObject => name.toLowerCase().endsWith('.iob');

  void forget() {
    build = null;
    problem = '';
    unknown = const <String, int>{};
  }

  void take(ObjectBuild build, Registries registries) {
    this.build = build;
    unknown = unknownBlocks(registries, build.states);
  }
}

/// Whether Studio reads builds from a file called [name].
bool isBuild(String name) => name.contains('.') && buildFiles.contains(name.split('.').last.toLowerCase());

/// [text] as a part of a key. It stays when Iris can take it as it is.
String _key(String text, String otherwise) {
  final String plain = text.trim().toLowerCase();
  if (identifier.hasMatch(plain)) return plain;
  final String key = slug(text);
  return key.isEmpty ? otherwise : key;
}

/// The folder that somebody typed as Iris can have it, without the type.
String objectFolder(String typed) => <String>[
  for (final String part in typed.split(RegExp(r'[/\\]')))
    if (part.trim().isNotEmpty) _key(part, 'new'),
].join('/');

/// Where files called [names] go in [folder]. Each one gets a path of its own. With [replace]
/// one that the pack has already is replaced, else the new one is numbered.
List<String> importPaths(bool Function(String path) taken, String folder, Iterable<String> names, {required bool replace}) {
  final Set<String> given = <String>{};
  final String start = folder.isEmpty ? 'objects/' : 'objects/$folder/';
  return <String>[
    for (final String name in names)
      () {
        final String key = _key(stemOf(name.split(RegExp(r'[/\\]')).last), 'object');
        String path = '$start$key.iob';
        for (int n = 2; given.contains(path) || !replace && taken(path); n++) {
          path = '$start$key-$n.iob';
        }
        given.add(path);
        return path;
      }(),
  ];
}

/// The names that Iris replaces because [registries] only has the other one.
Map<String, String> renamedIn(Registries registries) => <String, String>{
  for (final MapEntry<String, String> each in renamedBlocks.entries)
    if (registries.states(each.key) == null && registries.states(each.value) != null) each.key: each.value,
};

/// How often the blocks of [states] appear that [registries] does not have, and the states
/// that a block does not have there. Blocks of plugins that it cannot list are left out.
Map<String, int> unknownBlocks(Registries registries, Map<String, int> states) {
  final Map<String, int> unknown = <String, int>{};
  if (registries.ids('block').isEmpty) return unknown;
  final Map<String, String> renamed = renamedIn(registries);
  states.forEach((String written, int count) {
    final String state = currentState(written, renamed);
    final int open = state.indexOf('[');
    final String block = open < 0 ? state : state.substring(0, open);
    if (registries.incomplete.contains(block.contains(':') ? block.split(':').first : 'minecraft')) return;
    final Map<String, List<String>>? listed = registries.states(block);
    if (listed == null) {
      unknown[block] = (unknown[block] ?? 0) + count;
      return;
    }
    if (open < 0 || !registries.tellsStates(block)) return;
    for (final String pair in state.substring(open + 1, state.length - 1).split(',')) {
      final int equals = pair.indexOf('=');
      if (equals > 0 && (listed[pair.substring(0, equals)]?.contains(pair.substring(equals + 1)) ?? false)) continue;
      final String shown = '$block[$pair]';
      unknown[shown] = (unknown[shown] ?? 0) + count;
    }
  });
  return unknown;
}

/// All of [counts] in one, the most frequent first.
Map<String, int> summed(Iterable<Map<String, int>> counts) {
  final Map<String, int> all = <String, int>{};
  for (final Map<String, int> each in counts) {
    each.forEach((String name, int count) => all[name] = (all[name] ?? 0) + count);
  }
  return Map<String, int>.fromEntries(all.entries.toList()
    ..sort((MapEntry<String, int> a, MapEntry<String, int> b) =>
        b.value == a.value ? a.key.compareTo(b.key) : b.value - a.value));
}
