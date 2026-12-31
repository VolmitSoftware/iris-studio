import 'dart:convert';
import 'dart:typed_data';

import 'object_doors.dart';
import 'pack.dart';
import 'pack_paths.dart';
import 'resources.dart';
import 'schema.dart';
import 'turn.dart';

/// The folders whose files Iris reads only when a setting names them. Nothing in the others counts as unused.
const Set<String> namedFolders = <String>{
  'biomes', 'blocks', 'entities', 'expressions', 'generators', 'loot', //
  'markers', 'objects', 'regions', 'spawners', 'structures',
};

/// The files of a pack that no world of it reads.
class UnusedFiles {
  final List<String> paths;
  final int bytes;

  /// The pictures that no image map reads. An export keeps them.
  final List<String> pictures;
  const UnusedFiles(this.paths, this.bytes, this.pictures);

  Pack without(Pack pack) {
    if (paths.isEmpty) return pack;
    final Set<String> gone = paths.toSet();
    return Pack(pack.key, <String, Uint8List>{
      for (final MapEntry<String, Uint8List> file in pack.files.entries)
        if (!gone.contains(file.key)) file.key: file.value,
    });
  }
}

final Expando<Future<UnusedFiles>> _found = Expando<Future<UnusedFiles>>();
final Expando<UnusedFiles> _known = Expando<UnusedFiles>();

/// What [unusedFiles] found, or null while it still looks.
UnusedFiles? knownUnusedFiles(ResourceIndex index) => _known[index];

/// What the pack of [index] can do without, found in turns short enough for the UI.
Future<UnusedFiles> unusedFiles(ResourceIndex index) => _found[index] ??= _find(index).then((UnusedFiles found) => _known[index] = found);

Future<UnusedFiles> _find(ResourceIndex index) async {
  final Map<String, Uint8List> files = index.pack.files;
  final Set<String> left = <String>{
    for (final String path in index.files)
      if (isResource(path) && (namedFolders.contains(Schemas.forPath(path)) || _isPicture(path))) path,
  };
  // Iris looks for the doors of an object by its key.
  final List<String> doors = <String>[
    for (final String path in index.files)
      if (Schemas.forPath(path) == doorType && partnerOf(path) != null) path,
  ];
  final List<String> pending = index.files.toSet().difference(left).difference(doors.toSet()).toList();
  final List<String> texts = <String>[];
  void follow() {
    while (pending.isNotEmpty) {
      final String path = pending.removeLast();
      if (path.endsWith('.json') && !path.startsWith('.')) texts.add(path);
      for (final Link link in index.uses[path] ?? const <Link>[]) {
        if (left.remove(link.to)) pending.add(link.to);
      }
    }
  }

  follow();
  final _Names names = _Names(left);
  final Stopwatch turn = Stopwatch()..start();
  while (texts.isNotEmpty && left.isNotEmpty) {
    for (final String path in names.within(files[texts.removeLast()]!)) {
      if (left.remove(path)) pending.add(path);
    }
    follow();
    if (turn.elapsedMilliseconds < 8) continue;
    await nextTurn();
    turn.reset();
  }
  final List<String> pictures = left.where(_isPicture).toList()..sort();
  final List<String> paths = <String>[
    ...left.difference(pictures.toSet()),
    for (final String path in doors)
      if (partnerOf(path) case final String object when left.contains(object) || !files.containsKey(object)) path,
  ]..sort();
  return UnusedFiles(paths, paths.fold(0, (int sum, String path) => sum + files[path]!.length), pictures);
}

bool _isPicture(String path) => path.startsWith('images/');

/// Finds files by any text that Iris would take for them, in a setting or not.
class _Names {
  final Map<String, List<String>> _files = <String, List<String>>{};
  final Set<int> _lengths = <int>{};

  _Names(Iterable<String> paths) {
    for (final String path in paths) {
      final String key = loadKey(path);
      final int name = key.lastIndexOf('/') + 1, dot = key.indexOf('.', name);
      for (final String text in <String>{
        for (final String form in <String>[key, if (dot > name) key.substring(0, dot)]) ...<String>[
          form,
          '${path.split('/').first}/$form',
          if (path.endsWith('.json') && form.contains('/')) form.substring(form.indexOf('/') + 1),
        ],
      }) {
        (_files[text] ??= <String>[]).add(path);
        _lengths.add(utf8.encode(text).length);
      }
    }
  }

  static const int _quote = 0x22, _escape = 0x5c, _part = 0x23, _dot = 0x2e;

  /// The files that the texts and keys of a JSON [document] name. An extension
  /// or a part of an object can follow the name.
  Set<String> within(Uint8List document) {
    final Set<String> found = <String>{};
    final List<int> ends = <int>[];
    int start = -1;
    bool escaped = false;
    for (int at = 0; at < document.length; at++) {
      final int byte = document[at];
      if (start < 0) {
        if (byte == _quote) start = at + 1;
      } else if (byte == _escape) {
        escaped = true;
        at++;
      } else if (byte == _part || byte == _dot) {
        ends.add(at);
      } else if (byte == _quote) {
        if (escaped) {
          return found..addAll(within(utf8.encode(_plain(utf8.decode(document, allowMalformed: true)))));
        }
        ends.add(at);
        for (final int end in ends) {
          if (!_lengths.contains(end - start)) continue;
          found.addAll(_files[utf8.decode(Uint8List.sublistView(document, start, end), allowMalformed: true)] ?? const <String>[]);
        }
        ends.clear();
        start = -1;
      }
    }
    return found;
  }

  static final RegExp _escaped = RegExp(r'\\(?:u([0-9a-fA-F]{4})|(.))', dotAll: true);

  /// The same texts without escapes. What only an escape can hold is not part of a name.
  static String _plain(String json) => json.replaceAllMapped(_escaped, (Match escape) => switch ((escape[1], escape[2])) {
    (final String code, _) => switch (int.parse(code, radix: 16)) {
      _quote || _escape => ' ',
      final int unit => String.fromCharCode(unit),
    },
    (_, '/') => '/',
    _ => ' ',
  });
}
