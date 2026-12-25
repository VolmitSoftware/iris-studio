part of 'region.dart';

/// Where the picture of one chunk comes from. An [earlier] one is from before the last change.
enum ChunkStage { none, outline, estimate, earlier, land, complete }

/// The pictures that a change is found with: bare land of the generator, and an outline and an estimate of the same pack.
enum ChunkPrint { land, outline, estimate }

/// One picture of a region that is still generated. [land] and [complete] count its chunks.
typedef RegionStep = ({RegionVolume volume, int land, int complete, bool estimated});

extension RegionProgress on RegionStep {
  String get progress =>
      land < RegionStream.chunks ? 'Terrain · ${grouped(land)} / 1,024 chunks' : 'Details · ${grouped(complete)} / 1,024 chunks';
}

/// Puts a region together while its parts come in. The interface only waits for the pictures.
abstract interface class RegionIntake {
  /// Hosts with threads set their own.
  static RegionIntake Function(int x, int z, RegionVolume? behind) open = _HereIntake.new;

  /// Takes a part of `StudioTerrain`. With [caves] the picture already knows its cavities.
  Future<RegionStep> add(Uint8List part, {required bool caves});

  /// Shows [sketch] where nothing generated is. An earlier picture only gives way where its own prints, or else those
  /// of [before], tell that the land changed.
  Future<RegionStep> estimate(RegionVolume sketch, {Uint32List? before, required bool caves});
  void close();
}

class _HereIntake implements RegionIntake {
  final RegionStream _stream;
  _HereIntake(int x, int z, RegionVolume? behind) : _stream = RegionStream(x, z, behind: behind);
  @override
  Future<RegionStep> add(Uint8List part, {required bool caves}) async => _stream.add(part);
  @override
  Future<RegionStep> estimate(RegionVolume sketch, {Uint32List? before, required bool caves}) async =>
      _stream.estimate(sketch, before: before);
  @override
  void close() {}
}

/// 256 columns of a chunk inside the arrays of the picture they came with.
class _ChunkRuns {
  final Uint32List runs, offsets;
  final int column;
  final ChunkStage stage;
  const _ChunkRuns(this.runs, this.offsets, this.column, this.stage);
  int get start => offsets[column];
  int get length => offsets[column + 256] - start;
}

/// The chunks of one region from whatever is known best. Every step is a volume
/// of its own, so none changes under a moving camera.
class RegionStream {
  static const int chunks = 1024;
  static const int _magic = 0x49525032;
  static const FormatException _broken = FormatException('Invalid region part');
  final int x, z;

  /// Makes the arrays of the volumes.
  final Uint32List Function(int length) allocate;
  final Map<String, int> _ids = <String, int>{};
  final List<_ChunkRuns?> _shown = List<_ChunkRuns?>.filled(chunks, null);

  /// The prints of this land, and those of the chunks that still show an earlier one.
  final Uint32List _prints = Uint32List(ChunkPrint.values.length * chunks), _earlier = Uint32List(ChunkPrint.values.length * chunks);
  final Uint8List _fresh = Uint8List(chunks);

  /// Bare land that did not show, because the earlier picture says more.
  final List<_ChunkRuns?> _held = List<_ChunkRuns?>.filled(chunks, null);
  int? _floor, _height;
  int _land = 0, _complete = 0;

  RegionStream(this.x, this.z, {RegionVolume? behind, this.allocate = Uint32List.new}) {
    if (behind == null) return;
    _fit(behind.floor, behind.height);
    _earlier.setAll(0, behind.prints);
    final Uint32List runs = _renamed(behind);
    for (int chunk = 0; chunk < chunks; chunk++) {
      final ChunkStage stage = switch (behind._stages?[chunk]) {
        final int known when known <= ChunkStage.estimate.index => ChunkStage.values[known],
        _ => ChunkStage.earlier,
      };
      if (stage != ChunkStage.none) {
        _shown[chunk] = _ChunkRuns(runs, behind._offsets, chunk << 8, stage);
      }
    }
  }

  int _id(String block) => _ids.putIfAbsent(block, () => _ids.length);

  /// A picture of another height has no place in this one.
  void _fit(int floor, int height) {
    if (floor == _floor && height == _height) return;
    if (_land > 0) throw _broken;
    _floor = floor;
    _height = height;
    _shown.fillRange(0, chunks, null);
    _earlier.fillRange(0, _earlier.length, 0);
    _ids.clear();
  }

  List<int> _names(List<String> palette) {
    final List<int> ids = <int>[for (final String block in palette) _id(block) << 16];
    if (_ids.length > 65536) throw const FormatException('Region palette overflow');
    return ids;
  }

  Uint32List _renamed(RegionVolume volume) {
    final List<int> ids = _names(volume.palette);
    if (ids.indexed.every(((int, int) id) => id.$1 << 16 == id.$2)) return volume._runs;
    final Uint32List runs = Uint32List(volume._runs.length);
    for (int i = 0; i < runs.length; i++) {
      final int run = volume._runs[i];
      runs[i] = ids[run >>> 16] | run & 65535;
    }
    return runs;
  }

  /// Copies the [prints] that are known.
  static void note(Uint32List prints, Uint32List into, {bool fill = false}) {
    for (int i = 0; i < prints.length; i++) {
      if (prints[i] != 0 && (!fill || into[i] == 0)) into[i] = prints[i];
    }
  }

  RegionStep estimate(RegionVolume sketch, {Uint32List? before}) {
    if (_land == 0) _fit(sketch.floor, sketch.height);
    if (sketch.floor == _floor && sketch.height == _height) {
      note(sketch.prints, _prints);
      if (before != null) note(before, _earlier, fill: true);
      final Uint32List runs = _renamed(sketch);
      final ChunkStage stage = sketch.outline ? ChunkStage.outline : ChunkStage.estimate;
      for (int chunk = 0; chunk < chunks; chunk++) {
        final ChunkStage was = _shown[chunk]?.stage ?? ChunkStage.none;
        if (was.index >= ChunkStage.land.index) continue;
        final _ChunkRuns next = _ChunkRuns(runs, sketch._offsets, chunk << 8, stage);
        if (was.index <= ChunkStage.outline.index || was == stage) {
          _show(chunk, next);
        } else if (_changed(chunk, ChunkPrint.outline)) {
          _show(chunk, _held[chunk] ?? next);
        } else if (stage == ChunkStage.estimate && _changed(chunk, ChunkPrint.estimate)) {
          _show(chunk, next);
        }
      }
    }
    return _step();
  }

  /// Whether the land under an earlier picture is known to be another one.
  bool _changed(int chunk, ChunkPrint kind) {
    final int at = kind.index * chunks + chunk;
    return _fresh[chunk] == 0 && _prints[at] != 0 && _earlier[at] != 0 && _prints[at] != _earlier[at];
  }

  void _show(int chunk, _ChunkRuns runs) {
    _shown[chunk] = runs;
    _held[chunk] = null;
    _fresh[chunk] = 1;
  }

  /// Works in the bytes of [part].
  RegionStep add(Uint8List part) {
    if (part.length < 24) throw _broken;
    final ByteData data = ByteData.sublistView(part);
    final int height = data.getUint16(16), count = data.getUint16(18), names = data.getUint32(20);
    if (data.getUint32(0) != _magic || data.getInt32(4) != x || data.getInt32(8) != z || height < 1 || height > 4064 ||
        count < 1 || count > chunks || names < 1 || names > 65535) {
      throw _broken;
    }
    _fit(data.getInt32(12), height);
    int pos = 24;
    final List<String> palette = <String>[];
    for (int i = 0; i < names; i++) {
      if (pos + 2 > part.length) throw _broken;
      final int size = data.getUint16(pos);
      pos += 2;
      if (size == 0 || pos + size > part.length) throw _broken;
      palette.add(utf8.decode(Uint8List.sublistView(part, pos, pos + size)));
      pos += size;
    }
    final int table = pos;
    pos += count * 8;
    if (pos > part.length || (part.length - pos) % 4 != 0) throw _broken;
    final Uint8List raw = Uint8List.sublistView(part, pos);
    final Uint32List runs = Uint32List.sublistView(raw.offsetInBytes % 4 == 0 ? raw : Uint8List.fromList(raw));
    final Uint32List offsets = Uint32List(count * 256 + 1);
    final List<int> ids = _names(palette);
    final List<int> prints = <int>[for (final String block in palette) block.hashCode & 0x1fffffff];
    int at = 0;
    for (int i = 0; i < count; i++) {
      final int key = data.getUint32(table + i * 8), end = at + data.getUint32(table + i * 8 + 4);
      if (key >= chunks * 2 || end > runs.length) throw _broken;
      int column = i << 8, last = -1, print = 0;
      for (; at < end; at++) {
        final int run = runs[at], id = run >>> 16, y = run & 65535;
        if (y == 0) {
          if (column == i + 1 << 8) throw _broken;
          offsets[column++] = at;
        } else if (column == i << 8 || y <= last) {
          throw _broken;
        }
        if (y >= height || id >= names) throw _broken;
        last = y;
        print = print * 31 + prints[id] + y & 0x1fffffff;
        runs[at] = ids[id] | y;
      }
      if (column != i + 1 << 8) throw _broken;
      offsets[column] = end;
      _take(key % chunks, key >= chunks, runs, offsets, i << 8, print | 1 << 29);
    }
    if (at != runs.length) throw _broken;
    return _step();
  }

  void _take(int chunk, bool complete, Uint32List runs, Uint32List offsets, int column, int print) {
    final ChunkStage? was = _shown[chunk]?.stage;
    if (was == ChunkStage.complete || !complete && _prints[chunk] != 0) throw _broken;
    if (complete) {
      _complete++;
      // Its land is unknown when it never came on its own.
      if (_prints[chunk] == 0) _land++;
      _show(chunk, _ChunkRuns(runs, offsets, column, ChunkStage.complete));
      return;
    }
    _land++;
    _prints[chunk] = print;
    // The old picture says more than bare ground, as long as the land is the same or nobody knows.
    final int old = _earlier[chunk];
    final bool kept = _fresh[chunk] == 0 && (old == print || old == 0 && was == ChunkStage.earlier);
    final _ChunkRuns land = _ChunkRuns(runs, offsets, column, ChunkStage.land);
    kept ? _held[chunk] = land : _show(chunk, land);
  }

  RegionStep _step() {
    final int? air = _shown.contains(null) ? _id('minecraft:air') << 16 : null;
    int length = 0;
    for (final _ChunkRuns? chunk in _shown) {
      length += chunk?.length ?? 256;
    }
    final Uint32List runs = allocate(length), offsets = allocate(chunks * 256 + 1);
    final Uint8List stages = Uint8List(chunks);
    final Uint32List prints = Uint32List.fromList(_earlier);
    int at = 0, column = 0;
    for (int i = 0; i < chunks; i++) {
      final _ChunkRuns? chunk = _shown[i];
      if (chunk == null) {
        for (int k = 0; k < 256; k++) {
          offsets[column++] = at;
          runs[at++] = air!;
        }
        continue;
      }
      final int start = chunk.start, size = chunk.length, first = chunk.column;
      for (int k = 0; k < 256; k++) {
        offsets[column++] = at + chunk.offsets[first + k] - start;
      }
      runs.setRange(at, at += size, chunk.runs, start);
      stages[i] = chunk.stage.index;
      if (_fresh[i] == 0) continue;
      for (int k = i; k < prints.length; k += chunks) {
        prints[k] = _prints[k];
      }
    }
    offsets[column] = at;
    final RegionVolume volume = RegionVolume._(
        x, z, _floor!, _height!, 32, _complete == chunks ? _tidy(runs) : _ids.keys.toList(), runs, offsets)
      .._stages = stages
      .._prints = prints;
    return (volume: volume, land: _land, complete: _complete, estimated: stages.contains(ChunkStage.estimate.index) || stages.contains(ChunkStage.outline.index));
  }

  /// Leaves out the blocks that only stood in earlier pictures.
  List<String> _tidy(Uint32List runs) {
    final Uint8List used = Uint8List(_ids.length);
    for (int i = 0; i < runs.length; i++) {
      used[runs[i] >>> 16] = 1;
    }
    if (!used.contains(0)) return _ids.keys.toList();
    final Uint32List ids = Uint32List(used.length);
    int next = 0;
    for (int id = 0; id < used.length; id++) {
      if (used[id] != 0) ids[id] = next++ << 16;
    }
    for (int i = 0; i < runs.length; i++) {
      runs[i] = ids[runs[i] >>> 16] | runs[i] & 65535;
    }
    return <String>[for (final (int id, String block) in _ids.keys.indexed) if (used[id] != 0) block];
  }
}
