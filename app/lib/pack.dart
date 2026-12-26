import 'dart:convert';
import 'dart:typed_data';

import 'atlas.dart';
import 'iris_values.dart';
import 'pack_files.dart';
import 'zip.dart';

part 'world_height.dart';

final identifier = RegExp(r'^[a-z0-9_-]{1,64}$');
Uint8List encodeDocument(Object data) =>
    utf8.encode('${const JsonEncoder.withIndent('  ').convert(data)}\n');

/// Snapshots share unmodified bytes. Decode only the resource being edited.
class Pack {
  final String key;
  final PackFiles files;

  /// Another number once the land that regions take from other dimensions is another. No file of the pack holds it.
  final int lands;
  Pack(this.key, Map<String, Uint8List> source, {this.lands = 0}) : files = PackFiles(source) {
    if (!identifier.hasMatch(key)) {
      throw const FormatException('Invalid pack identifier');
    }
  }

  /// Finds the pack inside the files of an archive or a folder. A compiled
  /// .iris file names its main dimension.
  factory Pack.open(Map<String, Uint8List> input, {String? filename}) {
    final roots = <String>{};
    final dimensions = <String>[];
    final pattern = RegExp(r'^(.*?)(?:dimensions/)([a-z0-9_-]{1,64})\.json$');
    for (final name in input.keys) {
      checkPath(name);
      final m = pattern.firstMatch(name);
      if (m != null && (m[1]!.isEmpty || m[1]!.endsWith('/'))) {
        roots.add(m[1]!);
        dimensions.add(m[2]!);
      }
    }
    if (roots.length != 1) {
      throw const FormatException(
        'Select one pack containing dimensions/<key>.json',
      );
    }
    final prefix = roots.single;
    final folder = prefix.split('/').reversed.skip(1).firstOrNull;
    final Map<String, Uint8List> files = <String, Uint8List>{
      for (final e in input.entries)
        if (e.key.startsWith(prefix)) e.key.substring(prefix.length): e.value,
    };
    if (filename != null && filename.toLowerCase().endsWith('.iris')) {
      final id = filename.substring(0, filename.length - 5);
      if (identifier.hasMatch(id) && files.containsKey('dimensions/$id.json')) {
        return Pack(id, files);
      }
    }
    return Pack(
      dimensions.contains(folder) ? folder! : dimensions.first,
      files,
    );
  }

  /// Inflates on the current thread. The UI uses StudioHost.readArchive.
  factory Pack.unzip(Uint8List bytes, {String? filename}) =>
      Pack.open(unzip(bytes), filename: filename);

  String get dimension => 'dimensions/$key.json';
  Json read(String path) {
    final data = jsonDecode(utf8.decode(files[path]!));
    if (data is! Json) throw FormatException('Expected an object in $path');
    return data;
  }

  /// Writes the given files in one step. A null removes one.
  Pack edit(Map<String, Uint8List?> changes, {String? key}) =>
      Pack(key ?? this.key, files.change(changes), lands: lands);
  Pack write(String path, Object data) =>
      edit(<String, Uint8List?>{path: data is Uint8List ? data : encodeDocument(data)});
  Pack remove(String path) => edit(<String, Uint8List?>{path: null});

  /// The files as an archive names them, inside a folder with the pack key.
  Map<String, Uint8List> get archive => <String, Uint8List>{
    for (final MapEntry<String, Uint8List> e in files.entries) '$key/${e.key}': e.value,
  };

  /// Deflates on the current thread. The UI uses StudioHost.writeArchive.
  Uint8List zip() => writeZip(archive);
}

/// The undo steps of a draft. The oldest are dropped once there are too many
/// or once the files only they need take too much memory.
class History {
  static const int maxVersions = 200;
  final int maxBytes;
  final List<Pack> versions;
  final List<int> _replaced;
  int index;

  /// How many versions came before the first one that is still here.
  int dropped;
  History(Pack pack, {this.maxBytes = 64 << 20})
    : versions = <Pack>[pack],
      _replaced = <int>[],
      index = 0,
      dropped = 0;
  History.of(
    this.versions,
    this.index, {
    this.dropped = 0,
    this.maxBytes = 64 << 20,
  }) : _replaced = <int>[] {
    for (int i = 1; i < versions.length; i++) {
      _replaced.add(_cost(versions[i - 1], versions[i]));
    }
    _trim();
  }

  History._(
    this.versions,
    this._replaced,
    this.index,
    this.dropped,
    this.maxBytes,
  );

  /// The same steps in lists that later edits do not touch.
  History copy() => History._(
    List<Pack>.of(versions),
    List<int>.of(_replaced),
    index,
    dropped,
    maxBytes,
  );

  Pack get current => versions[index];
  bool get canUndo => index > 0;
  bool get canRedo => index + 1 < versions.length;
  void edit(Pack next) {
    _replaced
      ..removeRange(index, _replaced.length)
      ..add(_cost(current, next));
    versions
      ..removeRange(++index, versions.length)
      ..add(next);
    _trim();
  }

  /// The steps after another program changed [files], with what stands for each earlier version.
  /// Files that no step touched change in all of them, so that an undo leaves them alone. The
  /// others get a step of their own.
  (History, Map<Pack, Pack>) adopt(Map<String, Uint8List?> files) {
    final Set<String> touched = <String>{
      for (int i = 1; i < versions.length; i++)
        for (final String path in versions[i].files.difference(versions[i - 1].files)) path.toLowerCase(),
    };
    final Map<String, Uint8List?> step = <String, Uint8List?>{}, everywhere = <String, Uint8List?>{};
    files.forEach((String path, Uint8List? bytes) {
      (touched.contains(path.toLowerCase()) ? step : everywhere)[path] = bytes;
    });
    final History next = copy();
    final Map<Pack, Pack> moved = Map<Pack, Pack>.identity();
    if (everywhere.isNotEmpty) {
      Pack older = versions.first;
      next.versions.first = moved[older] = older.edit(everywhere);
      for (int i = 1; i < versions.length; i++) {
        final Pack version = versions[i];
        next.versions[i] = moved[version] = next.versions[i - 1].edit(<String, Uint8List?>{
          for (final String path in version.files.difference(older.files)) path: version.files[path],
        }, key: version.key);
        older = version;
      }
    }
    if (step.isNotEmpty) next.edit(next.current.edit(step));
    return (next, moved);
  }

  /// The same steps with other land from other dimensions, and what stands for each version.
  (History, Map<Pack, Pack>) reland(int lands) {
    final History next = copy();
    final Map<Pack, Pack> moved = Map<Pack, Pack>.identity();
    for (final (int i, Pack version) in versions.indexed) {
      next.versions[i] = moved[version] = Pack(version.key, version.files, lands: lands);
    }
    return (next, moved);
  }

  /// Continues with the steps of [next].
  void follow(History next) {
    versions
      ..clear()
      ..addAll(next.versions);
    _replaced
      ..clear()
      ..addAll(next._replaced);
    index = next.index;
    dropped = next.dropped;
  }

  // The bytes that only the older of two neighbours holds.
  static int _cost(Pack older, Pack newer) {
    int total = 0;
    for (final String path in newer.files.difference(older.files)) {
      total += older.files[path]?.length ?? 0;
    }
    return total;
  }

  void _trim() {
    int total = _replaced.fold(0, (int sum, int bytes) => sum + bytes);
    int count = 0;
    while (index - count > 1 &&
        (versions.length - count > maxVersions || total > maxBytes)) {
      total -= _replaced[count++];
    }
    if (count == 0) return;
    versions.removeRange(0, count);
    _replaced.removeRange(0, count);
    index -= count;
    dropped += count;
  }

  void undo() {
    if (canUndo) index--;
  }

  void redo() {
    if (canRedo) index++;
  }
}
