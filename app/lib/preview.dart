import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'atlas.dart';
import 'block_cut.dart';
import 'block_joins.dart';
import 'creation.dart';
import 'pixels.dart';

class Landscape {
  final Atlas atlas;
  Landscape(this.atlas);
  Object? _lastDraft;
  Pixels? _lastPreview;
  Pixels diagram(Creation draft) {
    final key = (
      draft.base,
      draft.low,
      draft.high,
      draft.trees,
      draft.seed,
      draft.scale,
      draft.surface,
      draft.surfaceState.toString(),
      draft.rock,
      draft.rockState.toString(),
      draft.rivers,
      draft.caves,
      draft.flowers,
      draft.fluid,
      draft.treeHeight,
      draft.trunk,
      draft.foliage,
      draft.landShare,
      draft.footprint,
      draft.skyTop,
    );
    if (key != _lastDraft) {
      _lastPreview = illustrateWorld(draft).render(atlas, pixels: 690);
      _lastDraft = key;
    }
    return _lastPreview!;
  }

  Pixels surface(Chunk chunk, {int? cut, int angle = 0}) {
    final levels = List.generate(256, (i) => chunk.surface(i, cut));
    // Keep a continuous cut base. Drawing only the top few blocks of each
    // column leaves holes beneath tree crowns, bridges and cliff edges.
    final base = math.max(0, levels.reduce(math.min) - 3);
    final top = levels.reduce(math.max);
    final model = Model();
    for (var column = 0; column < 256; column++) {
      final x = column ~/ 16, z = column % 16;
      for (var y = base; y <= levels[column]; y++) {
        final block = chunk.block(column, y);
        if (isAir(block)) continue;
        if (x > 0 &&
            x < 15 &&
            z > 0 &&
            z < 15 &&
            y < top &&
            [
              column - 1,
              column + 1,
              column - 16,
              column + 16,
            ].every((i) => y < levels[i] && !isAir(chunk.block(i, y))) &&
            !isAir(chunk.block(column, y + 1))) {
          continue;
        }
        model.voxels.add((x: x, y: y - base, z: z, block: block));
      }
    }
    return model.render(atlas, angle: angle);
  }
}

bool isAir(String id) => const {
  'air',
  'minecraft:air',
  'cave_air',
  'void_air',
  'minecraft:cave_air',
  'minecraft:void_air',
}.contains(id);

class Chunk {
  final int minY, height, x, z;
  final String dimension, seed;
  final List<String> palette;
  final ByteData data;
  final int start;
  Chunk._(
    this.dimension,
    this.seed,
    this.minY,
    this.height,
    this.x,
    this.z,
    this.palette,
    this.data,
    this.start,
  );

  factory Chunk.read(Uint8List dump) {
    if (dump.length < 36) throw const FormatException('Incomplete Iris dump');
    final data = ByteData.sublistView(dump);
    var pos = 0;
    int integer() {
      pos += 4;
      return data.getInt32(pos - 4);
    }

    String string() {
      final len = data.getUint16(pos);
      pos += 2 + len;
      return utf8.decode(dump.sublist(pos - len, pos));
    }

    if (ascii.decode(dump.sublist(0, 8)) != 'IRISDUMP') {
      throw const FormatException('Invalid Iris dump');
    }
    pos = 8;
    if (integer() != 1) {
      throw const FormatException('Unsupported Iris dump version');
    }
    final dimension = string();
    // Java writes a signed long. Dart's web target has no getInt64.
    final seed =
        (BigInt.from(data.getInt32(pos)) << 32) +
        BigInt.from(data.getUint32(pos + 4));
    pos += 8;
    final minY = integer(), height = integer();
    if (dump[pos++] != 1) throw const FormatException('No chunk generated');
    final x = integer(), z = integer();
    final count = integer();
    if (count <= 0 || count > 65535 || height < 1 || height > 4064) {
      throw const FormatException('Invalid volume');
    }
    final palette = List.generate(count, (_) => string());
    if (pos + height * 256 * (count > 256 ? 2 : 1) > dump.length) {
      throw const FormatException('Incomplete chunk');
    }
    for (int i = 0; i < height * 256; i++) {
      final index = count > 256
          ? data.getUint16(pos + 2 * i)
          : data.getUint8(pos + i);
      if (index >= count) {
        throw const FormatException('Invalid chunk palette index');
      }
    }
    return Chunk._(
      dimension,
      seed.toString(),
      minY,
      height,
      x,
      z,
      palette,
      data,
      pos,
    );
  }
  String block(int column, int y) {
    final index = column * height + y;
    return palette[palette.length > 256
        ? data.getUint16(start + 2 * index)
        : data.getUint8(start + index)];
  }

  int surface(int column, int? cut) {
    var y = cut == null ? height - 1 : (cut - minY).clamp(0, height - 1);
    while (y > 0 && isAir(block(column, y))) {
      y--;
    }
    return y;
  }
}

/// Orders [items] by a whole number. Equal ones keep their order.
List<T> ranked<T>(List<T> items, int Function(T item) rank) {
  if (items.isEmpty) return items;
  final Int32List ranks = Int32List(items.length);
  int low = rank(items.first), high = low;
  for (int i = 0; i < items.length; i++) {
    final int at = ranks[i] = rank(items[i]);
    if (at < low) low = at;
    if (at > high) high = at;
  }
  final Int32List next = Int32List(high - low + 2);
  for (final int at in ranks) {
    next[at - low + 1]++;
  }
  for (int i = 1; i < next.length; i++) {
    next[i] += next[i - 1];
  }
  final List<T> result = List<T>.filled(items.length, items.first);
  for (int i = 0; i < items.length; i++) {
    result[next[ranks[i] - low]++] = items[i];
  }
  return result;
}

typedef Voxel = ({int x, int y, int z, String block});
typedef ProjectedBlock = ({int u, int v, Voxel voxel});

class Model {
  final List<Voxel> voxels = [];
  final List<BlockTile> tiles = <BlockTile>[];

  /// The object file whose blocks these are, all of them.
  Uint8List? file;
  static List<Model> parse(Uint8List data) {
    final variants = <Model>[];
    for (final line in const LineSplitter().convert(utf8.decode(data))) {
      if (line == 'variant') {
        variants.add(Model());
        continue;
      }
      final p = line.split(' ');
      variants.last.voxels.add((
        x: int.parse(p[0]),
        y: int.parse(p[1]),
        z: int.parse(p[2]),
        block: p[3],
      ));
    }
    return variants;
  }

  /// Counted once, after the last voxel was added.
  late final Map<String, int> materials = () {
    final entries = <String, int>{};
    for (final voxel in voxels) {
      entries[voxel.block] = (entries[voxel.block] ?? 0) + 1;
    }
    return entries;
  }();

  ({int width, int height, int depth}) get size {
    if (voxels.isEmpty) return (width: 0, height: 0, depth: 0);
    final first = voxels.first;
    int left = first.x,
        right = first.x,
        low = first.y,
        high = first.y,
        near = first.z,
        far = first.z;
    for (final v in voxels) {
      left = math.min(left, v.x);
      right = math.max(right, v.x);
      low = math.min(low, v.y);
      high = math.max(high, v.y);
      near = math.min(near, v.z);
      far = math.max(far, v.z);
    }
    return (
      width: right - left + 1,
      height: high - low + 1,
      depth: far - near + 1,
    );
  }

  /// The first part of the model as [fraction] says, back to front.
  ({List<ProjectedBlock> points, int left, int top, int width, int height}) project(int angle,
      {double fraction = 1}) {
    final int count = (voxels.length * fraction).ceil();
    final Int32List us = Int32List(count), vs = Int32List(count), depths = Int32List(count);
    int left = 0, right = 0, top = 0, bottom = 0, index = 0;
    for (final Voxel voxel in voxels) {
      final int x = switch (angle % 4) { 1 => -voxel.z, 2 => -voxel.x, 3 => voxel.z, _ => voxel.x };
      final int z = switch (angle % 4) { 1 => voxel.x, 2 => -voxel.z, 3 => -voxel.x, _ => voxel.z };
      final int u = 2 * (x - z), v = x + z - 2 * voxel.y;
      if (index < count) {
        us[index] = u;
        vs[index] = v;
        depths[index] = x + z + voxel.y;
      }
      if (index++ == 0) {
        left = right = u;
        top = bottom = v;
      }
      left = math.min(left, u);
      right = math.max(right, u);
      top = math.min(top, v);
      bottom = math.max(bottom, v);
    }
    final List<int> order =
        ranked(List<int>.generate(count, (int i) => i, growable: false), (int i) => depths[i]);
    return (
      points: <ProjectedBlock>[for (final int i in order) (u: us[i], v: vs[i], voxel: voxels[i])],
      left: left - 3,
      top: top - 3,
      width: right - left + 6,
      height: bottom - top + 6,
    );
  }

  Pixels render(
    Atlas atlas, {
    int angle = 0,
    double fraction = 1,
    int pixels = 720,
    double maxScale = 7,
    String? highlight,
  }) {
    final frame=joined.project(angle,fraction:fraction);
    final scale=math.min(maxScale,pixels/math.max(frame.width,frame.height));
    // The first texel of a sprite is clear, so one alone would show nothing.
    final edge = math.max(2, (scale * 4.25).round());
    final Pixels canvas = Pixels((frame.width * scale).ceil(), (frame.height * scale).ceil());
    final Map<String, Pixels> tiles = <String, Pixels>{};
    final visible = frame.points;
    // A cold offline browser can have shape definitions but no block images.
    // With images, only substitute a material diagram if the entire model
    // would be empty. A partially textured model keeps its original
    // transparent faces.
    for (final p in visible) {
      tiles[p.voxel.block] ??= blockSprite(atlas, p.voxel.block, angle, fallback: atlas.bare).scaled(edge, edge);
    }
    if (tiles.values.every((Pixels tile) => tile.blank)) {
      tiles.updateAll(
        (String block, _) =>
            diagramBlock(atlasName(block)).scaled(edge, edge),
      );
    }
    if (highlight != null) {
      tiles.updateAll((String block, Pixels tile) {
        if (block == highlight) return tile;
        final Pixels faint = Pixels(tile.width, tile.height);
        for (int i = 0; i < tile.rgba.length; i++) {
          final int p = tile.rgba[i];
          faint.rgba[i] = p & 0xffffff | ((p >>> 24) * .12).toInt() << 24;
        }
        return faint;
      });
    }
    for (final p in visible) {
      canvas.draw(
        tiles[p.voxel.block]!,
        ((p.u - frame.left) * scale).round() - edge ~/ 2,
        ((p.v - frame.top) * scale).round() - edge ~/ 2,
      );
    }
    return canvas;
  }

  static Pixels blockSprite(
    Atlas atlas,
    String block,
    int angle, {
    bool fallback = false,
    int density = 1,
  }) {
    final id = atlasName(block);
    final state = <String, String>{};
    if (block.contains('[')) {
      for (final pair in block.split('[').last.replaceAll(']', '').split(',')) {
        state[pair.split('=').first] = pair.split('=').last;
      }
    }
    const cardinals = ['north', 'east', 'south', 'west'];
    String rotate(String name) => cardinals.contains(name)
        ? cardinals[(cardinals.indexOf(name) + angle) % 4]
        : name;
    final oriented = <String, String>{
      for (final e in state.entries)
        rotate(
          e.key,
        ): e.key == 'axis' && angle.isOdd && ['x', 'z'].contains(e.value)
            ? (e.value == 'x' ? 'z' : 'x')
            : rotate(e.value),
    };
    final sprite = atlas.render(
      atlas.knows(id) ? id : 'stone',
      oriented,
      density,
    );

    if (fallback && sprite.blank) return diagramBlock(id);
    return sprite;
  }

  static int materialColor(String id) {
    const palette = {
      0x7eaa60: ['moss', 'leaves', 'grass'],
      0xe2a8bf: ['cherry', 'pink'],
      0xb68cec: ['amethyst', 'purple'],
      0x57a99b: ['prismarine', 'warped', 'cyan'],
      0xff9c43: ['magma', 'lava', 'lantern'],
      0xa7554d: ['nether', 'crimson', 'red_'],
      0x5388cf: ['water', 'blue'],
      0xf0c83c: ['yellow'],
      0x86c440: ['lime_'],
      0x94d6eb: ['ice', 'glass', 'diamond'],
      0xe8e4d9: ['snow', 'quartz', 'bone'],
      0xe4cc91: ['sand', 'birch'],
      0x895c40: ['log', 'dirt', 'spruce'],
      0xc8945d: ['planks', 'oak', 'wood'],
      0x565365: ['basalt', 'deepslate', 'black', 'obsidian'],
    };
    final String name = id.split(':').last;
    return palette.keys.firstWhere(
      (key) => palette[key]!.any(name.contains),
      orElse: () => 0xa0a9b8,
    );
  }

  static final Map<int?, Pixels> _diagrams = <int?, Pixels>{};

  static Pixels diagramBlock(String id) {
    final bool empty = isAir(id) ||
        const <String>{'barrier', 'structure_void', 'light', 'moving_piston'}.contains(id);
    final int? color = empty ? null : materialColor(id);
    return _diagrams[color] ??= _diagram(color);
  }

  static Pixels _diagram(int? color) {
    const int edge = 32;
    final Pixels tile = Pixels(edge, edge);
    if (color == null) return tile;
    for (int y = 0; y < edge; y++) {
      for (int x = 0; x < edge; x++) {
        final double dx = (x + .5 - edge / 2).abs() / 2;
        if (y + .5 < dx || y + .5 > edge - dx) continue;
        final double shade = y + .5 < edge / 2 - dx ? 1 : x < edge / 2 ? .76 : .55;
        int lit(int shift) => ((color >> shift & 255) * shade).toInt();
        tile.rgba[y * edge + x] = Pixels.channels(lit(16), lit(8), lit(0));
      }
    }
    return tile;
  }
}

/// Representative cutaway for a foundation. Coordinates and relief are
/// compressed so that the full setting, including any roof, fits in one view.
Model illustrateWorld(Creation draft) {
  final result = Model();
  final kind = draft.base;
  final random = math.Random(draft.seed);
  final blocks = <(int, int, int), String>{};
  String state(String id, Map<String, String> props) => props.isEmpty
      ? id
      : '$id[${props.entries.map((e) => "${e.key}=${e.value}").join(",")}]';
  final rock = state(draft.rock, draft.rockState),
      surface = state(draft.surface, draft.surfaceState);
  void place(int x, int y, int z, String block) => blocks[(x, y, z)] = block;
  void tree(int x, int y, int z) {
    final height = (draft.treeHeight ~/ 3 + 2).clamp(3, 8);
    for (int n = 1; n < height; n++) {
      place(x, y + n, z, draft.trunk);
    }
    for (int u = -2; u <= 2; u++) {
      for (int v = -2; v <= 2; v++) {
        for (int j = -1; j <= 1; j++) {
          if (u * u + v * v + 3 * j * j > 5 || u == 0 && v == 0 && j < 0) {
            continue;
          }
          place(x + u, y + height + j, z + v, draft.foliage);
        }
      }
    }
  }

  final relief = ((draft.high - draft.low) / 9).clamp(0.0, 13.0);
  final flat = draft.high == draft.low;
  const w = 26, d = 20;
  final ground = List.generate(w, (x) => List.filled(d, 0));
  final sea = kind.hasCoast || draft.low < 0 ? 6 : 3;
  final scale = draft.scale.clamp(.27, 3.5);
  for (int x = 0; x < w; x++) {
    for (int z = 0; z < d; z++) {
      final ridge =
          (math.cos(x * .45 / scale + draft.seed) +
              math.sin((x + z) * .48 / scale) +
              math.cos(z * .66 / scale) +
              3) /
          6;
      final coast = kind.hasCoast
          ? ((draft.landShare ?? kind.chance) -
                    (.38 +
                        .2 * math.cos(x * .36) +
                        .3 * math.cos(z * .43) +
                        .22 * math.cos((x + z) * .38))) *
                6
          : 0;
      var h = (sea + coast + ridge * relief + (flat ? 1 : 0)).round().clamp(
        2,
        18,
      );
      if (draft.fluid == 'lava' &&
          (z - 12 - 3 * math.cos(x * .43)).abs() < 2.8) {
        h = sea - 2;
      }
      if (draft.rivers && (x - w * .5 - 3 * math.cos(z * .41)).abs() <= 1.6) {
        h = sea - 1;
      }
      ground[x][z] = h;
    }
  }
  void islands(int x, int z, List<(int, int, int)> centers) {
    for (final (i, j, r) in centers) {
      final mass = r * r - (x - i) * (x - i) - (z - j) * (z - j);
      if (mass <= r * r * (draft.footprint - .52)) continue;
      final top = 14 + ((draft.skyTop - (draft.end ? kind.skyHigh : 160)) / 14).round().clamp(draft.end ? -7 : 0, 9) + (i == 8 ? 4 : 0);
      final bottom = top - 1 - (mass / r).round().clamp(0, 7);
      for (int y = bottom; y <= top; y++) {
        place(x, y, z, y == top ? surface : y == top - 1 && !draft.end ? 'dirt' : rock);
      }
      if (draft.trees && x == i && z == j) tree(i, top, j);
    }
  }

  for (int x = 0; x < w; x++) {
    for (int z = 0; z < d; z++) {
      if (draft.end) {
        islands(x, z, const <(int, int, int)>[(8, 8, 7), (19, 12, 5), (5, 17, 2), (22, 3, 2)]);
        continue;
      }
      final h = ground[x][z];
      final edge = x == 0 || z == 0 || x == w - 1 || z == d - 1;
      final lower = edge
          ? 0
          : [
                  ground[x - 1][z],
                  ground[x + 1][z],
                  ground[x][z - 1],
                  ground[x][z + 1],
                ].reduce(math.min) -
                1;
      final hole =
          draft.caves &&
          (math.pow(x - w * .47, 2) / 13 + math.pow(z - d + 1, 2) / 20 < 1);
      for (int y = hole || edge ? 0 : math.min(lower, h); y <= h; y++) {
        if (hole && y > 0 && y < h - 1) continue;
        final id = y == h
            ? (h < sea && kind.hasCoast
                  ? draft.fluid == 'lava'
                        ? 'blackstone'
                        : 'sand'
                  : surface)
            : y > h - 3 && draft.surface == 'grass_block'
            ? 'dirt'
            : rock;
        place(x, y, z, id);
      }
      for (int y = h + 1; y <= sea; y++) {
        place(x, y, z, draft.fluid);
      }
      if (h >= sea && !edge) {
        if (draft.trees &&
            x % 7 == 3 &&
            z % 7 == 3 &&
            random.nextDouble() > .18) {
          tree(x, h, z);
        } else if ((draft.flowers || kind.decorations.isNotEmpty) &&
            random.nextDouble() < .08) {
          place(
            x,
            h + 1,
            z,
            draft.flowers
                ? 'poppy'
                : kind.decorations.first['palette'][0]['block'],
          );
        }
      }
      if (kind == Foundation.skylands) islands(x, z, const <(int, int, int)>[(8, 8, 6), (19, 13, 4)]);
      if (kind.roof && x + z < 24) {
        final ceiling = 22 - (ridgeHeight(x, z) * 4).round();
        for (int y = ceiling; y <= 24; y++) {
          place(x, y, z, y == ceiling ? 'dripstone_block' : rock);
        }
        if (x % 9 == 1 && z % 8 == 1) {
          for (int y = h; y <= ceiling; y++) {
            place(x, y, z, rock);
          }
        }
      }
    }
  }
  for (final e in blocks.entries) {
    final (x, y, z) = e.key;
    result.voxels.add((x: x, y: y, z: z, block: e.value));
  }
  return result;
}

double ridgeHeight(int x, int z) =>
    (2 + math.cos(x * .68) + math.sin(z * .5)) / 4;
