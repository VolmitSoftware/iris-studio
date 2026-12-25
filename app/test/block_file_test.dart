import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:iris_studio/block_file.dart';
import 'package:iris_studio/block_file_io.dart';
import 'package:iris_studio/iob.dart';
import 'package:iris_studio/iris_engine.dart' show IrisObjectFrameReader;
import 'package:iris_studio/iris_release.dart';
import 'package:iris_studio/preview.dart';
import 'package:iris_studio/region.dart';
import 'package:iris_studio/sketch_codec.dart';
import 'package:test/test.dart';

import 'nbt_reader.dart';

Uint8List _joined(Iterable<Uint8List> pieces) {
  final BytesBuilder all = BytesBuilder(copy: false);
  pieces.forEach(all.add);
  return all.takeBytes();
}

Uint8List _schematic(BlockCut cut) => _joined(blockFile(cut, BlockFormat.schematic));
Uint8List _object(BlockCut cut) => _joined(blockFile(cut, BlockFormat.object));

Model _model(Map<(int, int, int), String> blocks) => Model()
  ..voxels.addAll(<Voxel>[
    for (final MapEntry<(int, int, int), String> at in blocks.entries) (x: at.key.$1, y: at.key.$2, z: at.key.$3, block: at.value),
  ]);

/// An Iris region of [chunks] chunks a side whose blocks come from [block].
RegionVolume _region(int x, int z, int floor, int height, int chunks, List<String> palette, int Function(int x, int y, int z) block) {
  final BytesBuilder out = BytesBuilder();
  final ByteData head = ByteData(24)
    ..setUint32(0, 0x49525331)
    ..setInt32(4, x)
    ..setInt32(8, z)
    ..setInt32(12, floor)
    ..setUint16(16, height)
    ..setUint16(18, chunks)
    ..setUint32(20, palette.length);
  out.add(head.buffer.asUint8List());
  for (final String id in palette) {
    final Uint8List name = utf8.encode(id);
    out
      ..add(<int>[name.length >> 8, name.length & 255])
      ..add(name);
  }
  final List<int> runs = <int>[];
  for (int cx = 0; cx < chunks; cx++) {
    for (int cz = 0; cz < chunks; cz++) {
      for (int i = 0; i < 256; i++) {
        final int bx = (x + cx) * 16 + (i >> 4), bz = (z + cz) * 16 + (i & 15);
        int last = -1;
        for (int y = 0; y < height; y++) {
          final int id = block(bx, floor + y, bz);
          if (id != last) runs.add(id << 16 | y);
          last = id;
        }
      }
    }
  }
  out.add(Uint32List.fromList(runs).buffer.asUint8List());
  return RegionVolume.read(out.takeBytes());
}

SliceBox _box(int x0, int x1, int y0, int y1, int z0, int z1) => (x: (x0, x1), y: (y0, y1), z: (z0, z1));

/// An object file as Iris writes it, with [tiles] as finished records.
Uint8List _iob(int width, int height, int depth, List<Voxel> cells, List<(int, int, int, List<int>)> tiles) {
  final Uint8List blocks = encodeFixedObject(width, height, depth, cells);
  final BytesBuilder out = BytesBuilder()..add(Uint8List.sublistView(blocks, 0, blocks.length - 4));
  out.add((ByteData(4)..setInt32(0, tiles.length)).buffer.asUint8List());
  for (final (int x, int y, int z, List<int> data) in tiles) {
    out
      ..add((ByteData(6)
            ..setInt16(0, x)
            ..setInt16(2, y)
            ..setInt16(4, z))
          .buffer
          .asUint8List())
      ..add(data);
  }
  return out.takeBytes();
}

List<int> _utf(String text) {
  final Uint8List data = utf8.encode(text);
  return <int>[data.length >> 8, data.length & 255, ...data];
}

void main() {
  test('a schematic has the bytes that the format asks for', () {
    // Two columns: stone below air, and a slab on top of a gap.
    final BlockCut cut = RegionVolume.model(_model(<(int, int, int), String>{
      (0, 0, 0): 'minecraft:stone',
      (1, 1, 0): 'minecraft:oak_slab[type=top]',
    })).cut(_box(0, 1, 0, 1, 0, 0));
    List<int> name(int type, String text) => <int>[type, ..._utf(text)];
    List<int> number(int value) => (ByteData(4)..setInt32(0, value)).buffer.asUint8List();
    expect(_schematic(cut), <int>[
      ...name(10, 'Schematic'),
      ...name(3, 'Version'), 0, 0, 0, 2,
      ...name(3, 'DataVersion'), ...number(dataVersion),
      ...name(10, 'Metadata'),
      ...name(3, 'WEOffsetX'), 255, 255, 255, 255,
      ...name(3, 'WEOffsetY'), 0, 0, 0, 0,
      ...name(3, 'WEOffsetZ'), 0, 0, 0, 0,
      0,
      ...name(11, 'Offset'), 0, 0, 0, 3, 255, 255, 255, 255, 0, 0, 0, 0, 0, 0, 0, 0,
      ...name(2, 'Width'), 0, 2,
      ...name(2, 'Height'), 0, 2,
      ...name(2, 'Length'), 0, 1,
      ...name(3, 'PaletteMax'), 0, 0, 0, 3,
      ...name(10, 'Palette'),
      ...name(3, 'minecraft:air'), 0, 0, 0, 0,
      ...name(3, 'minecraft:stone'), 0, 0, 0, 1,
      ...name(3, 'minecraft:oak_slab[type=top]'), 0, 0, 0, 2,
      0,
      ...name(7, 'BlockData'), 0, 0, 0, 4, 1, 0, 0, 2,
      0,
    ]);
  });

  test('a schematic keeps every block state of an object at negative coordinates', () {
    final math.Random random = math.Random(7);
    final Map<(int, int, int), String> blocks = <(int, int, int), String>{
      for (int i = 0; i < 4000; i++)
        (random.nextInt(23) - 17, random.nextInt(19) - 30, random.nextInt(31) - 9): 'minecraft:block_${random.nextInt(300)}[facing=north,waterlogged=${random.nextBool()}]',
    };
    final RegionVolume volume = RegionVolume.model(_model(blocks));
    final SliceBox box = volume.limits;
    final ReadSchematic read = ReadSchematic(_schematic(volume.cut(box)));
    expect((read.width, read.height, read.length), (box.x.length, box.y.length, box.z.length));
    expect(read.states, blocks.values.toSet().length + 1);
    expect(read.states, greaterThan(300), reason: 'Two bytes have to occur.');
    int blocksRead = 0;
    for (int y = 0; y < read.height; y++) {
      for (int z = 0; z < read.length; z++) {
        for (int x = 0; x < read.width; x++) {
          final String block = blocks[(box.x.$1 + x, box.y.$1 + y, box.z.$1 + z)] ?? 'minecraft:air';
          expect(read.block(x, y, z), block);
          if (block != 'minecraft:air') blocksRead++;
        }
      }
    }
    expect(blocksRead, blocks.length);
  });

  test('the middle of the bottom is the paste point of an object', () {
    final Model model = _model(<(int, int, int), String>{
      for (int x = 10; x < 17; x++)
        for (int z = -4; z < 6; z++) (x, 40, z): 'minecraft:stone',
    });
    final ReadSchematic read = ReadSchematic(_schematic(RegionVolume.model(model).cut(_box(10, 16, 40, 40, -4, 5))));
    expect(read.offset, <int>[-3, 0, -5]);
    expect((read.number('WEOffsetX'), read.number('WEOffsetY'), read.number('WEOffsetZ')), (-3, 0, -5));
    expect(read.root['DataVersion'], dataVersion);
  });

  test('a cut of a region holds its box and knows its place in the world', () {
    const List<String> palette = <String>['minecraft:air', 'minecraft:stone', 'minecraft:oak_log[axis=x]', 'minecraft:cave_air', 'minecraft:water[level=0]'];
    int block(int x, int y, int z) => y > -20 + (x + z) % 9 ? 0 : (x * 7 + y * 3 + z * 5) % 11 == 0 ? 3 : (x ^ z) % 5 == 0 ? 2 : y < -40 ? 1 : 4;
    final RegionVolume region = _region(-8, -4, -64, 80, 4, palette, block);
    final SliceBox box = _box(-121, -90, -50, -13, -61, -3);
    final ReadSchematic read = ReadSchematic(_schematic(region.cut(box)));
    expect((read.width, read.height, read.length), (32, 38, 59));
    expect(read.offset, <int>[-121, -50, -61]);
    expect((read.number('WEOffsetX'), read.number('WEOffsetY'), read.number('WEOffsetZ')), (-16, 0, -29));
    int solid = 0;
    for (int y = box.y.$1; y <= box.y.$2; y++) {
      for (int z = box.z.$1; z <= box.z.$2; z++) {
        for (int x = box.x.$1; x <= box.x.$2; x++) {
          final int id = block(x, y, z);
          expect(read.block(x + 121, y + 50, z + 61), palette[id]);
          if (id != 0 && id != 3) solid++;
        }
      }
    }

    final FixedObject object = FixedObject.read(_object(region.cut(box)));
    expect((object.width, object.height, object.depth), (32, 38, 59));
    expect(object.model.voxels, hasLength(solid));
    for (final Voxel v in object.model.voxels) {
      expect(v.block, palette[block(v.x + 16 - 121, v.y + 19 - 50, v.z + 29 - 61)]);
    }
  });

  test('names without a namespace join their full names', () {
    final RegionVolume region = _region(0, 0, 0, 16, 4, const <String>['air', 'stone', 'minecraft:stone', 'minecraft:air'], (int x, int y, int z) => (x + y) % 4);
    final ReadSchematic read = ReadSchematic(_schematic(region.cut(_box(0, 3, 0, 0, 0, 0))));
    expect(read.states, 2);
    expect(<String>[for (int x = 0; x < 4; x++) read.block(x, 0, 0)], <String>['minecraft:air', 'minecraft:stone', 'minecraft:stone', 'minecraft:air']);
    expect(FixedObject.read(_object(region.cut(_box(0, 3, 0, 0, 0, 0)))).model.voxels.map((Voxel v) => v.block).toSet(), <String>{'minecraft:stone'});
  });

  test('an object file has the bytes that Studio writes for new objects', () {
    final List<Voxel> cells = <Voxel>[
      (x: -1, y: -1, z: 0, block: 'minecraft:stone'),
      (x: -1, y: 0, z: 0, block: 'minecraft:stone'),
      (x: 0, y: 0, z: 0, block: 'minecraft:oak_stairs[facing=east,half=top]'),
    ];
    final BlockCut cut = RegionVolume.model(Model()..voxels.addAll(cells)).cut(_box(-1, 0, -1, 0, 0, 0));
    expect(_object(cut), encodeFixedObject(2, 2, 1, cells));
  });

  group('tile data', () {
    const Voxel chest = (x: -1, y: 0, z: 0, block: 'minecraft:chest[facing=north,type=single,waterlogged=false]');
    const Voxel sign = (x: 0, y: 0, z: 0, block: 'minecraft:spruce_wall_sign[facing=south,waterlogged=false]');
    const Voxel banner = (x: 1, y: 0, z: 0, block: 'minecraft:red_banner[rotation=4]');
    const Voxel spawner = (x: -1, y: 1, z: 0, block: 'minecraft:spawner');
    const Voxel barrel = (x: 0, y: 1, z: 0, block: 'minecraft:barrel[facing=up,open=false]');
    const Voxel stone = (x: 1, y: 1, z: 0, block: 'minecraft:stone');
    final Uint8List file = _iob(4, 4, 1, const <Voxel>[chest, sign, banner, spawner, barrel, stone], <(int, int, int, List<int>)>[
      (-1, 0, 0, <int>[0, 3, ..._utf('minecraft:chest'), ..._utf('minecraft:chests/simple_dungeon'), 0, 0, 0, 0, 0, 0, 1, 2]),
      (0, 0, 0, <int>[0, 0, ..._utf('Gate'), ..._utf('north'), ..._utf(''), ..._utf(''), 14]),
      (1, 0, 0, <int>[0, 2, 14, 2, 0, ..._utf('minecraft:stripe_top'), 15, ..._utf('minecraft:cross')]),
      (-1, 1, 0, <int>[0, 1, ..._utf('minecraft:zombie')]),
      (0, 1, 0, <int>[..._utf('minecraft:barrel'), ..._utf('{"Items":[{"Slot":2,"id":"minecraft:bread","count":3}],"CustomName":"Bread"}')]),
      (1, 1, 0, <int>[..._utf('minecraft:barrel'), ..._utf('{"Items":[]}')]),
    ]);

    test('becomes block entities in a schematic', () {
      final RegionVolume volume = RegionVolume.model(FixedObject.read(file).model);
      final ReadSchematic read = ReadSchematic(_schematic(volume.cut(volume.limits)));
      final Map<String, Object> side = <String, Object>{
        'messages': <Object>['Gate', 'north', '', ''],
        'color': 'red',
        'has_glowing_text': const Tagged('byte', 0),
      };
      expect(read.tiles.map((Map<String, Object> tile) => (tile['Pos']! as Int32List).toList()), <List<int>>[
        <int>[0, 0, 0], <int>[1, 0, 0], <int>[2, 0, 0], <int>[0, 1, 0], <int>[1, 1, 0],
      ]);
      expect(<Map<String, Object>>[
        for (final Map<String, Object> tile in read.tiles) <String, Object>{...tile}..remove('Pos'),
      ], <Map<String, Object>>[
        <String, Object>{'Id': 'minecraft:chest', 'LootTable': 'minecraft:chests/simple_dungeon', 'LootTableSeed': const Tagged('long', 258)},
        <String, Object>{'Id': 'minecraft:sign', 'front_text': side, 'back_text': side},
        <String, Object>{'Id': 'minecraft:banner', 'patterns': <Object>[
          <String, Object>{'color': 'white', 'pattern': 'minecraft:stripe_top'},
          <String, Object>{'color': 'black', 'pattern': 'minecraft:cross'},
        ]},
        <String, Object>{'Id': 'minecraft:mob_spawner', 'SpawnData': <String, Object>{'entity': <String, Object>{'id': 'minecraft:zombie'}}},
        <String, Object>{'Id': 'minecraft:barrel', 'CustomName': 'Bread', 'Items': <Object>[
          <String, Object>{'Slot': const Tagged('byte', 2), 'count': 3, 'id': 'minecraft:bread'},
        ]},
      ]);
    });

    test('stays as it is in a cut of the object file', () {
      final RegionVolume volume = RegionVolume.model(FixedObject.read(file).model);
      final Uint8List cut = _object(volume.cut(_box(0, 1, 0, 1, 0, 0)));
      expect(cut, _iob(2, 2, 1, <Voxel>[
        (x: -1, y: -1, z: 0, block: sign.block),
        (x: -1, y: 0, z: 0, block: barrel.block),
        (x: 0, y: -1, z: 0, block: banner.block),
        (x: 0, y: 0, z: 0, block: stone.block),
      ], <(int, int, int, List<int>)>[
        (-1, -1, 0, <int>[0, 0, ..._utf('Gate'), ..._utf('north'), ..._utf(''), ..._utf(''), 14]),
        (0, -1, 0, <int>[0, 2, 14, 2, 0, ..._utf('minecraft:stripe_top'), 15, ..._utf('minecraft:cross')]),
        (-1, 0, 0, <int>[..._utf('minecraft:barrel'), ..._utf('{"Items":[{"Slot":2,"id":"minecraft:bread","count":3}],"CustomName":"Bread"}')]),
        (0, 0, 0, <int>[..._utf('minecraft:barrel'), ..._utf('{"Items":[]}')]),
      ]));
    });

    test('of old files without names is left out', () {
      final FixedObject old = FixedObject.read(_iob(3, 1, 1, const <Voxel>[(x: 0, y: 0, z: 0, block: 'minecraft:spawner'), (x: 1, y: 0, z: 0, block: 'minecraft:red_banner[rotation=4]')], <(int, int, int, List<int>)>[
        (0, 0, 0, <int>[0, 1, 0, 54]),
        (1, 0, 0, <int>[0, 2, 14, 1, 0, 7]),
      ]));
      expect(old.model.tiles, hasLength(2));
      final RegionVolume volume = RegionVolume.model(old.model);
      expect(ReadSchematic(_schematic(volume.cut(volume.limits))).tiles, isEmpty);
    });

    test('gets the types that Iris gives it', () {
      final List<dynamic> samples = jsonDecode(File('../build/iris/golden/tiles.json').readAsStringSync()) as List<dynamic>;
      expect(samples, isNotEmpty);
      for (final dynamic sample in samples) {
        final String block = sample['block'] as String;
        final RegionVolume volume = RegionVolume.model(FixedObject.read(_iob(1, 1, 1, <Voxel>[(x: 0, y: 0, z: 0, block: block)], <(int, int, int, List<int>)>[
          (0, 0, 0, <int>[..._utf(block), ..._utf(sample['properties'] as String)]),
        ])).model);
        final List<Map<String, Object>> tiles = ReadSchematic(_schematic(volume.cut(volume.limits))).tiles;
        final String? expected = sample['nbt'] as String?;
        if (expected == null) {
          expect(tiles, isEmpty, reason: '$sample');
          continue;
        }
        final Map<String, Object> iris = NbtReader.root(base64.decode(expected)).$2;
        expect(tiles.single..remove('Pos'), <String, Object>{...iris, 'Id': iris['id']!}..remove('id'), reason: '$sample');
      }
    });
  });

  test('a cut travels to a worker whole', () {
    final RegionVolume volume = RegionVolume.model(_model(<(int, int, int), String>{(3, 4, 5): 'minecraft:chest', (4, 6, 8): 'minecraft:stone'})
      ..tiles.add((x: 3, y: 4, z: 5, data: Uint8List.fromList(<int>[..._utf('minecraft:chest'), ..._utf('{"CustomName":"A"}')]))));
    final BlockCut cut = volume.cut(volume.limits);
    final (BlockCut read, BlockFormat format) = Parcel.blocks(cut, BlockFormat.schematic).toBlocks();
    expect(format, BlockFormat.schematic);
    expect(_schematic(read), _schematic(cut));
    expect(ReadSchematic(_schematic(read)).tiles, hasLength(1));
  });

  test('an object above the size that Iris reads is refused', () {
    final RegionVolume region = _region(0, 0, 0, 512, 8, const <String>['minecraft:air', 'minecraft:stone'], (int x, int y, int z) => 1);
    final SliceBox over = region.limits;
    expect(128 * 128 * 512 * 8, IrisObjectFrameReader.MAX_FILE_BYTES, reason: 'The names in the file make it larger than that.');
    expect(
      () => _object(region.cut(over)),
      throwsA(isA<FormatException>().having((FormatException error) => error.message, 'message',
          '8,388,608 blocks are too many for an Iris object, which holds up to 8,388,601. Cut it smaller.')),
    );
    final SliceBox fits = over.withRange('Y', (1, 511));
    final int size = blockFile(region.cut(fits), BlockFormat.object).fold<int>(0, (int size, Uint8List piece) => size + piece.length);
    expect(size, allOf(greaterThan(128 * 128 * 511 * 8), lessThanOrEqualTo(IrisObjectFrameReader.MAX_FILE_BYTES)));
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('an object without blocks is refused', () {
    final RegionVolume empty = _region(0, 0, 0, 16, 4, const <String>['minecraft:air'], (int x, int y, int z) => 0);
    expect(() => _object(empty.cut(empty.limits)), throwsFormatException);
    expect(ReadSchematic(_schematic(empty.cut(empty.limits))).states, 1);
  });

  test('a packed schematic is one gzip file', () {
    final BlockCut cut = RegionVolume.model(_model(<(int, int, int), String>{(0, 0, 0): 'minecraft:stone'})).cut(_box(0, 0, 0, 0, 0, 0));
    expect(gzip.decode(packBlocks(cut, BlockFormat.schematic)), _schematic(cut));
    expect(packBlocks(cut, BlockFormat.object), _object(cut));
  });

  test('a full region is written in small pieces', () {
    const int height = 384;
    final List<String> palette = <String>['minecraft:air', 'minecraft:stone', for (int i = 0; i < 200; i++) 'minecraft:block_$i'];
    final RegionVolume region = _region(-32, 0, -64, height, 32, palette, (int x, int y, int z) => y > 60 + (x * z) % 13 ? 0 : y % 16 == 0 ? 2 + (x + y + z) % 200 : 1);
    final int before = ProcessInfo.currentRss;
    int size = 0, largest = 0, most = 0, pieces = 0;
    for (final Uint8List piece in blockFile(region.cut(region.limits), BlockFormat.schematic)) {
      size += piece.length;
      largest = math.max(largest, piece.lengthInBytes);
      if (pieces++ % 64 == 0) most = math.max(most, ProcessInfo.currentRss - before);
    }
    expect(size, greaterThan(512 * 512 * height));
    expect(largest, lessThanOrEqualTo(1 << 16));
    expect(most, lessThan(300 << 20), reason: '${most >> 20} MiB');
  }, timeout: const Timeout(Duration(minutes: 5)));
}
