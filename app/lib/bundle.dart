import 'dart:convert';
import 'dart:typed_data';

/// The files of one decompressed bundle written by tool/bundles.py. They
/// share [raw], so nothing is copied.
Map<String, Uint8List> readBundle(Uint8List raw) {
  Never damaged() => throw const FormatException('Damaged app data');
  if (raw.length < 4) damaged();
  int at = 4 + ByteData.sublistView(raw).getUint32(0, Endian.little);
  if (at > raw.length) damaged();
  final Object? header = jsonDecode(utf8.decode(Uint8List.sublistView(raw, 4, at)));
  if (header is! List) damaged();
  final Map<String, Uint8List> files = <String, Uint8List>{};
  for (final Object? entry in header) {
    if (entry case [final String name, final int size] when size >= 0 && at + size <= raw.length) {
      files[name] = Uint8List.sublistView(raw, at, at += size);
    } else {
      damaged();
    }
  }
  if (at != raw.length) damaged();
  return files;
}
