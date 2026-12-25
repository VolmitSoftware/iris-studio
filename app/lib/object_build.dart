import 'dart:math' as math;
import 'dart:typed_data';

import 'block_file.dart';
import 'block_upgrade.dart';
import 'nbt.dart';
import 'nbt_file.dart';
import 'object_file.dart';
import 'tile_entity.dart';
import 'tile_upgrade.dart';

/// The files that a build can come in, by their endings.
const List<String> buildFiles = <String>['iob', 'schem', 'nbt'];

/// A build as an object file.
class ObjectBuild {
  final Uint8List object;

  /// How many blocks each state has.
  final Map<String, int> states;

  /// What an object cannot hold, with how often the file has it.
  final Map<String, int> left;
  const ObjectBuild(this.object, this.states, this.left);
}

/// Reads the build in [bytes], a file that ends in one of [buildFiles]. Its box becomes the
/// box of the object: the lowest row of the build is the ground row and the origin is in the
/// middle, as `/iris object save` does it. An object file stays as it is. Without [air] the
/// places that hold plain air stay empty, as they do there. A block of [renamed] gets its new name.
ObjectBuild readBuild(String name, Uint8List bytes, {required bool air, Map<String, String> renamed = const <String, String>{}}) {
  final String ending = name.substring(name.lastIndexOf('.') + 1).toLowerCase();
  if (ending == 'iob') {
    final ObjectFile file = ObjectFile.read(bytes);
    return ObjectBuild(bytes, _count(file), const <String, int>{});
  }
  if (!buildFiles.contains(ending)) throw FormatException('Studio imports ${buildFiles.map((String ending) => '.$ending').join(', ')}.');
  final (_, Map<String, Nbt> root) = readNbt(bytes);
  final _Blocks blocks = root.containsKey('size') ? _structure(root, air) : _schematic(root, air);
  final ObjectFile file = blocks.file(renamed);
  return ObjectBuild(file.write(), _count(file), blocks.left);
}

/// [state] under the name that its block has in [renamed].
String currentState(String state, Map<String, String> renamed) {
  final String block = state.split('[').first;
  return switch (renamed[block]) {
    final String name => '$name${state.substring(block.length)}',
    null => state,
  };
}

Map<String, int> _count(ObjectFile file) {
  final List<int> counts = List<int>.filled(file.palette.length, 0);
  for (int i = 3; i < file.cells.length; i += 4) {
    counts[file.cells[i]]++;
  }
  return <String, int>{
    for (final (int id, String state) in file.palette.indexed)
      if (counts[id] > 0) state: counts[id],
  };
}

const FormatException _unfinished = FormatException('The file is not a schematic or a structure.');

T _field<T extends Object>(Map<String, Nbt> from, String name) => switch (from[name]?.value) {
  final T value => value,
  _ => throw _unfinished,
};

/// What becomes the object. Coordinates count from the lowest corner.
class _Blocks {
  final int width, height, length;

  /// The version of the data in the file, if it says one.
  final int? version;
  final bool air;
  final Map<String, int> _palette = <String, int>{};
  final Int16List _cells;
  int _end = 0;
  final List<BlockTile> _tiles = <BlockTile>[];
  final Map<String, int> left = <String, int>{};

  /// Has room for [most] blocks.
  _Blocks(this.width, this.height, this.length, int most, {required this.air, required Map<String, Nbt> file}) : _cells = Int16List(most * 4),
      version = switch (file['DataVersion']?.value) { final int version => version, _ => null } {
    if (width < 1 || height < 1 || length < 1 || math.max(width, math.max(height, length)) > 65535) {
      throw const FormatException('The build has no size that an Iris object can have.');
    }
  }

  void leave(String what, [int count = 1]) => left[what] = (left[what] ?? 0) + count;

  /// The place of [state] in the palette, or -1 for a block that no object holds.
  int state(String state) {
    final String block = currentBlock(fullBlock(state), version);
    return switch (block.split('[').first) {
      // The mark for a place without a block.
      'minecraft:structure_void' => -1,
      'minecraft:air' when !air => -1,
      _ => _palette.putIfAbsent(block, () => _palette.length),
    };
  }

  /// Iris drops these when it reads an object.
  static bool isTool(String state) =>
      const <String>{'minecraft:jigsaw', 'minecraft:structure_block', 'minecraft:moving_piston'}.contains(fullBlock(state).split('[').first);

  void add(int x, int y, int z, int state) {
    if (x < 0 || x >= width || y < 0 || y >= height || z < 0 || z >= length) throw _unfinished;
    _cells
      ..[_end++] = x - width ~/ 2
      ..[_end++] = y - height ~/ 2
      ..[_end++] = z - length ~/ 2
      ..[_end++] = state;
  }

  void tile(int x, int y, int z, String state, Map<String, Nbt> fields) {
    final Uint8List? data;
    try {
      data = tileData(fullBlock(state), currentTile(fields, version ?? 0));
    } on FormatException {
      return leave('block entity');
    }
    if (data != null) _tiles.add((x: x - width ~/ 2, y: y - height ~/ 2, z: z - length ~/ 2, data: data));
  }

  ObjectFile file(Map<String, String> renamed) {
    if (_end == 0) throw const FormatException('The file has no blocks.');
    final List<String> states = <String>[for (final String state in _palette.keys) currentState(state, renamed)];
    return ObjectFile(width, height, length, states, Int16List.sublistView(_cells, 0, _end), _tiles);
  }
}

/// What a jigsaw becomes once its structure stands.
String _final(Map<String, Nbt>? jigsaw) => switch (jigsaw?['final_state']?.value) {
  final String state => state,
  _ => 'minecraft:air',
};

/// The Sponge format in all its versions.
_Blocks _schematic(Map<String, Nbt> root, bool air) {
  final Map<String, Nbt> file = switch (root['Schematic']?.value) {
    final Map<String, Nbt> nested => nested,
    _ => root,
  };
  if (file['Version'] == null) {
    if (file.containsKey('Materials')) throw const FormatException('This schematic is from before Minecraft 1.13. Save it again as .schem.');
    throw _unfinished;
  }
  final int version = _field<int>(file, 'Version');
  if (version < 1 || version > 3) throw FormatException('Studio does not know version $version of this format.');
  final Map<String, Nbt> blocks = version < 3 ? file : _field<Map<String, Nbt>>(file, 'Blocks');
  final Map<String, Nbt> palette = _field<Map<String, Nbt>>(blocks, 'Palette');
  final Uint8List data = _field<Uint8List>(blocks, version < 3 ? 'BlockData' : 'Data');
  int side(String name) => _field<int>(file, name) & 65535;
  final int width = side('Width'), height = side('Height'), length = side('Length');
  // Each block takes a byte or more.
  if (width * height * length > data.length) throw _unfinished;
  final _Blocks out = _Blocks(width, height, length, width * height * length, air: air, file: file);
  final Map<int, String> names = <int, String>{for (final String state in palette.keys) _field<int>(palette, state): state};
  final Map<(int, int, int), Map<String, Nbt>> tiles = <(int, int, int), Map<String, Nbt>>{};
  for (final Nbt entry in tagsOf(blocks[version == 1 ? 'TileEntities' : 'BlockEntities'])) {
    final Map<String, Nbt> fields = fieldsOf(entry);
    final List<int> at = placeOf(fields['Pos']);
    tiles[(at[0], at[1], at[2])] = version < 3
        ? (<String, Nbt>{...fields}..remove('Pos')..remove('Id'))
        : fields['Data'] == null ? const <String, Nbt>{} : fieldsOf(fields['Data']!);
  }
  final Map<int, int> places = <int, int>{};
  int at = 0;
  for (int y = 0; y < height; y++) {
    for (int z = 0; z < length; z++) {
      for (int x = 0; x < width; x++) {
        int id = 0;
        for (int shift = 0; ; shift += 7) {
          if (at == data.length || shift > 28) throw _unfinished;
          final int byte = data[at++];
          id |= (byte & 127) << shift;
          if (byte < 128) break;
        }
        int? place = places[id];
        if (place == null) {
          final String name = names[id] ?? (throw _unfinished);
          places[id] = place = _Blocks.isTool(name) ? -2 : out.state(name);
        }
        final Map<String, Nbt>? fields = tiles.isEmpty ? null : tiles[(x, y, z)];
        if (place == -2) {
          place = _tool(out, names[id]!, fields);
        } else if (fields != null) {
          out.tile(x, y, z, names[id]!, fields);
        }
        if (place >= 0) out.add(x, y, z, place);
      }
    }
  }
  _entities(out, file['Entities']);
  return out;
}

/// The place of what stands for a block that only helps with building.
int _tool(_Blocks out, String name, Map<String, Nbt>? fields) {
  if (fullBlock(name).startsWith('minecraft:jigsaw')) return out.state(_final(fields));
  out.leave(fullBlock(name).split('[').first);
  return -1;
}

void _entities(_Blocks out, Nbt? entities) {
  final int count = tagsOf(entities).length;
  if (count > 0) out.leave('entity', count);
}

/// A structure file of the game.
_Blocks _structure(Map<String, Nbt> root, bool air) {
  final List<int> size = placeOf(root['size']);
  final List<Nbt> blocks = tagsOf(root['blocks']);
  // Some structures come in several materials. Studio takes the first one.
  final List<Nbt> palette = switch (tagsOf(root['palettes'])) {
    <Nbt>[final Nbt first, ...] => tagsOf(first),
    _ => tagsOf(root['palette']),
  };
  final List<String> names = <String>[for (final Nbt state in palette) blockOf(fieldsOf(state))];
  final _Blocks out = _Blocks(size[0], size[1], size[2], blocks.length, air: air, file: root);
  for (final Nbt entry in blocks) {
    final Map<String, Nbt> block = fieldsOf(entry);
    final List<int> at = placeOf(block['pos']);
    final int state = _field<int>(block, 'state');
    if (state < 0 || state >= names.length) throw _unfinished;
    final String name = names[state];
    final Map<String, Nbt>? fields = block['nbt'] == null ? null : fieldsOf(block['nbt']!);
    final int place;
    if (_Blocks.isTool(name)) {
      place = _tool(out, name, fields);
    } else {
      place = out.state(name);
      if (fields != null && place >= 0) out.tile(at[0], at[1], at[2], name, fields);
    }
    if (place >= 0) out.add(at[0], at[1], at[2], place);
  }
  _entities(out, root['entities']);
  return out;
}

/// Minecraft 26.3 renamed both fields.
String blockOf(Map<String, Nbt> state) {
  final bool renamed = state.containsKey('id');
  final String name = fullBlock(_field<String>(state, renamed ? 'id' : 'Name'));
  final Nbt? properties = state[renamed ? 'properties' : 'Properties'];
  if (properties == null) return name;
  final Map<String, Nbt> values = fieldsOf(properties);
  return values.isEmpty
      ? name
      : '$name[${<String>[for (final String key in values.keys.toList()..sort()) '$key=${values[key]!.value}'].join(',')}]';
}

List<Nbt> tagsOf(Nbt? tag) => switch (tag?.value) {
  null => const <Nbt>[],
  final List<Nbt> entries => entries,
  _ => throw _unfinished,
};

/// Three numbers, which the game writes as a list and WorldEdit as an array.
List<int> placeOf(Nbt? tag) => switch (tag?.value) {
  <int>[final int x, final int y, final int z] => <int>[x, y, z],
  <Nbt>[Nbt(value: final int x), Nbt(value: final int y), Nbt(value: final int z)] => <int>[x, y, z],
  _ => throw _unfinished,
};

Map<String, Nbt> fieldsOf(Nbt tag) => switch (tag.value) {
  final Map<String, Nbt> fields => fields,
  _ => throw _unfinished,
};

/// Everything in the object [file] as runs of blocks, for a schematic. Its box has the size
/// that the file gives itself.
BlockCut objectCut(ObjectFile file) {
  final Int16List cells = file.cells;
  (int, int) side(int axis, int size) {
    int low = -(size ~/ 2), high = low + size - 1;
    if (cells.isNotEmpty) {
      int from = cells[axis], to = from;
      for (int i = axis; i < cells.length; i += 4) {
        from = math.min(from, cells[i]);
        to = math.max(to, cells[i]);
      }
      // Some files have blocks one step outside of their box.
      if (from < low) {
        low = from;
        high = low + size - 1;
      } else if (to > high) {
        low = math.min(from, to - size + 1);
      }
      high = math.max(low + size - 1, to);
    }
    return (low, high - low + 1);
  }

  final (int left, int width) = side(0, file.width);
  final (int low, int height) = side(1, file.height);
  final (int near, int length) = side(2, file.depth);
  if (math.max(width, math.max(height, length)) > 65535) throw const FormatException('The object is too large for a schematic.');
  // By column, then from the bottom to the top.
  final List<int> order = List<int>.generate(file.length, (int i) => i * 4, growable: false);
  int rank(int cell) => ((cells[cell + 2] - near) * width + cells[cell] - left) * 65536 + cells[cell + 1] - low;
  order.sort((int a, int b) => rank(a).compareTo(rank(b)));
  final List<int> runs = <int>[];
  final Uint32List offsets = Uint32List(width * length + 1);
  int next = 0;
  for (int column = 0; column < width * length; column++) {
    offsets[column] = runs.length;
    int y = 0, last = -1;
    void run(int id, int from) {
      if (id != last) runs.add(id << 16 | from);
      last = id;
    }

    while (next < order.length && rank(order[next]) ~/ 65536 == column) {
      final int cell = order[next++], at = cells[cell + 1] - low;
      if (at < y) continue;
      if (at > y) run(0, y);
      run(cells[cell + 3] + 1, at);
      y = at + 1;
    }
    if (y < height) run(0, y);
  }
  offsets[width * length] = runs.length;
  return BlockCut(
    width: width, height: height, length: length,
    x: -(width ~/ 2), y: 0, z: -(length ~/ 2),
    palette: <String>['minecraft:air', ...file.palette],
    runs: Uint32List.fromList(runs),
    offsets: offsets,
    tiles: <BlockTile>[
      for (final BlockTile tile in file.tiles) (x: tile.x - left, y: tile.y - low, z: tile.z - near, data: tile.data),
    ],
  );
}
