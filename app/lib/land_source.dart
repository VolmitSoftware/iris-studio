/// The dimensions that regions take their land from, as Iris reads them for a preview. Their files belong to Minecraft
/// or to the author of a datapack, so they never get into a [Pack], which people save and publish.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'folder_sync.dart' show sameBytes;
import 'pack.dart';

/// The content of a file such as `land/minecraft/overworld.land`, or null when nobody has that dimension.
typedef LandSource = Future<Uint8List?> Function(String file);

const String _folder = 'land/', _ending = '.land';
final RegExp _id = RegExp(r'^[a-z0-9_.-]+:[a-z0-9_./-]+$');

/// The dimension in a [file] of land.
String landIn(String file) => file.substring(_folder.length, file.length - _ending.length).replaceFirst('/', ':');

/// The files of land that the regions of [pack] need.
Set<String> landsOf(Pack pack) => <String>{
  for (final MapEntry<String, Uint8List> file in pack.files.entries)
    if (file.key.startsWith('regions/'))
      if (_known[file.value] ??= _read(file.value) case final String land when land.isNotEmpty) land,
};

// An edit keeps the bytes of the other regions.
final Expando<String> _known = Expando<String>();

String _read(Uint8List region) {
  try {
    if (jsonDecode(utf8.decode(region)) case {'land': {'dimension': final String id}} when _id.hasMatch(id)) {
      return '$_folder${id.replaceFirst(':', '/')}$_ending';
    }
  } on FormatException {
    // Iris tells where the file is broken.
  }
  return '';
}

/// Every land that the regions of [pack] need and [source] has.
Future<Map<String, Uint8List>> gatherLands(Pack pack, LandSource? source) async => <String, Uint8List>{
  if (source != null)
    for (final String file in landsOf(pack)) file: ?await source(file),
};

/// Keeps the land that previews asked for until the mods or the server behind it change.
class PreviewLands {
  final LandSource _make;
  final Map<String, Future<Uint8List?>> _files = <String, Future<Uint8List?>>{};

  /// What previews have by now. Null for what they could not get.
  final Map<String, Uint8List?> _given = <String, Uint8List?>{};
  PreviewLands(this._make);

  /// Whether a preview asked for land.
  bool get used => _files.isNotEmpty || _given.isNotEmpty;

  Future<Uint8List?> file(String file) async {
    final Future<Uint8List?> made = _files[file] ??= _make(file);
    Uint8List? land;
    try {
      return land = await made;
    } finally {
      if (identical(_files[file], made)) {
        _given[file] = land;
        // Minecraft's files can still arrive later.
        if (land == null) _files.remove(file);
      }
    }
  }

  /// Makes the land again. Answers whether previews that have it show something else now.
  Future<bool> renew() async {
    final Map<String, Uint8List?> before = <String, Uint8List?>{for (final String file in _files.keys) file: null, ..._given};
    _files.clear();
    bool changed = false;
    for (final MapEntry<String, Uint8List?>(key: String file, value: Uint8List? old) in before.entries) {
      Uint8List? now;
      try {
        now = await this.file(file);
      } on Object {
        // The preview tells why it has no land.
      }
      changed |= now == null ? old != null : !sameBytes(old, now);
    }
    return changed;
  }
}
