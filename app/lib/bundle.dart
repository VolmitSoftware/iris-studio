import 'dart:collection';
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
  final Map<String, int> names = <String, int>{};
  final Uint32List ends = Uint32List(header.length + 1)..[0] = at;
  int count = 0;
  for (final Object? entry in header) {
    if (entry case [final String name, final int size] when size >= 0 && at + size <= raw.length) {
      names[name] = count;
      ends[++count] = at += size;
    } else {
      damaged();
    }
  }
  if (at != raw.length) damaged();
  return _Bundle(names, ends, raw);
}

/// Keeps every file of [files] in one block.
Map<String, Uint8List> bundled(Map<String, Uint8List> files) {
  final Map<String, int> names = <String, int>{};
  final Uint32List ends = Uint32List(files.length + 1);
  final BytesBuilder raw = BytesBuilder(copy: false);
  for (final MapEntry<String, Uint8List>(:String key, :Uint8List value) in files.entries) {
    raw.add(value);
    final int at = names[key] = names.length;
    ends[at + 1] = raw.length;
  }
  return _Bundle(names, ends, raw.takeBytes());
}

/// Where the files of some [Blocks] lie. Only they know what the [places] mean.
typedef BlockTable = ({Map<String, int> names, TypedData places, List<Uint8List> blocks});

/// Files that lie together in a few blocks of bytes.
abstract interface class Blocks<V> {
  /// The same files with each block where [place] says.
  Map<String, V> placed(Uint8List Function(Uint8List block) place);

  /// What another thread needs for the same files.
  BlockTable get table;
}

/// The files of a bundle again from its [table].
Map<String, Uint8List> bundleOf(BlockTable table) =>
    _Bundle(table.names, table.places as Uint32List, table.blocks.single);

/// No object for each file, because bundles are also sent to other threads.
class _Bundle extends UnmodifiableMapBase<String, Uint8List> implements Blocks<Uint8List> {
  final Map<String, int> _names;
  final Uint32List _ends;
  final Uint8List _raw;
  // Packs compare their files by identity, so a file is always the same object.
  final List<Uint8List?> _files;
  _Bundle(this._names, this._ends, this._raw) : _files = List<Uint8List?>.filled(_ends.length, null);

  @override
  Map<String, Uint8List> placed(Uint8List Function(Uint8List block) place) => _Bundle(_names, _ends, place(_raw));

  @override
  BlockTable get table => (names: _names, places: _ends, blocks: <Uint8List>[_raw]);

  @override
  Iterable<String> get keys => _names.keys;
  @override
  int get length => _names.length;
  @override
  bool containsKey(Object? key) => _names.containsKey(key);

  @override
  Uint8List? operator [](Object? key) {
    final int? at = _names[key];
    return at == null ? null : _files[at] ??= Uint8List.sublistView(_raw, _ends[at], _ends[at + 1]);
  }
}
