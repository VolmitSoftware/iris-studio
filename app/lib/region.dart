import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'atlas.dart';
import 'block_cut.dart';
import 'block_joins.dart';
import 'counted.dart';
import 'materials.dart' show inlineStates;
import 'pixels.dart';
import 'preview.dart';
import 'region_mesh.dart';
import 'sight.dart';
import 'turn.dart';

part 'orbit.dart';
part 'orbit_lens.dart';
part 'orbit_paint.dart';
part 'orbit_cast.dart';
part 'paint_job.dart';
part 'region_materials.dart';
part 'sprites.dart';
part 'region_looks.dart';
part 'region_stream.dart';
part 'region_difference.dart';
part 'region_cut.dart';
part 'region_joins.dart';
part 'slice.dart';
part 'walk.dart';
part 'voxel_ray.dart';
part 'overhangs.dart';

/// One chunk-aligned area. Runs start at the inclusive floor of each material,
/// including air. A slice can therefore expose caves without re-running Iris.
class RegionVolume {
  final int x, z, floor, height, chunks;
  final List<String> palette;
  Uint32List _runs, _offsets;
  // Objects only allocate occupied columns. Index zero is the empty column.
  final Map<int, int>? _modelColumns;
  final Uint32List? _modelCells;
  final int? modelSpan;
  final int? _modelX, _modelZ;
  final SliceBox? _modelLimits;
  int get startX => _modelX ?? x * 16;
  int get startZ => _modelZ ?? z * 16;
  late final SliceBox limits = _modelLimits ?? (
    x: (startX, startX + width - 1),
    y: (floor, floor + height - 1),
    z: (startZ, startZ + width - 1),
  );
  SliceBox local(SliceBox box) => (
    x: box.x.shift(-startX), y: box.y.shift(-floor), z: box.z.shift(-startZ),
  );

  /// What each chunk shows while a region is put together.
  Uint8List? _stages;
  Uint8List? get stages => _stages;
  static Uint8List staged(ChunkStage stage) => Uint8List(RegionStream.chunks)..fillRange(0, RegionStream.chunks, stage.index);

  /// A fingerprint of each chunk in every [ChunkPrint] of the land that shows. Zero is unknown.
  Uint32List? _prints;
  Uint32List get prints => _prints ??= Uint32List(ChunkPrint.values.length * RegionStream.chunks);
  bool knows(ChunkPrint kind) => prints[kind.index * RegionStream.chunks] != 0;

  /// Notes the blocks of this picture, which is the [kind] of its land.
  void sign(ChunkPrint kind) {
    final List<int> names = <int>[for (final String block in palette) block.hashCode & 0x1fffffff];
    mark(kind, (int chunk) => <int>[
      for (int i = _offsets[chunk << 8]; i < _offsets[chunk + 1 << 8]; i++) names[_runs[i] >>> 16] + (_runs[i] & 65535),
    ]);
  }

  /// Notes what [parts] tells about each chunk.
  void mark(ChunkPrint kind, Iterable<int> Function(int chunk) parts) {
    for (int chunk = 0; chunk < RegionStream.chunks; chunk++) {
      prints[kind.index * RegionStream.chunks + chunk] =
          parts(chunk).fold(0, (int print, int part) => print * 31 + part & 0x1fffffff) | 1 << 29;
    }
  }

  /// Takes over what [sketch] knows about the same land.
  void learn(RegionVolume sketch) => RegionStream.note(sketch.prints, prints);

  /// How many chunks have no caves yet.
  late final int caveless = _stages?.where((int stage) => stage < ChunkStage.estimate.index).length ?? 0;

  /// Whether this is nothing but bare land in steps of four blocks.
  bool get outline => _stages?.every((int stage) => stage == ChunkStage.outline.index) ?? false;
  final List<int>? diagnosticColors;

  /// The tile data of an object, at the coordinates of its blocks.
  List<BlockTile> tiles = const <BlockTile>[];
  late final int width = modelSpan ?? chunks * 16;
  // A square can start halfway through a region file.
  int get regionX => ((x + chunks ~/ 2) / chunks).floor();
  int get regionZ => ((z + chunks ~/ 2) / chunks).floor();
  bool containsChunk(int chunkX, int chunkZ) =>
      chunkX >= x && chunkX < x + chunks && chunkZ >= z && chunkZ < z + chunks;
  late final _air = Uint8List.fromList([
    for (final id in palette) isAir(id) ? 1 : 0,
  ]);

  RegionVolume? _joined, _plain;
  // The entry of each connected block that was in the palette before.
  Uint16List? _roots;

  /// This land as a view draws it, where fences and the like reach out to what is next to them.
  RegionVolume get joined => joinedBy(JoinLists.iris);
  RegionVolume joinedBy(JoinLists lists) => _joined ??= _plain == null ? _join(lists) : this;

  /// The land that [joined] was made from.
  RegionVolume get plain => _plain ?? this;

  RegionVolume._(
    this.x,
    this.z,
    this.floor,
    this.height,
    this.chunks,
    this.palette,
    this._runs,
    this._offsets, [
    this._modelColumns,
    this.modelSpan,
    this.diagnosticColors,
    this._modelX, this._modelZ, this._modelLimits,
  ]) : _modelCells = _dense(_modelColumns, modelSpan);

  /// 32 by 32 chunks, rebuilt from the arrays of another thread.
  factory RegionVolume.arrays(int x, int z, int floor, int height, List<String> palette, Uint32List runs, Uint32List offsets,
      {Uint32List? cavityRuns, Uint32List? cavityOffsets, bool? openings, Uint8List? stages, Uint32List? prints}) {
    final RegionVolume out = RegionVolume._(x, z, floor, height, 32, palette, runs, offsets)
      .._stages = stages
      .._prints = prints;
    if (cavityRuns != null) out._cavities = out._gaps(cavityRuns, cavityOffsets!).._openings = openings;
    return out;
  }
  Uint32List get runs => _runs;
  Uint32List get offsets => _offsets;

  /// Reuse the generator's runs and chunk addressing. Only gaps between
  /// terrain layers count, so open sky and surface oceans stay invisible.
  RegionVolume get cavities => _cavities ??= _invert();
  RegionVolume? _cavities;
  late final RegionVolume caveFluids = _invert(fluidsOnly: true);
  RegionVolume _invert({bool fluidsOnly = false}) {
    final kinds = <int>[];
    for (final block in palette) {
      final name = block.split('[').first.split(':').last;
      kinds.add(isAir(block) ? 1 : switch (name) {
        _ when _waterKind(block) != 0 => 2,
        'lava' => 3,
        _ when name.endsWith('_leaves') || name.endsWith('_log') ||
            name.endsWith('_wood') || name.endsWith('_sapling') ||
            name.endsWith('_grass') || name.endsWith('_flower') ||
            const {'grass', 'vine', 'snow', 'fern', 'lily_pad', 'leaf_litter',
              'dandelion', 'poppy', 'moss_carpet', 'bamboo'}.contains(name) => -1,
        _ => 0,
      });
    }
    final offsets = Uint32List(_offsets.length);
    final runs = Uint32List(_runs.length);
    int length = 0;
    for (var i = 1; i < _offsets.length; i++) {
      final start = _offsets[i-1], end = _offsets[i];
      var roof = end-1;
      while (roof >= start && kinds[_runs[roof] >>> 16] != 0) { roof--; }
      var grounded = false;
      int previous = -1;
      for (var j = start; j < end; j++) {
        final entry = _runs[j], kind = kinds[entry >>> 16];
        if (kind == 0) grounded = true;
        final id = grounded && j < roof && kind > (fluidsOnly ? 1 : 0) ? kind : 0;
        if (id == previous) continue;
        runs[length++] = (entry & 65535) | (id << 16);
        previous = id;
      }
      offsets[i] = length;
    }
    return _gaps(Uint32List.sublistView(runs,0,length), offsets);
  }
  RegionVolume _gaps(Uint32List runs, Uint32List offsets) => RegionVolume._(x,z,floor,height,chunks,
      const ['air','opening','water','lava'], runs, offsets, _modelColumns,
      modelSpan, const [0,0x83ebcf,0x489bff,0xff6935], _modelX, _modelZ, _modelLimits);

  bool get hasOpenings => _openings ??= _runs.any((entry) => entry >>> 16 != 0);
  bool? _openings;

  /// Starting a section at the build ceiling would usually show empty sky.
  /// Choose the layer with the most visible cells using interval endpoints.
  late final int busiestLayer = () {
    final changes = Int32List(height+1);
    for(int i=1;i<_offsets.length;i++){
      var end=height;
      for(int k=_offsets[i]-1;k>=_offsets[i-1];k--){
        final entry=_runs[k],start=entry&65535;
        if(_air[entry>>>16]==0){
          changes[start]++;
          changes[end]--;
        }
        end=start;
      }
    }
    int count=0,peak=0,layer=height~/2;
    for(int i=0;i<height;i++){
      count+=changes[i];
      if(count>peak){peak=count;layer=i;}
    }
    return floor+layer;
  }();

  /// The runs of a cube in the order of Iris chunks.
  static (Uint32List, Uint32List) _cube(int size, int Function(int x, int y, int z) id) {
    if (size < 16 || size % 16 != 0) throw ArgumentError.value(size, 'size');
    final Uint32List offsets = Uint32List(size * size + 1);
    final List<int> runs = <int>[];
    int column = 0;
    for (int cx = 0; cx < size; cx += 16) {
      for (int cz = 0; cz < size; cz += 16) {
        for (int x = cx; x < cx + 16; x++) {
          for (int z = cz; z < cz + 16; z++) {
            offsets[column++] = runs.length;
            int last = -1;
            for (int y = 0; y < size; y++) {
              final int next = id(x, y, z);
              if (next != last) runs.add(next << 16 | y);
              last = next;
            }
          }
        }
      }
    }
    offsets.last = runs.length;
    return (Uint32List.fromList(runs), offsets);
  }

  /// An isolated, color-coded cubic field.
  factory RegionVolume.field(int size, int floor, int Function(int x, int y, int z) color) {
    final Map<int, int> ids = <int, int>{0: 0};
    final (Uint32List runs, Uint32List offsets) = _cube(size, (int x, int y, int z) => ids.putIfAbsent(color(x, y, z), () => ids.length));
    if (ids.length > 65536) throw const FormatException('Field palette overflow');
    return RegionVolume._(0, 0, floor, size, size ~/ 16,
        <String>['air', for (final int c in ids.keys.skip(1)) '#${c.toRadixString(16).padLeft(6, '0')}'],
        runs, offsets, null, size, ids.keys.toList());
  }

  /// A cube of blocks, each named by its place in [palette].
  factory RegionVolume.blocks(int size, int floor, List<String> palette, int Function(int x, int y, int z) id) {
    final (Uint32List runs, Uint32List offsets) = _cube(size, id);
    return RegionVolume._(0, 0, floor, size, size ~/ 16, List<String>.of(palette), runs, offsets, null, size);
  }

  /// Encode an object in the same vertical runs the region camera reads.
  /// Preserve signed Y coordinates and air gaps independently of file order.
  factory RegionVolume.model(Model model) {
    final size = model.size;
    final span = math.max(1, math.max(size.width, size.depth));
    final chunks = (span + 15) ~/ 16;
    final width = span;
    var minX = model.voxels.firstOrNull?.x ?? 0;
    var minZ = model.voxels.firstOrNull?.z ?? 0;
    var floor = model.voxels.firstOrNull?.y ?? 0;
    for (final v in model.voxels) {
      minX = math.min(minX, v.x);
      minZ = math.min(minZ, v.z);
      floor = math.min(floor, v.y);
    }
    final dx = (width - size.width) ~/ 2 - minX;
    final dz = (width - size.depth) ~/ 2 - minZ;
    final ids = <String, int>{'air': 0};
    final stacks = <int, Map<int, int>>{};
    for (final v in model.voxels) {
      final key = (v.x + dx) * width + v.z + dz;
      final id = ids.putIfAbsent(v.block, () => ids.length);
      (stacks[key] ??= {})[v.y - floor] = id;
    }
    if (size.height > 65536 || ids.length > 65536) {
      throw const FormatException('Object exceeds the layer or palette range.');
    }
    final columns = <int, int>{};
    final offsets = <int>[0];
    final runs = <int>[0];
    for (final entry in stacks.entries) {
      columns[entry.key] = offsets.length;
      offsets.add(runs.length);
      final levels = entry.value.keys.toList()..sort();
      var last = -1;
      if (levels.first != 0) runs.add(0);
      for (final y in levels) {
        final id = entry.value[y]!;
        if (last >= 0 && y != last + 1) runs.add(last + 1);
        if (last < 0 || y != last + 1 || runs.last >>> 16 != id) {
          runs.add(id << 16 | y);
        }
        last = y;
      }
      if (last + 1 < size.height) runs.add(last + 1);
    }
    offsets.add(runs.length);
    return RegionVolume._(0, 0, floor, math.max(1, size.height), chunks,
        ids.keys.toList(), Uint32List.fromList(runs), Uint32List.fromList(offsets),
        columns, span, null, -dx, -dz, (
          x: (minX, minX + math.max<int>(1,size.width) - 1),
          y: (floor, floor + math.max<int>(1,size.height) - 1),
          z: (minZ, minZ + math.max<int>(1,size.depth) - 1),
        ))..tiles = model.tiles;
  }

  factory RegionVolume.chunk(Chunk chunk) {
    final offsets=Uint32List(257),runs=<int>[];
    final ids={for(final (i,block) in chunk.palette.indexed) block:i};
    for(int i=0;i<256;i++){
      offsets[i]=runs.length;
      int last=-1;
      for(int y=0;y<chunk.height;y++){
        final id=ids[chunk.block(i,y)]!;
        if(id!=last) runs.add(id<<16|y);
        last=id;
      }
    }
    offsets.last=runs.length;
    return RegionVolume._(chunk.x,chunk.z,chunk.minY,chunk.height,1,chunk.palette,
      Uint32List.fromList(runs),offsets,null,16);
  }

  factory RegionVolume.read(Uint8List bytes) {
    const error = FormatException('Invalid region');
    if (bytes.length < 24) throw error;
    final data = ByteData.sublistView(bytes);
    final x = data.getInt32(4), z = data.getInt32(8);
    final floor = data.getInt32(12);
    final height = data.getUint16(16), chunks = data.getUint16(18);
    final count = data.getUint32(20);
    if (data.getUint32(0) != 0x49525331 ||
        height < 1 ||
        height > 4064 ||
        ![4, 8, 32].contains(chunks) ||
        x % math.min(chunks, 16) != 0 ||
        z % math.min(chunks, 16) != 0 ||
        count < 1 ||
        count > 65535) {
      throw error;
    }
    int pos = 24;
    final palette = <String>[];
    for (int i = 0; i < count; i++) {
      if (pos + 2 > bytes.length) throw error;
      final size = data.getUint16(pos);
      pos += 2;
      if (size == 0 || pos + size > bytes.length) throw error;
      palette.add(utf8.decode(Uint8List.sublistView(bytes, pos, pos + size)));
      pos += size;
    }
    if ((bytes.length - pos) % 4 != 0) throw error;
    final raw = Uint8List.sublistView(bytes, pos);
    final runs = Uint32List.sublistView(
      raw.offsetInBytes % 4 == 0 ? raw : Uint8List.fromList(raw),
    );
    final width = chunks * 16;
    final offsets = Uint32List(width * width + 1);
    int column = 0, last = -1;
    for (var i = 0; i < runs.length; i++) {
      final entry = runs[i], y = entry & 65535;
      if (y == 0) {
        if (column == offsets.length - 1) throw error;
        offsets[column++] = i;
      } else if (column == 0 || y <= last) {
        throw error;
      }
      if (y >= height || entry >>> 16 >= count) throw error;
      last = y;
    }
    if (column != offsets.length - 1) throw error;
    offsets[column] = runs.length;
    return RegionVolume._(x, z, floor, height, chunks, palette, runs, offsets);
  }

  // The same table without hashing, for objects that a small one can cover.
  static Uint32List? _dense(Map<int, int>? columns, int? span) {
    if (columns == null || span == null || span > 512) return null;
    final Uint32List cells = Uint32List(span * span);
    for (final MapEntry<int, int> entry in columns.entries) {
      cells[entry.key] = entry.value;
    }
    return cells;
  }

  int _column(int u, int v) {
    if (_modelCells case final Uint32List cells?) return cells[u * width + v];
    if (_modelColumns case final columns?) return columns[u * width + v] ?? 0;
    final chunk = (u >> 4) * chunks + (v >> 4);
    return (chunk << 8) + ((u & 15) << 4) + (v & 15);
  }

  /// The lowest and the highest block of a column from [low] to [high]. An empty one
  /// ends below its start.
  (int, int) _occupied(int column, int low, int high) {
    int first = high + 1, last = low - 1;
    for (int i = _offsets[column], stop = _offsets[column + 1]; i < stop; i++) {
      if (_air[_runs[i] >>> 16] != 0) continue;
      final int from = math.max(low, _runs[i] & 65535);
      final int to = math.min(high, (i + 1 < stop ? _runs[i + 1] & 65535 : height) - 1);
      if (to < from) continue;
      first = math.min(first, from);
      last = math.max(last, to);
    }
    return (first, last);
  }

  /// Whether the chunk of this column has yet to arrive.
  bool missing(int u, int v) => _stages?[(u >> 4) * chunks + (v >> 4)] == ChunkStage.none.index;

  /// Build the same chunk-major runs as the generator, without allocating a
  /// dense 512 × 512 × world-height buffer for the offline estimate.
  static Future<RegionVolume> estimate(
    int x, int z, int floor, int height, List<String> palette,
    void Function(int u, int v, void Function(int y, int material) emit) column,
    bool Function() active, {ChunkStage stage = ChunkStage.estimate}
  ) async {
    const width = 512;
    final offsets = Uint32List(width * width + 1);
    var runs = Uint32List(width * width * 5);
    int count = 0;
    void emit(int y, int material) {
      if (count == runs.length) {
        runs = Uint32List(count * 2)..setAll(0, runs);
      }
      runs[count++] = (material << 16) | y;
    }
    for (int i = 0; i < width * width; i++) {
      if (i % 16384 == 0) {
        await nextTurn();
        if (!active()) throw const FormatException('Estimate cancelled');
      }
      offsets[i] = count;
      column(((i >> 13) << 4) | ((i >> 4) & 15),
          ((i >> 4) & 496) | (i & 15), emit);
    }
    offsets.last = count;
    return RegionVolume._(x, z, floor, height, 32, palette,
        Uint32List.sublistView(runs, 0, count), offsets).._stages = staged(stage);
  }

  late final _Peaks _peaks = _Peaks(this);

  int _run(int column, int y) {
    int lo = _offsets[column], hi = _offsets[column + 1];
    while (hi - lo > 1) {
      final mid = (hi + lo) >> 1;
      if ((_runs[mid] & 65535) > y) {
        hi = mid;
      } else {
        lo = mid;
      }
    }
    return lo;
  }

  String block(int u, int v, int y) {
    RangeError.checkValidIndex(u, this, 'x', width);
    RangeError.checkValidIndex(v, this, 'z', width);
    RangeError.checkValueInInterval(y, floor, floor + height - 1);
    return palette[_runs[_run(_column(u, v), y - floor)] >>> 16];
  }

  /// One stateful renderer per visible area. The cursor for a column only
  /// crosses the runs between the previous and requested heights.
  RegionRenderer renderer(Atlas atlas) => RegionRenderer._(joined, atlas);
}

/// A part of the picture that a camera makes, in the units of its frame. Land that
/// a turn or an eye takes out of the frame lies outside of [0, width] and [0, height].
class RegionCrop {
  /// The most pixels a sharp picture has.
  static const int most = 6500000;
  final int left, top, width, height;

  /// Pixels for each unit. A power of two in what a view shows.
  final double scale;
  const RegionCrop(this.left, this.top, this.width, this.height, this.scale);
  int get right => left + width;
  int get bottom => top + height;
  int get pixelWidth => (width * scale).round();
  int get pixelHeight => (height * scale).round();
  int get pixels => pixelWidth * pixelHeight;

  /// This part in about [budget] pixels, never more than twice as many.
  RegionCrop within(int budget) {
    if (pixels <= budget) return this;
    final double fits = math.sqrt(budget / (width * height));
    if (fits >= 1) return RegionCrop(left, top, width, height, fits.floorToDouble());
    final int each = (1 / fits / math.sqrt2).ceil();
    return RegionCrop(left, top, _whole(width, each), _whole(height, each), 1 / each);
  }

  /// Pixels that show several units each have to fill their picture.
  static int _whole(int length, int each) => (length / each).ceil() * each;

  /// Whether a frame of [w] by [h] units has all of this part.
  bool framed(int w, int h) => left >= 0 && top >= 0 && right <= w && bottom <= h;

  bool contains(RegionCrop r) =>
      scale >= r.scale &&
      left <= r.left &&
      top <= r.top &&
      right >= r.right &&
      bottom >= r.bottom;

  /// The land that a view of [w] by [h] shows after it was zoomed and moved, as sharp as
  /// its screen. Null when nothing of it needs more than [least] pixels for a unit and the
  /// frame has all of it. The border of a [pad] keeps short pans on the same picture.
  static RegionCrop? visible(OrbitLens lens, double w, double h, double zoom, double dx, double dy, double ratio,
      {bool pad = true, double least = 1}) {
    if (w <= 0 || h <= 0) return null;
    final double fit = math.min(w / lens.width, h / lens.height), unit = fit * zoom;
    final double x = dx + (w - fit * lens.width) * zoom / 2, y = dy + (h - fit * lens.height) * zoom / 2;
    final (:int left, :int top, :int right, :int bottom) = lens.reach;
    RegionCrop? part(int mx, int my, double scale) {
      final int l = math.max((-x / unit).floor() - mx, left), r = math.min(((w - x) / unit).ceil() + mx, right);
      final int t = math.max((-y / unit).floor() - my, top), b = math.min(((h - y) / unit).ceil() + my, bottom);
      return r <= l || b <= t ? null : RegionCrop(l, t, r - l, b - t, scale);
    }

    final int mx = (w / unit * .14).ceil(), my = (h / unit * .14).ceil();
    // The same for every place, so that a pan never changes it.
    final double across = math.min(right - left, (w / unit).ceil() + 2 * mx + 1).toDouble();
    final double down = math.min(bottom - top, (h / unit).ceil() + 2 * my + 1).toDouble();
    double scale = 1;
    while (scale < 128 && scale < unit * ratio) {
      scale *= 2;
    }
    while (across * down * scale * scale > most) {
      scale /= 2;
    }
    final RegionCrop? seen = part(0, 0, scale);
    if (seen == null || scale <= least && seen.framed(lens.width, lens.height)) return null;
    return pad ? part(mx, my, scale) : seen;
  }
}

/// Keep the projected geometry and lighting stable between the overview and
/// a high-density patch. Oversized models retain their normal PNG overview.
class ModelScene {
  final _Sprites _sprites;
  final int turn;
  // Column, row, light and block of each face, back to front.
  late final Int32List _faces;
  final List<String> _blocks=<String>[];
  late final int width,height;
  ModelScene(Atlas atlas,Model object,this.turn):_sprites=_Sprites.of(atlas) {
    final Model model=object.joined;
    final frame=model.project(turn);
    width=frame.width;
    height=frame.height;
    if(model.voxels.isEmpty) {
      _faces=Int32List(0);
      return;
    }
    int minX=model.voxels.first.x,minZ=model.voxels.first.z,maxZ=minZ;
    for(final v in model.voxels) {
      minX=math.min(minX,v.x);
      minZ=math.min(minZ,v.z);
      maxZ=math.max(maxZ,v.z);
    }
    // Shadow rays look up to two rows north of a block.
    final int depth=maxZ-minZ+3;
    int column(int x,int z)=>(x-minX)*depth+z-minZ+2;
    // An object may be a few blocks far apart, so its columns stay sparse.
    final Map<int,int> peaks=<int,int>{};
    final Map<String,int> ids=<String,int>{};
    // Air keeps -1, so each block name is parsed once.
    int id(String block)=>ids.putIfAbsent(block,() {
      if(isAir(block)) return -1;
      _blocks.add(block);
      return _blocks.length-1;
    });
    for(final v in model.voxels) {
      if(id(v.block)<0) continue;
      final int key=column(v.x,v.z);
      if((peaks[key]??v.y)<=v.y) peaks[key]=v.y;
    }
    final Int32List faces=Int32List(frame.points.length*4);
    int count=0;
    for(final p in frame.points) {
      final v=p.voxel;
      final int block=ids[v.block]!;
      if(block<0) continue;
      // Sample the canopy in the light direction. Nearby elevated blocks
      // cast a stronger shadow than distant foliage.
      int shadow=0;
      for(int d=0;d<=5;d++) {
        final int? y=peaks[column(v.x-d,v.z-(d>>1))];
        if(y!=null && y>v.y+d) shadow+=d==0 ? 27 : 10;
      }
      faces[count++]=p.u-frame.left;
      faces[count++]=p.v-frame.top;
      faces[count++]=256-shadow;
      faces[count++]=block;
    }
    _faces=Int32List.sublistView(faces,0,count);
  }

  int overviewScale(int pixels) =>
      (pixels~/math.max(width,height)).clamp(0,16);

  Iterable<void> _paint(Pixels pixels,RegionCrop crop) sync* {
    final int scale=crop.scale.toInt(), edge=4*scale;
    final clock=Stopwatch()..start();
    final List<Uint32List?> tiles=List<Uint32List?>.filled(_blocks.length,null);
    // Above this size the sprite cache drops tiles, so do not hold them here.
    final bool keep=_blocks.length*edge*edge*4<32000000;
    final Int32List faces=_faces;
    int drawn=0;
    for(int i=0;i<faces.length;i+=4) {
      // Reading the clock for every face costs as much as a small sprite.
      if(drawn>=65536) {
        drawn=0;
        if(clock.elapsedMilliseconds>=8) {
          yield null;
          clock.reset();
        }
      }
      final int x=faces[i], y=faces[i+1], block=faces[i+3];
      if(x+2<=crop.left || x-2>=crop.right ||
          y+2<=crop.top || y-2>=crop.bottom) {
        continue;
      }
      drawn+=edge*edge;
      Uint32List? tile=tiles[block];
      if(tile==null) {
        tile=_sprites.tile(_blocks[block],turn,edge);
        if(keep) tiles[block]=tile;
      }
      pixels.blit(tile,edge,
        (x-2-crop.left)*scale,(y-2-crop.top)*scale,light:faces[i+2]);
    }
  }

  Pixels overview(int scale) {
    final pixels=Pixels(width*scale,height*scale);
    for(final _ in _paint(pixels,RegionCrop(0,0,width,height,scale.toDouble()))) {}
    return pixels;
  }

  Future<Pixels?> detail(RegionCrop crop,bool Function() current) async {
    if(!current()) return null;
    final result=Pixels(crop.pixelWidth,crop.pixelHeight);
    for(final _ in _paint(result,crop)) {
      await nextTurn();
      if(!current()) return null;
    }
    return result;
  }
}

class RegionRenderer {
  final RegionVolume area;
  final Atlas atlas;
  RegionPainter? _painter;
  int _views = 0;

  /// Whether a host paints for the views of this region on other threads.
  bool get shared => _painter != null;

  /// Other threads keep the volume from the first [hold] to the last [release].
  void hold() {
    if (_views++ == 0) _painter = PaintHost.current?.open(this);
  }

  void release() {
    if (--_views > 0) return;
    _painter?.close();
    _painter = null;
  }

  /// Whether a walk can start without working out every shape first.
  bool get solid => _known != null || _painter == null;

  /// Has another thread do that.
  Future<void> solidify() async => _known = await _painter!.ask(PaintBench._shapes);

  /// Paints in turns that leave room for input, or on other threads.
  Future<Pixels?> _paint(PaintJob job, LinePaint Function(Pixels frame) begin, bool Function() active, [PaintPace? pace]) =>
      _painter?.paint(job, active, pace: pace) ?? job._inTurns(begin, active);

  late final _Materials _materials = _Materials.of(atlas);
  // Six sides per material, resolved on first sight.
  late final List<Uint32List?> _faces = List<Uint32List?>.filled(area.palette.length * 6, null);
  List<VoxelShape?>? _known;
  List<VoxelShape?> get _shapes => _known ??= List<VoxelShape?>.generate(area.palette.length, (int i) =>
      area.diagnosticColors != null || area._air[i] != 0 ? null : _materials[area.palette[i]].shape);
  late final _Overhangs _overhangs = _Overhangs(area, _shapes);
  late final Uint32List _fluid = atlas.face('water', const <String, String>{}, 'up');
  late final _base = Uint32List(area.palette.length);
  late final _coverage=Uint16List(area.palette.length);
  late final _cursor = Uint32List.fromList(area._offsets);
  late final _visible = Uint32List(area.width * area.width);
  late final _levels = Int32List(area.width * area.width);

  RegionRenderer._(this.area, this.atlas);

  late final _Sprites _sprites = _Sprites.of(atlas);

  /// One past the highest block, and the row where a picture starts.
  late final int _summit = _extent();
  late final int _origin = _summit == area.height ? area.height + 2 : (_summit + 3) & ~1;
  int get surfaceY => area.floor + math.min(area.height-1, _origin-2);
  int _extent() {
    int peak = 0;
    for (int i = 1; i < area._offsets.length; i++) {
      final last = area._runs[area._offsets[i] - 1];
      if (area._air[last >>> 16] == 0) return area.height;
      peak = math.max(peak, last & 65535);
    }
    return peak;
  }

  int _color(int id) {
    if (_base[id] != 0) return _base[id];
    if (area.diagnosticColors case final colors?) {
      final rgb = colors[id];
      _coverage[id] = 256;
      return _base[id] = 0xff000000 | (rgb >> 16) | (rgb & 0xff00) | ((rgb & 255) << 16);
    }
    final _Material material = _materials[area.palette[id]];
    _coverage[id] = material.coverage;
    return _base[id] = material.color;
  }

  /// Takes what [PaintBench.colors] found.
  void learn(List<int> colors) {
    for (int i = 0; i < colors.length; i += 3) {
      _base[colors[i]] = colors[i + 1];
      _coverage[colors[i]] = colors[i + 2];
    }
  }

  /// The color on top of each column, in the cells of [_Peaks]. Zero is unknown.
  late final Uint32List _tops = Uint32List(area._peaks.cells.length);

  Uint32List _face(int id, int side) {
    final Uint32List data = _materials[area.palette[id]].face(side);
    return data.any((int v) => v != 0) ? data : (Uint32List(256)..fillRange(0, 256, _color(id)));
  }

  static int _shade(int c, int light) =>
      0xff000000 |
      ((((c & 0xff00ff) * light) >>> 8) & 0xff00ff) |
      ((((c & 0xff00) * light) >>> 8) & 0xff00);

  /// One pixel per block. Vertical sections keep positive Y at the top.
  Pixels section(String axis,int coordinate,{SliceBox? bounds}) {
    final box = area.local(bounds ?? area.limits);
    final width=area.width;
    final runs=area._runs, offsets=area._offsets, air=area._air;
    final result=Pixels(width,axis=='Y' ? width : area.height);
    if(axis=='Y'){
      final y=coordinate-area.floor;
      RangeError.checkValueInInterval(y,0,area.height-1);
      for(int z=box.z.$1;z<=box.z.$2;z++){
        for(int x=box.x.$1;x<=box.x.$2;x++){
          final id=runs[area._run(area._column(x,z),y)]>>>16;
          if(air[id]==0) result.rgba[z*width+x]=_color(id);
        }
      }
      return result;
    }
    final across=axis=='X';
    final at=coordinate-(across ? area.startX : area.startZ);
    RangeError.checkValueInInterval(at,0,width-1);
    final range=across ? box.z : box.x;
    for(int i=range.$1;i<=range.$2;i++){
      final column=across ? area._column(at,i) : area._column(i,at);
      var end=area.height;
      for(int k=offsets[column+1]-1;k>=offsets[column];k--){
        final entry=runs[k], start=entry&65535, id=entry>>>16;
        if(air[id]==0) {
          final color=_color(id);
          for(int y=math.max(start,box.y.$1);y<end && y<=box.y.$2;y++){
            result.rgba[(area.height-y-1)*width+i]=color;
          }
        }
        end=start;
      }
    }
    return result;
  }

  // In a distant view a flower occupies only a fraction of its cell.
  // Keep the underlying surface visible through the missing texels.
  int _surfaceColor(int index,int y) {
    final runs=area._runs;
    final id=runs[index]>>>16;
    final front=_color(id);
    final alpha=_coverage[id];
    if(alpha>=256 || y==0 || (runs[index]&65535)!=y || index==0) return front;
    final under=runs[index-1]>>>16;
    if(area._air[under]!=0) return front;
    return _shade(front,alpha)+(_shade(_color(under),256-alpha)&0xffffff);
  }

  int _lowest = 0;
  Pixels render({int? cut, int turn = 0, int stride = 1, SliceBox? bounds}) {
    final box = area.local((bounds ?? area.limits).withCut('Y',cut));
    _lowest = box.y.$1;
    if (stride != 1 && stride != 2) throw ArgumentError.value(stride);
    final n = area.width ~/ stride;
    final limit = box.y.$2;
    final runs = area._runs, starts = area._offsets, air = area._air;
    final heights = _levels, visible = _visible, cursor = _cursor;
    final end = area.width - 1;
    for (int x = 0; x < n; x++) {
      for (int z = 0; z < n; z++) {
        final u = x * stride, v = z * stride;
        final (bx,bz) = switch (turn & 3) {
          1 => (v, end - u),
          2 => (end - u, end - v),
          3 => (end - v, u),
          _ => (u, v),
        };
        if (!box.x.contains(bx) || !box.z.contains(bz)) {
          heights[x*n+z] = -1;
          continue;
        }
        final column = area._column(bx,bz);
        final bottom = starts[column], stop = starts[column + 1];
        int index = cursor[column];
        while (index > bottom && (runs[index] & 65535) > limit) {
          index--;
        }
        while (index + 1 < stop && (runs[index + 1] & 65535) <= limit) {
          index++;
        }
        cursor[column] = index;
        int y = limit;
        while (air[runs[index] >>> 16] == 1) {
          y = (runs[index] & 65535) - 1;
          if (index == bottom) break;
          index--;
        }
        final i = x * n + z;
        heights[i] = y < _lowest ? -1 : y;
        visible[i] = index;
      }
    }

    // A 2:1 projection. Keep the footprint fixed during slicing. Paint only
    // exposed walls, walking down to the next column or the region floor.
    final width = (2 * area.width + 4) ~/ stride;
    final result = Pixels(width, n + ((_origin + 4) ~/ stride));
    final pixels = result.rgba;
    final origin = _origin ~/ stride;
    for (int x = 0; x < n; x++) {
      for (int z = 0; z < n; z++) {
        final i = x * n + z;
        final y = heights[i];
        if (y < 0) continue;
        final row = origin + ((x + z) >> 1) - y ~/ stride;
        final offset = row * width + n + x - z + (stride == 1 ? 1 : 0);
        final a = z + 1 < n ? heights[i + 1] : -1;
        final b = x + 1 < n ? heights[i + n] : -1;
        final shadow =
            (x > 0 ? heights[i - n] - y : 0).clamp(0, 4) +
            (z > 0 ? heights[i - 1] - y : 0).clamp(0, 4);
        int index = visible[i];
        final color = y == _lowest ? _color(runs[index]>>>16) : _surfaceColor(index,y);
        final light = 254 - shadow * 12 - ((x * 13 ^ z * 37) & 7);
        pixels[offset] = pixels[offset + 1] = _shade(color, light);
        final depth = math.max(_lowest-1,math.min(a, b));
        for (
          int level = y, pos = offset + width;
          level > depth;
          level -= stride, pos += width
        ) {
          while ((runs[index] & 65535) > level) {
            index--;
          }
          final id = runs[index] >>> 16;
          if (air[id] != 0) {
            final inner = _through(x, z, level, n, stride);
            if (inner < 0) continue;
            final color = _color(inner);
            if (level > a) pixels[pos] = _shade(color, 175);
            if (level > b) pixels[pos + 1] = _shade(color, 156);
            continue;
          }
          final side = level==y ? color : _color(id);
          if (level > a) pixels[pos] = _shade(side, 196);
          if (level > b) pixels[pos + 1] = _shade(side, 152);
        }
      }
    }
    return result;
  }

  // A step along (-1, -1, -1) preserves both projection coordinates.
  // Trace only the gaps in exposed walls. A ray leaving the region without
  // hitting a block remains transparent, including under floating islands.
  int _through(int x, int z, int y, int n, int stride) {
    final runs = area._runs, air = area._air;
    int i = x * n + z;
    for (int d = math.min(x, z); d > 0; d--) {
      i -= n + 1;
      y -= stride;
      if (y < _lowest) break;
      if (_levels[i] < y) continue;
      int run = _visible[i];
      while ((runs[run] & 65535) > y) {
        run--;
      }
      final id = runs[run] >>> 16;
      if (air[id] == 0) return id;
    }
    return -1;
  }

  /// Refine the last full slice from its cached column cursors. Yield
  /// between strips so a change of level, template or camera can cancel it.
  Future<Pixels?> detail(
    Pixels base,
    int scale,
    int turn,
    bool Function() current, {
    RegionCrop? crop,
  }) async {
    final n = area.width;
    if (!const {2, 4, 8, 16, 32}.contains(scale)) {
      throw ArgumentError.value(scale);
    }
    final bounds = crop ?? RegionCrop(0, 0, base.width, base.height, scale.toDouble());
    final width = bounds.width * scale;
    final height = bounds.height * scale;
    if (bounds.left < 0 ||
        bounds.top < 0 ||
        width <= 0 ||
        height <= 0 ||
        bounds.right > base.width ||
        bounds.bottom > base.height ||
        bounds.scale != scale ||
        base.width != 2 * n + 4 ||
        base.height != n + _origin + 4 ||
        width * height > 18000000 ||
        !current()) {
      return null;
    }
    final result = Pixels(width, height);
    final runs = area._runs, air = area._air;
    final tiles = List<Uint32List?>.filled(area.palette.length, null);
    final open = Uint8List.fromList(air);
    // Waterlogged cells close a fluid boundary like water, but still have
    // geometry to paint. Only pure liquid can be skipped as an interior run.
    final water = Uint8List.fromList([
      for (final block in area.palette) _waterKind(block),
    ]);
    final terraces = <int, List<Uint32List>>{};
    final clock = Stopwatch()..start();
    // A close-up can use only a handful of a region's hundreds of states.
    // Resolve geometry lazily, including neighbours used for occlusion.
    void prepare(int id) {
      if (air[id] != 0 || tiles[id] != null) return;
      final name = area.palette[id];
      final tile = _sprites.tile(name, turn, scale * 2);
      tiles[id] = tile;
      // A cube occupies three quarters of its projected sprite. Cutout
      // foliage, slabs and fluids leave the block behind them visible.
      if (tile.where((p) => p >>> 24 == 255).length < 3 * scale * scale) {
        open[id] = 1;
      }
      final material = name.split('[').first.split(':').last;
      if (material == 'grass_block' && !name.contains('snowy=true')) {
        terraces[id] = _sprites.grassFaces(tile, scale);
      }
    }

    // Continue the grass texture down a single step onto grass. Check the
    // actual neighbour below flowers and leaves, even under a tree canopy.
    // A cliff, cut edge or bare dirt block retains its own texture.
    bool grassBelow(int i, int y) {
      if (y < _lowest || _levels[i] < y) return false;
      int run = _visible[i];
      while ((runs[run] & 65535) > y) {
        run--;
      }
      final id = runs[run] >>> 16;
      prepare(id);
      return terraces.containsKey(id);
    }

    // Sweep the actual solid spans in this column and its two camera-facing
    // neighbours. Jump past buried intervals, but keep every exposed layer
    // under canopies, bridges, plants and overhangs. Paint back to front.
    final layers = Uint32List(area.height);
    for (int x = 0; x < n; x++) {
      if (clock.elapsedMilliseconds >= 7) {
        await nextTurn();
        if (!current()) return null;
        clock.reset();
      }
      // Projected X is n + 1 + x - z. Only visit columns whose
      // two-unit sprite overlaps this window, including clipped edges.
      final firstZ = math.max(0, n + 2 + x - bounds.right);
      final endZ = math.min(n, n + 3 + x - bounds.left);
      for (int z = firstZ; z < endZ; z++) {
        final i = x * n + z;
        final row = (_origin - bounds.top) * scale + ((x + z - 1) * scale ~/ 2);
        final low = math.max(_lowest, (row - height) ~/ scale);
        int level = math.min(_levels[i], row ~/ scale + 2);
        if (level < low) continue;
        final south = z + 1 < n ? _levels[i + 1] : -1;
        final east = x + 1 < n ? _levels[i + n] : -1;
        int index = _visible[i], count = 0;
        int a = south < 0 ? 0 : _visible[i + 1];
        int b = east < 0 ? 0 : _visible[i + n];
        bool top = true;
        while (level >= low) {
          while ((runs[index] & 65535) > level) {
            index--;
          }
          final entry = runs[index], id = entry >>> 16;
          if (air[id] != 0) {
            top = true;
            level = (entry & 65535) - 1;
            continue;
          }
          prepare(id);
          if (!top && water[id] != 2 && level <= south && level <= east) {
            while ((runs[a] & 65535) > level) {
              a--;
            }
            while ((runs[b] & 65535) > level) {
              b--;
            }
            final l = runs[a], r = runs[b];
            final lId = l >>> 16, rId = r >>> 16;
            prepare(lId);
            prepare(rId);
            final fluid = water[id] != 0;
            if ((open[lId] == 0 || fluid && water[lId] != 0) &&
                (open[rId] == 0 || fluid && water[rId] != 0)) {
              level =
                  math.max(entry & 65535, math.max(l & 65535, r & 65535)) - 1;
              top = fluid && level < (entry & 65535);
              continue;
            }
          }
          layers[count++] = (id << 16) | level;
          top = open[id] != 0 && (water[id] == 0 ||
              level == (entry & 65535) && level > 0 &&
                  water[runs[index - 1] >>> 16] == 0);
          level--;
        }
        final left = (n + 1 + x - z - bounds.left) * scale;
        while (count > 0) {
          final layer = layers[--count];
          final id = layer >>> 16, y = layer & 65535;
          var sprite = tiles[id]!;
          if (terraces[id] case final faces?) {
            final leftGrass = z + 1 < n && grassBelow(i + 1, y - 1);
            final rightGrass = x + 1 < n && grassBelow(i + n, y - 1);
            sprite = faces[(leftGrass ? 1 : 0) | (rightGrass ? 2 : 0)];
          }
          result.blit(sprite, scale * 2, left, row - y * scale);
        }
      }
    }
    return result;
  }
}

int _waterKind(String block) {
  final id = block.split('[').first.split(':').last;
  if (id == 'water' || id == 'bubble_column') return 1;
  final state = block.contains('waterlogged=true') ? 'true' :
      block.contains('waterlogged=false') ? 'false' : null;
  return Atlas.containsWater(id, state) ? 2 : 0;
}

/// Small textured location previews use the same persistent sprite cache as
/// zoomed regions. The viewport follows the cut, with a fixed block scale.
class ChunkRenderer {
  final Chunk chunk;
  final _Sprites _sprites;
  ChunkRenderer(this.chunk, Atlas atlas) : _sprites = _Sprites.of(atlas);

  Pixels render({int? cut, int turn = 0, int scale = 16, SliceBox? bounds}) {
    final box = (bounds ?? chunk.limits).withCut('Y',cut);
    final levels = List.generate(256, (i) => chunk.surface(i, box.y.$2));
    final peak = levels.reduce(math.max);
    final base = math.max(0, levels.reduce(math.min) - 3);
    final span = math.max(16, peak - base);
    // Keep full atlas resolution for tall trees even at maximum zoom.
    final size = math.max(1, math.min(scale, 8192 ~/ (span + 20)));
    final frame = Pixels(34 * size, (span + 20) * size);
    final top = (span + peak - base) ~/ 2 + 1;
    for (int x = 0; x < 16; x++) {
      for (int z = 0; z < 16; z++) {
        final i = switch (turn & 3) {
          1 => z * 16 + 15 - x,
          2 => 255 - x * 16 - z,
          3 => (15 - z) * 16 + x,
          _ => x * 16 + z,
        };
        if (!box.x.contains(chunk.x*16+i~/16) || !box.z.contains(chunk.z*16+i%16)) continue;
        for (int y = math.max(base,box.y.$1-chunk.minY); y <= levels[i]; y++) {
          final block = chunk.block(i, y);
          if (isAir(block)) continue;
          frame.blit(
            _sprites.tile(block, turn, 2 * size),
            2 * size,
            (16 + x - z) * size,
            (top - y + base) * size + ((x + z) * size ~/ 2),
          );
        }
      }
    }
    return frame;
  }
}
