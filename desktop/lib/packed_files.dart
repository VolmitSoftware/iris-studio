import 'dart:isolate';
import 'dart:typed_data';

/// Files on their way to another isolate in one block. Thousands of them
/// sent one by one hold up the interface.
class PackedFiles {
  static const int _gone = -1;
  final List<String> _names;
  final Int32List _sizes;
  final TransferableTypedData _bytes;

  PackedFiles(Map<String, Uint8List?> files)
    : _names = files.keys.toList(growable: false),
      _sizes = Int32List.fromList(<int>[for (final Uint8List? file in files.values) file?.length ?? _gone]),
      _bytes = TransferableTypedData.fromList(files.values.nonNulls.toList(growable: false));

  /// Works once, in the isolate that received them.
  Map<String, Uint8List?> open() {
    final ByteBuffer bytes = _bytes.materialize();
    int at = 0;
    return <String, Uint8List?>{
      for (final (int i, String name) in _names.indexed)
        name: _sizes[i] == _gone ? null : bytes.asUint8List((at += _sizes[i]) - _sizes[i], _sizes[i]),
    };
  }
}
