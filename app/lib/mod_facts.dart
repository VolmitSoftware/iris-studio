/// What single files of a pack say about blocks and mods. It is kept for as long as the bytes are.
library;

import 'dart:typed_data';

import 'atlas.dart' show Json;
import 'iob.dart';
import 'mod_blocks.dart';
import 'mod_draft.dart';
import 'mod_json.dart';
import 'pack.dart';

/// Where palettes keep their blocks.
const List<String> paletteFields = <String>['palette', 'topPalette'];

class FileFacts {
  static final FileFacts none = FileFacts._(const <String, dynamic>{});
  static final Expando<FileFacts> _known = Expando<FileFacts>();
  static final Expando<Set<String>> _objects = Expando<Set<String>>();
  static final RegExp _id = RegExp(r'^#?([a-z0-9_.\-]+):[a-z0-9_./\-]+');

  /// The number of palettes that have each block.
  final Map<String, int> palettes = <String, int>{};

  /// The objects of each placement.
  final List<Set<String>> placements = <Set<String>>[];

  /// The namespaces of everything it names.
  final Set<String> namespaces = <String>{};

  /// The texts that can be the path of another file.
  final Set<String> paths = <String>{};

  FileFacts._(Object? document) {
    _walk(document);
  }

  static FileFacts of(Pack pack, String file) {
    final Uint8List? bytes = pack.files[file];
    if (bytes == null || !file.endsWith('.json')) return none;
    return _known[bytes] ??= FileFacts._(documentIn(pack, file));
  }

  /// The ids of the blocks of an object.
  static Set<String> inObject(Pack pack, String key) {
    final Uint8List? bytes = pack.files['objects/$key.iob'];
    if (bytes == null) return const <String>{};
    return _objects[bytes] ??= <String>{for (final String state in objectBlocks(bytes)) fullId(state.split('[').first)};
  }

  void _walk(Object? value) {
    if (value is List) {
      value.forEach(_walk);
    } else if (value is Json) {
      for (final String field in paletteFields) {
        if (value[field] case final List<Object?> palette) {
          for (final String block in <String>{for (final Object? entry in palette) ?paletteBlock(entry)}) {
            palettes[block] = (palettes[block] ?? 0) + 1;
          }
        }
      }
      if (value['place'] case final List<Object?> place when place.isNotEmpty) placements.add(place.whereType<String>().toSet());
      value.forEach((String key, Object? each) {
        _walk(each);
        _name(key);
      });
    } else if (value is String) {
      _name(value);
    }
  }

  void _name(String text) {
    if (!text.contains(':')) {
      if (text.contains('/')) paths.add(text);
      return;
    }
    if (_id.firstMatch(text) case final RegExpMatch id) namespaces.add(id[1]!);
  }
}

/// The block of an entry of a palette.
String? paletteBlock(Object? entry) => switch (asJson(entry)?['block']) {
  final String block when block.isNotEmpty => blockId(block.split('[').first),
  _ => null,
};
