/// JSON of other people's files, which can be damaged or built to break a reader.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'atlas.dart' show Json;

const int _maxJson = 8 << 20, _maxDepth = 128;

/// The object in [bytes], or null when there is none that can be read.
Json? modJson(Uint8List? bytes) {
  if (bytes == null || bytes.length > _maxJson || !_shallow(bytes)) return null;
  final String text = utf8.decode(bytes, allowMalformed: true);
  Object? read(String text) {
    try {
      return jsonDecode(text);
    } on FormatException {
      return null;
    }
  }

  // Minecraft and Fabric accept line breaks inside of a text.
  final Object? data = read(text) ?? read(text.replaceAll(RegExp(r'[\x00-\x1f\ufeff]'), ' '));
  return data is Json ? data : null;
}

/// Everything here walks JSON by recursion, so it has to have an end.
bool _shallow(Uint8List bytes) {
  int depth = 0;
  bool text = false;
  for (int i = 0; i < bytes.length; i++) {
    final int unit = bytes[i];
    if (text) {
      if (unit == 0x5c) i++;
      if (unit == 0x22) text = false;
    } else if (unit == 0x22) {
      text = true;
    } else if (unit == 0x7b || unit == 0x5b) {
      if (++depth > _maxDepth) return false;
    } else if (unit == 0x7d || unit == 0x5d) {
      depth--;
    }
  }
  return true;
}

/// [id] with a namespace.
String fullId(String id) => id.contains(':') ? id : 'minecraft:$id';

String namespaceOf(String id) => id.contains(':') ? id.split(':').first : 'minecraft';

Json? asJson(Object? value) => value is Json ? value : null;

List<Object?> asList(Object? value) => value is List ? value : value == null ? const <Object?>[] : <Object?>[value];

double? asNumber(Object? value) => value is num ? value.toDouble() : null;

/// A name for an id that has none: `tin_works` is Tin Works.
String titleOf(String id) => <String>[
  for (final String word in id.split(RegExp(r'[_\-./ ]+')))
    if (word.isNotEmpty) word[0].toUpperCase() + word.substring(1),
].join(' ');
