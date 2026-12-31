import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart'
    show
        ArchiveLimitException,
        DeflateLevel,
        ZLibDecoder,
        ZLibEncoder,
        getCrc32;

import 'pack_files.dart' show checkPath;

const int _localHeader = 0x04034b50;
const int _centralHeader = 0x02014b50;
const int _endRecord = 0x06054b50;
const int _locator64 = 0x07064b50;
const int _endRecord64 = 0x06064b50;
const int _maxTotal = 512 * 1024 * 1024;

const String _cp437 =
    'ÇüéâäàåçêëèïîìÄÅÉæÆôöòûùÿÖÜ¢£¥₧ƒáíóúñÑªº¿⌐¬½¼¡«»'
    '░▒▓│┤╡╢╖╕╣║╗╝╜╛┐└┴┬├─┼╞╟╚╔╩╦╠═╬╧╨╤╥╙╘╒╓╫╪┘┌█▄▌▐▀'
    'αßΓπΣσµτΦΘΩδ∞φε∩≡±≥≤⌠⌡÷≈°∙·√ⁿ²■\u00a0';

int crc32(Uint8List data) => getCrc32(data);

/// The location and checks for one file. A worker can receive these without
/// copying the archive or reading its central directory again.
class ZipSlice {
  final String name;
  final int method, crc, packed, size, start;
  const ZipSlice._(this.name, this.method, this.crc, this.packed, this.size, this.start);

  FormatException get checksumError =>
      FormatException('zip: CRC32 of $name does not match');
  FormatException get sizeError =>
      FormatException('zip: uncompressed size of $name does not match');

  Uint8List inflateFrom(Uint8List archive) {
    final Uint8List body = Uint8List.sublistView(archive, start, start + packed);
    final Uint8List data;
    try {
      // A small entry can expand to gigabytes, so inflation stops at its own size.
      data = method == 0
          ? Uint8List.fromList(body)
          : const ZLibDecoder().decodeBytes(body, raw: true, maxOutputSize: size);
    } on ArchiveLimitException {
      throw sizeError;
    }
    if (data.length != size) throw sizeError;
    if (crc32(data) != crc) throw checksumError;
    return data;
  }
}

/// One record of the central directory, with the archive it came from.
class ZipEntry extends ZipSlice {
  final Uint8List _archive;
  final bool folder, link;
  const ZipEntry._(
    this._archive,
    super.name,
    super.method,
    super.crc,
    super.packed,
    super.size,
    super.start, {
    required this.folder,
    required this.link,
  }) : super._();

  ZipSlice get slice => ZipSlice._(name, method, crc, packed, size, start);

  /// The compressed bytes, without a copy.
  Uint8List get body => Uint8List.sublistView(_archive, start, start + packed);

  /// The checked content in a buffer of its own.
  Uint8List inflate() => inflateFrom(_archive);
}

String _decodeName(Uint8List bytes) {
  try {
    return utf8.decode(bytes);
  } on FormatException {
    return String.fromCharCodes(<int>[
      for (final int c in bytes) c < 128 ? c : _cp437.codeUnitAt(c - 128),
    ]);
  }
}

/// Reads the central directory without inflating anything.
List<ZipEntry> zipDirectory(Uint8List bytes) {
  try {
    return _directory(bytes);
    // Dart throws a RangeError here and a compiled browser client does not.
  } on ArgumentError {
    throw const FormatException('zip: central directory is damaged');
  }
}

/// Where the record that ends an archive begins.
int _endOf(ByteData data) {
  int end = data.lengthInBytes - 22;
  while (end >= 0 &&
      !(data.getUint32(end, Endian.little) == _endRecord &&
          end + 22 + data.getUint16(end + 20, Endian.little) <= data.lengthInBytes)) {
    end--;
  }
  if (end < 0) {
    throw const FormatException('zip: end of central directory not found');
  }
  return end;
}

/// The text that ends an archive. Git writes the commit there.
String zipComment(Uint8List bytes) {
  final int start = _endOf(ByteData.sublistView(bytes)) + 22;
  return latin1.decode(Uint8List.sublistView(bytes, start, start + ByteData.sublistView(bytes).getUint16(start - 2, Endian.little)));
}

List<ZipEntry> _directory(Uint8List bytes) {
  final ByteData data = ByteData.sublistView(bytes);
  int u16(int at) => data.getUint16(at, Endian.little);
  int u32(int at) => data.getUint32(at, Endian.little);
  int u64(int at) => u32(at) + u32(at + 4) * 0x100000000;
  bool marks(int at, int signature) =>
      at >= 0 && at + 4 <= bytes.length && u32(at) == signature;

  final int end = _endOf(data);
  int count = u16(end + 10), length = u32(end + 12), offset = u32(end + 16);
  int limit = end;
  if (marks(end - 20, _locator64)) {
    // Bytes in front of the archive shift the recorded position.
    final int recorded = u64(end - 12);
    final int at = marks(recorded, _endRecord64) ? recorded : end - 76;
    if (!marks(at, _endRecord64)) {
      throw const FormatException(
        'Invalid zip64 end of central directory offset',
      );
    }
    count = u64(at + 32);
    length = u64(at + 40);
    offset = u64(at + 48);
    limit = at;
  }
  final int shift = limit - length - offset;
  final int prefix =
      !marks(offset, _centralHeader) && marks(offset + shift, _centralHeader)
      ? shift
      : 0;
  int cursor = offset + prefix;
  if (cursor + length > limit) {
    throw const FormatException('zip: central directory is damaged');
  }
  final int stop = cursor + length;
  final List<ZipEntry> result = <ZipEntry>[];
  while (cursor < stop) {
    if (!marks(cursor, _centralHeader)) {
      throw const FormatException('zip: central directory is damaged');
    }
    final int made = u16(cursor + 4), flags = u16(cursor + 8);
    final int method = u16(cursor + 10), crc = u32(cursor + 16);
    int packed = u32(cursor + 20), size = u32(cursor + 24);
    final int nameLength = u16(cursor + 28), extraLength = u16(cursor + 30);
    final int commentLength = u16(cursor + 32), attributes = u32(cursor + 38);
    int local = u32(cursor + 42);
    final int extra = cursor + 46 + nameLength;
    final String name = _decodeName(
      Uint8List.sublistView(bytes, cursor + 46, extra),
    );
    for (int at = extra; at + 4 <= extra + extraLength;) {
      final int id = u16(at), next = at + 4 + u16(at + 2);
      if (id == 1) {
        int field = at + 4;
        int take(int value) {
          if (value != 0xffffffff || field + 8 > next) return value;
          field += 8;
          return u64(field - 8);
        }

        size = take(size);
        packed = take(packed);
        local = take(local);
      }
      at = next;
    }
    cursor = extra + extraLength + commentLength;
    if (cursor > stop) {
      throw const FormatException('zip: central directory header is damaged');
    }
    local += prefix;
    if (!marks(local, _localHeader)) {
      throw FormatException('zip: local header of $name is damaged');
    }
    if (flags & 1 != 0) {
      throw FormatException('zip: wrong or missing password for $name');
    }
    if (method != 0 && method != 8) {
      throw FormatException('zip: unsupported compression method for $name');
    }
    final int start = local + 30 + u16(local + 26) + u16(local + 28);
    if (start + packed > bytes.length) {
      throw FormatException('zip: content of $name is truncated');
    }
    final int mode = attributes >>> 16, system = made >> 8;
    result.add(
      ZipEntry._(
        bytes,
        name,
        method,
        crc,
        packed,
        size,
        start,
        folder:
            name.endsWith('/') ||
            name.endsWith(r'\') ||
            system == 0 && attributes & 0x10 != 0 ||
            system == 3 && mode & 0xf000 == 0x4000,
        link: mode & 0xf000 == 0xa000,
      ),
    );
  }
  if (result.length != count && result.length != count % 0x10000) {
    throw const FormatException(
      'zip: central directory entry count does not match',
    );
  }
  return result;
}

/// The files of a pack archive after every check that needs no inflating.
List<ZipEntry> packEntries(Uint8List bytes) {
  final List<ZipEntry> files = <ZipEntry>[];
  final Set<String> names = <String>{};
  int total = 0;
  for (final ZipEntry entry in zipDirectory(bytes)) {
    if (entry.link) throw const FormatException('Links are not supported');
    if (entry.folder) continue;
    checkPath(entry.name);
    total += entry.size;
    if (total > _maxTotal) {
      throw const FormatException('Expanded pack exceeds 512 MiB');
    }
    if (!names.add(entry.name)) {
      throw FormatException('Duplicate file: ${entry.name}');
    }
    files.add(entry);
  }
  return files;
}

/// Inflates on the current thread. The UI uses StudioHost.readArchive.
Map<String, Uint8List> unzip(Uint8List bytes) => <String, Uint8List>{
  for (final ZipEntry entry in packEntries(bytes)) entry.name: entry.inflate(),
};

/// Deflates on the current thread. The UI uses StudioHost.writeArchive.
Uint8List writeZip(Map<String, Uint8List> files, {DateTime? modified}) {
  final ZipWriter writer = ZipWriter(modified ?? DateTime.now());
  for (final MapEntry<String, Uint8List> file in files.entries) {
    writer.deflate(file.key, file.value);
  }
  return writer.finish();
}

/// Lays out an archive. The entries can be deflated anywhere.
class ZipWriter {
  final int _date, _clock;
  final BytesBuilder _out = BytesBuilder(copy: false);
  final BytesBuilder _directory = BytesBuilder(copy: false);
  int _count = 0;
  ZipWriter(DateTime time)
    : _date = (time.year - 1980) << 9 | time.month << 5 | time.day,
      _clock = time.hour << 11 | time.minute << 5 | time.second ~/ 2;

  void deflate(String path, Uint8List data) {
    final Uint8List zlib = const ZLibEncoder().encodeBytes(
      data,
      level: DeflateLevel.bestSpeed,
    );
    // The two header bytes and the checksum belong to zlib, not to ZIP.
    add(
      path,
      data,
      Uint8List.sublistView(zlib, 2, zlib.length - 4),
      crc32(data),
    );
  }

  /// [deflated] is the raw stream for [data] and [crc] its CRC-32.
  void add(String path, Uint8List data, Uint8List deflated, int crc) {
    final Uint8List name = utf8.encode(path);
    final bool store = deflated.length >= data.length;
    final Uint8List body = store ? data : deflated;
    final int offset = _out.length;
    final ByteData common = ByteData(26)
      ..setUint16(0, 20, Endian.little)
      ..setUint16(2, 0x800, Endian.little)
      ..setUint16(4, store ? 0 : 8, Endian.little)
      ..setUint16(6, _clock, Endian.little)
      ..setUint16(8, _date, Endian.little)
      ..setUint32(10, crc, Endian.little)
      ..setUint32(14, body.length, Endian.little)
      ..setUint32(18, data.length, Endian.little)
      ..setUint16(22, name.length, Endian.little);
    _count++;
    _out
      ..add(_word(_localHeader))
      ..add(common.buffer.asUint8List())
      ..add(name)
      ..add(body);
    _directory
      ..add(_word(_centralHeader))
      ..add(<int>[20, 3])
      ..add(common.buffer.asUint8List())
      ..add(Uint8List(6))
      ..add(_word(0x81a4 * 0x10000))
      ..add(_word(offset))
      ..add(name);
  }

  Uint8List finish() {
    final int offset = _out.length, length = _directory.length;
    if (_count >= 0xffff || offset + length >= 0xffffffff) {
      throw const FormatException('Too many files for a ZIP archive');
    }
    final ByteData end = ByteData(22)
      ..setUint32(0, _endRecord, Endian.little)
      ..setUint16(8, _count, Endian.little)
      ..setUint16(10, _count, Endian.little)
      ..setUint32(12, length, Endian.little)
      ..setUint32(16, offset, Endian.little);
    _out
      ..add(_directory.takeBytes())
      ..add(end.buffer.asUint8List());
    return _out.takeBytes();
  }
}

Uint8List _word(int value) =>
    (ByteData(4)..setUint32(0, value, Endian.little)).buffer.asUint8List();
