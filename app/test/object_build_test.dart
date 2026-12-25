import 'dart:convert';
import 'dart:io' show gzip;
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:iris_studio/block_file.dart';
import 'package:iris_studio/iob.dart';
import 'package:iris_studio/nbt.dart';
import 'package:iris_studio/nbt_file.dart';
import 'package:iris_studio/object_build.dart';
import 'package:iris_studio/object_file.dart';
import 'package:iris_studio/preview.dart';
import 'package:iris_studio/snbt.dart';
import 'package:iris_studio/tile_entity.dart';
import 'package:test/test.dart';

Uint8List _file(String name, Map<String, Nbt> fields) =>
    Uint8List.fromList(gzip.encode((NbtWriter()..add(name, Nbt.compound(fields))).take()));

Uint8List _varints(List<int> numbers) => Uint8List.fromList(<int>[
  for (int number in numbers) ...<int>[
    for (; number > 127; number >>>= 7) number & 127 | 128,
    number,
  ],
]);

Nbt _numbers(List<int> numbers) => Nbt.list(<Nbt>[for (final int number in numbers) Nbt.int32(number)]);
Nbt _palette(List<String> states) => Nbt.compound(<String, Nbt>{for (final (int id, String state) in states.indexed) state: Nbt.int32(id)});

/// The blocks of [object] from its lowest corner.
Map<(int, int, int), String> _blocks(Uint8List object) {
  final ObjectFile file = ObjectFile.read(object);
  return <(int, int, int), String>{
    for (int i = 0; i < file.cells.length; i += 4)
      (file.cells[i] + file.width ~/ 2, file.cells[i + 1] + file.height ~/ 2, file.cells[i + 2] + file.depth ~/ 2): file.palette[file.cells[i + 3]],
  };
}

/// What each tile record of [object] says, by its place from the lowest corner.
Map<(int, int, int), String> _tiles(Uint8List object) {
  final ObjectFile file = ObjectFile.read(object);
  final Map<(int, int, int), String> blocks = _blocks(object);
  return <(int, int, int), String>{
    for (final BlockTile tile in file.tiles)
      if ((tile.x + file.width ~/ 2, tile.y + file.height ~/ 2, tile.z + file.depth ~/ 2) case final (int, int, int) at)
        at: switch (tileEntity(blocks[at]!, tile.data)) {
          (final String id, final Map<String, Nbt> fields) => '$id ${snbt(Nbt.compound(fields))}',
          _ => 'nothing',
        },
  };
}

Uint8List _exported(Uint8List object) {
  final BytesBuilder out = BytesBuilder();
  blockFile(objectCut(ObjectFile.read(object)), BlockFormat.schematic).forEach(out.add);
  return Uint8List.fromList(gzip.encode(out.takeBytes()));
}

const String _slab = 'minecraft:oak_slab[type=bottom,waterlogged=true]';
const String _chest = 'minecraft:chest[facing=north,type=single,waterlogged=false]';
final Map<String, Nbt> _content = <String, Nbt>{
  'Items': Nbt.list(<Nbt>[
    Nbt.compound(<String, Nbt>{'Slot': const Nbt.byte(2), 'id': const Nbt.text('minecraft:bread'), 'count': const Nbt.int32(3)}),
  ]),
};
const String _contentText = 'minecraft:chest {Items:[{Slot:2b,id:"minecraft:bread",count:3}]}';

/// Two wide, three high and four long, in the order y, z, x.
const List<String> _states = <String>['minecraft:air', 'minecraft:stone', _slab, _chest, 'minecraft:cave_air', 'minecraft:fern'];
const List<int> _cells = <int>[
  1, 1, 1, 1, 1, 1, 1, 1, //
  2, 0, 3, 0, 0, 0, 0, 5, //
  0, 0, 0, 0, 4, 0, 0, 0, //
];

Map<String, Nbt> _sponge(int version, {bool tiles = true}) {
  final Map<String, Nbt> chest = <String, Nbt>{'Pos': const Nbt.ints(<int>[0, 1, 1]), 'Id': const Nbt.text('minecraft:chest')};
  final Nbt data = Nbt.bytes(_varints(_cells));
  return <String, Nbt>{
    'Version': Nbt.int32(version),
    if (version > 1) 'DataVersion': const Nbt.int32(3700),
    'Metadata': const Nbt.compound(<String, Nbt>{'WEOffsetX': Nbt.int32(5), 'WEOffsetY': Nbt.int32(-7), 'WEOffsetZ': Nbt.int32(9)}),
    'Offset': const Nbt.ints(<int>[100, 64, -20]),
    'Width': const Nbt.short(2),
    'Height': const Nbt.short(3),
    'Length': const Nbt.short(4),
    if (version < 3) ...<String, Nbt>{
      'PaletteMax': Nbt.int32(_states.length),
      'Palette': _palette(_states),
      'BlockData': data,
      if (tiles) version == 1 ? 'TileEntities' : 'BlockEntities': Nbt.list(<Nbt>[Nbt.compound(<String, Nbt>{...chest, ..._content})]),
    } else
      'Blocks': Nbt.compound(<String, Nbt>{
        'Palette': _palette(_states),
        'Data': data,
        'BlockEntities': Nbt.list(<Nbt>[
          Nbt.compound(<String, Nbt>{
            ...chest,
            'Data': Nbt.compound(<String, Nbt>{'id': const Nbt.text('minecraft:chest'), 'x': const Nbt.int32(4), ..._content}),
          }),
        ]),
      }),
  };
}

void main() {
  final Map<(int, int, int), String> expected = <(int, int, int), String>{
    for (final (int i, int id) in _cells.indexed) (i % 2, i ~/ 8, i ~/ 2 % 4): _states[id],
  };

  for (final int version in <int>[1, 2, 3]) {
    test('a schematic of version $version keeps its box, air, tile data and water', () {
      final Uint8List file = version < 3
          ? _file('Schematic', _sponge(version))
          : _file('', <String, Nbt>{'Schematic': Nbt.compound(_sponge(version))});
      final ObjectBuild build = readBuild('house.schem', file, air: true);
      expect(objectSize(build.object), (2, 3, 4));
      expect(_blocks(build.object), expected);
      expect(_tiles(build.object), <(int, int, int), String>{(0, 1, 1): _contentText});
      expect(build.states, <String, int>{'minecraft:stone': 8, 'minecraft:air': 12, _slab: 1, _chest: 1, 'minecraft:cave_air': 1, 'minecraft:fern': 1});
      expect(build.left, isEmpty);
    });
  }

  test('plain air stays out on request, as in a saved wand selection', () {
    final ObjectBuild build = readBuild('house.schem', _file('Schematic', _sponge(2)), air: false);
    expect(objectSize(build.object), (2, 3, 4));
    expect(_blocks(build.object), <(int, int, int), String>{...expected}..removeWhere((_, String state) => state == 'minecraft:air'));
    expect(build.states['minecraft:cave_air'], 1);
  });

  test('a renamed block keeps its properties', () {
    final ObjectBuild build = readBuild('house.schem', _file('Schematic', _sponge(2)), air: true,
        renamed: const <String, String>{'minecraft:fern': 'minecraft:bracken', 'minecraft:chest': 'minecraft:trunk'});
    expect(build.states, containsPair('minecraft:bracken', 1));
    expect(build.states, containsPair(_chest.replaceFirst('chest', 'trunk'), 1));
    expect(build.states, isNot(contains('minecraft:fern')));
    expect(_blocks(build.object).values, contains('minecraft:bracken'));
  });

  test('the lowest row is the ground row and the origin is in the middle', () {
    final ObjectFile file = ObjectFile.read(readBuild('a.SCHEM', _file('Schematic', _sponge(2)), air: true).object);
    int lowest(int axis) => <int>[for (int i = axis; i < file.cells.length; i += 4) file.cells[i]].reduce(math.min);
    expect((lowest(0), lowest(1), lowest(2)), (-1, -1, -2));
  });

  group('a structure of the game', () {
    Map<String, Nbt> state(String name, [Map<String, String> values = const <String, String>{}]) => <String, Nbt>{
      'Name': Nbt.text(name),
      if (values.isNotEmpty) 'Properties': Nbt.compound(<String, Nbt>{for (final MapEntry<String, String> value in values.entries) value.key: Nbt.text(value.value)}),
    };
    Nbt block(int x, int y, int z, int state, [Map<String, Nbt>? nbt]) => Nbt.compound(<String, Nbt>{
      'pos': _numbers(<int>[x, y, z]),
      'state': Nbt.int32(state),
      if (nbt != null) 'nbt': Nbt.compound(nbt),
    });
    final List<Nbt> palette = <Nbt>[
      for (final Map<String, Nbt> entry in <Map<String, Nbt>>[
        state('minecraft:air'),
        state('minecraft:oak_stairs', <String, String>{'waterlogged': 'true', 'half': 'bottom', 'facing': 'east'}),
        state('minecraft:spawner'),
        state('minecraft:jigsaw', <String, String>{'orientation': 'north_up'}),
        state('minecraft:structure_block', <String, String>{'mode': 'data'}),
        state('minecraft:oak_sign', <String, String>{'rotation': '4'}),
      ])
        Nbt.compound(entry),
    ];
    final Nbt side = Nbt.compound(<String, Nbt>{
      'messages': const Nbt.list(<Nbt>[Nbt.text('"Tor"'), Nbt.text(''), Nbt.text('ß "x"'), Nbt.text('')]),
      'has_glowing_text': const Nbt.byte(1),
    });
    final Map<String, Nbt> file = <String, Nbt>{
      'DataVersion': const Nbt.int32(4500),
      'size': _numbers(<int>[3, 2, 1]),
      'palette': Nbt.list(palette),
      'entities': Nbt.list(<Nbt>[Nbt.compound(<String, Nbt>{'nbt': const Nbt.compound(<String, Nbt>{'id': Nbt.text('minecraft:pig')})})]),
      'blocks': Nbt.list(<Nbt>[
        block(0, 0, 0, 1),
        block(1, 0, 0, 2, <String, Nbt>{
          'id': const Nbt.text('minecraft:mob_spawner'),
          'Delay': const Nbt.short(20),
          'SpawnData': const Nbt.compound(<String, Nbt>{
            'entity': Nbt.compound(<String, Nbt>{'id': Nbt.text('minecraft:zombie')}),
          }),
        }),
        block(2, 0, 0, 3, <String, Nbt>{'final_state': const Nbt.text('minecraft:oak_log[axis=x]')}),
        block(0, 1, 0, 0),
        block(1, 1, 0, 4, <String, Nbt>{'metadata': const Nbt.text('chest')}),
        block(2, 1, 0, 5, <String, Nbt>{'id': const Nbt.text('minecraft:sign'), 'front_text': side, 'is_waxed': const Nbt.byte(0)}),
      ]),
    };

    test('keeps air, tile data and water, and turns jigsaws into what they become', () {
      final ObjectBuild build = readBuild('hut.nbt', _file('', file), air: true);
      expect(objectSize(build.object), (3, 2, 1));
      expect(_blocks(build.object), <(int, int, int), String>{
        (0, 0, 0): 'minecraft:oak_stairs[facing=east,half=bottom,waterlogged=true]',
        (1, 0, 0): 'minecraft:spawner',
        (2, 0, 0): 'minecraft:oak_log[axis=x]',
        (0, 1, 0): 'minecraft:air',
        (2, 1, 0): 'minecraft:oak_sign[rotation=4]',
      });
      expect(_tiles(build.object), <(int, int, int), String>{
        (1, 0, 0): 'minecraft:mob_spawner {Delay:20s,SpawnData:{entity:{id:"minecraft:zombie"}}}',
        (2, 1, 0): r'minecraft:sign {front_text:{messages:["\"Tor\"","","ß \"x\"",""],has_glowing_text:1b},is_waxed:0b}',
      });
      expect(build.left, <String, int>{'minecraft:structure_block': 1, 'entity': 1});
    });

    test('of Minecraft 26.3 names its blocks in another way', () {
      final ObjectBuild old = readBuild('hut.nbt', _file('', file), air: true);
      final ObjectBuild build = readBuild('hut.nbt', _file('', <String, Nbt>{
        ...file,
        'palette': Nbt.list(<Nbt>[
          for (final Nbt entry in palette)
            if (entry.value case final Map<String, Nbt> state)
              Nbt.compound(<String, Nbt>{'id': state['Name']!, if (state['Properties'] case final Nbt values) 'properties': values}),
        ]),
      }), air: true);
      expect(build.object, old.object);
    });

    test('takes the first of several palettes', () {
      final ObjectBuild build = readBuild('hut.nbt', _file('', <String, Nbt>{
        ...file,
        'palettes': Nbt.list(<Nbt>[
          Nbt.list(palette),
          Nbt.list(<Nbt>[for (int i = 0; i < palette.length; i++) Nbt.compound(state('minecraft:dirt'))]),
        ]),
      }..remove('palette')), air: false);
      expect(build.states.keys, contains('minecraft:spawner'));
      expect(build.states.keys, isNot(contains('minecraft:dirt')));
    });
  });

  test('a build from an older version has the block names of today', () {
    final ObjectBuild build = readBuild('mill.schem', _file('Schematic', <String, Nbt>{
      'Version': const Nbt.int32(2),
      'DataVersion': const Nbt.int32(2586),
      'Width': const Nbt.short(3),
      'Height': const Nbt.short(1),
      'Length': const Nbt.short(1),
      'PaletteMax': const Nbt.int32(3),
      'Palette': _palette(const <String>['minecraft:grass_path', 'minecraft:cauldron[level=0]', 'minecraft:cauldron[level=2]']),
      'BlockData': Nbt.bytes(_varints(const <int>[0, 1, 2])),
    }), air: false);
    expect(build.states.keys, <String>['minecraft:dirt_path', 'minecraft:cauldron', 'minecraft:water_cauldron[level=2]']);
  });

  group('a build from an older version of the game', () {
    final Map<String, Nbt> sign = <String, Nbt>{
      for (int line = 1; line <= 4; line++) 'Text$line': Nbt.text(line == 1 ? '{"text":"Harbour"}' : '{"text":""}'),
      'Color': const Nbt.text('red'),
      'GlowingText': const Nbt.byte(1),
    };
    const String state = 'minecraft:oak_sign[rotation=4,waterlogged=false]';
    const String current = 'minecraft:sign {front_text:{messages:["Harbour","","",""],color:"red",has_glowing_text:1b}}';

    test('has its signs as the game shows them now, in a structure file', () {
      final ObjectBuild build = readBuild('pier.nbt', _file('', <String, Nbt>{
        'DataVersion': const Nbt.int32(2586),
        'size': Nbt.list(const <Nbt>[Nbt.int32(1), Nbt.int32(1), Nbt.int32(1)]),
        'palette': Nbt.list(<Nbt>[
          const Nbt.compound(<String, Nbt>{
            'Name': Nbt.text('minecraft:oak_sign'),
            'Properties': Nbt.compound(<String, Nbt>{'rotation': Nbt.text('4'), 'waterlogged': Nbt.text('false')}),
          }),
        ]),
        'blocks': Nbt.list(<Nbt>[
          Nbt.compound(<String, Nbt>{
            'pos': Nbt.list(const <Nbt>[Nbt.int32(0), Nbt.int32(0), Nbt.int32(0)]),
            'state': const Nbt.int32(0),
            'nbt': Nbt.compound(<String, Nbt>{'id': const Nbt.text('minecraft:sign'), ...sign}),
          }),
        ]),
      }), air: false);
      expect(_tiles(build.object), <(int, int, int), String>{(0, 0, 0): current});
    });

    test('has its signs as the game shows them now, in a schematic', () {
      final ObjectBuild build = readBuild('pier.schem', _file('Schematic', <String, Nbt>{
        'Version': const Nbt.int32(2),
        'DataVersion': const Nbt.int32(2586),
        'Width': const Nbt.short(1),
        'Height': const Nbt.short(1),
        'Length': const Nbt.short(1),
        'PaletteMax': const Nbt.int32(1),
        'Palette': _palette(const <String>[state]),
        'BlockData': Nbt.bytes(_varints(const <int>[0])),
        'BlockEntities': Nbt.list(<Nbt>[
          Nbt.compound(<String, Nbt>{'Pos': const Nbt.ints(<int>[0, 0, 0]), 'Id': const Nbt.text('minecraft:sign'), ...sign}),
        ]),
      }), air: false);
      expect(_tiles(build.object), <(int, int, int), String>{(0, 0, 0): current});
    });
  });

  group('an object file', () {
    List<int> utf(String text) => <int>[utf8.encode(text).length >> 8, utf8.encode(text).length & 255, ...utf8.encode(text)];
    List<int> short(int value) => <int>[value >> 8 & 255, value & 255];
    List<int> number(int value) => <int>[...short(value >> 16), ...short(value)];
    final List<int> tiles = <int>[
      ...short(1), ...short(-1), ...short(0), ...utf('minecraft:chest'), ...utf('{ "Items": [], "odd" : 1.50}'),
      ...short(9), ...short(9), ...short(9), ...utf('minecraft:spawner'), ...utf('{}'),
    ];
    final Uint8List whole = Uint8List.fromList(<int>[
      ...number(3), ...number(2), ...number(1),
      ...utf('Iris V2 IOB;'),
      ...short(4), ...utf('minecraft:void_air'), ...utf('minecraft:unused'), ...utf(_chest), ...utf('minecraft:jigsaw[orientation=up_east]'),
      // Out of order and with a block outside of the box.
      ...number(4),
      ...short(1), ...short(-1), ...short(0), ...short(2),
      ...short(-1), ...short(0), ...short(0), ...short(0),
      ...short(0), ...short(0), ...short(0), ...short(3),
      ...short(-2), ...short(0), ...short(0), ...short(0),
      ...number(2),
      ...tiles,
    ]);

    test('is written back byte for byte', () {
      expect(ObjectFile.read(whole).write(), whole);
      expect(ObjectFile.read(whole).tiles, hasLength(2));
      expect(readBuild('x.iob', whole, air: false).object, same(whole));
      expect(readBuild('x.iob', whole, air: true).states, <String, int>{_chest: 1, 'minecraft:void_air': 2, 'minecraft:jigsaw[orientation=up_east]': 1});
    });

    Matcher refused(String text) =>
        throwsA(isA<FormatException>().having((FormatException error) => error.message, 'message', contains(text)));

    test('without the header of Iris is refused', () {
      final Uint8List old = Uint8List.fromList(<int>[
        ...number(2), ...number(1), ...number(1),
        ...number(2),
        ...short(-1), ...short(0), ...short(0), ...utf('minecraft:stone'),
        ...short(0), ...short(0), ...short(0), ...utf('minecraft:stone'),
      ]);
      expect(() => readBuild('x.iob', old, air: false), refused('old format'));
      expect(isObjectFile(old), isFalse);
      expect(isObjectFile(whole), isTrue);
    });

    test('with numbers instead of block names in its tile data is refused', () {
      for (final List<int> record in <List<int>>[
        <int>[0, 0, ...utf('Gate'), ...utf(''), ...utf(''), ...utf(''), 14],
        <int>[0, 1, ...utf('minecraft:zombie')],
        <int>[0, 2, 14, 1, 0, ...utf('minecraft:cross')],
        <int>[0, 3, ...utf('minecraft:chest'), ...utf('minecraft:chests/simple_dungeon'), 0, 0, 0, 0, 0, 0, 1, 2],
      ]) {
        final Uint8List old = Uint8List.fromList(<int>[
          ...whole.take(whole.length - tiles.length - 4), ...number(1), ...short(0), ...short(0), ...short(0), ...record,
        ]);
        expect(() => readBuild('x.iob', old, air: false), refused('old format'), reason: '$record');
      }
    });

    test('that ends early is refused', () {
      for (int length = 0; length < whole.length; length++) {
        expect(() => ObjectFile.read(Uint8List.sublistView(whole, 0, length)), throwsFormatException, reason: '$length');
      }
    });
  });

  test('objects go to a schematic and back without a change', () {
    final math.Random random = math.Random(3);
    for (int round = 0; round < 20; round++) {
      final int width = 1 + random.nextInt(9), height = 1 + random.nextInt(40), depth = 1 + random.nextInt(9);
      final Map<(int, int, int), String> blocks = <(int, int, int), String>{
        for (int i = 0; i < 60; i++)
          (random.nextInt(width) - width ~/ 2, random.nextInt(height) - height ~/ 2, random.nextInt(depth) - depth ~/ 2): switch (random.nextInt(200)) {
            0 => 'minecraft:cave_air',
            1 => 'minecraft:void_air',
            final int n => 'minecraft:block_$n[waterlogged=${random.nextBool()}]',
          },
      };
      final Uint8List object = encodeFixedObject(width, height, depth, <Voxel>[
        for (final MapEntry<(int, int, int), String> block in blocks.entries) (x: block.key.$1, y: block.key.$2, z: block.key.$3, block: block.value),
      ]);
      final Uint8List back = readBuild('a.schem', _exported(object), air: false).object;
      expect(objectSize(back), (width, height, depth));
      expect(_blocks(back), _blocks(object));
    }
  });

  test('tile data goes to a schematic and back with all its types', () {
    final Map<String, Nbt> fields = <String, Nbt>{
      'profile': Nbt.compound(<String, Nbt>{'id': const Nbt.ints(<int>[1, -2, 3, 2147483647]), 'name': const Nbt.text('a\\b\n"c"')}),
      'note_block_sound': const Nbt.text('minecraft:x'),
      'long': Nbt.long(BigInt.parse('-9223372036854775808')),
      'odd key': const Nbt.double64(2),
      'float': const Nbt.float(.5),
      'bytes': Nbt.bytes(Uint8List.fromList(<int>[255, 0, 7])),
      'longs': Nbt.longs(<BigInt>[BigInt.one, BigInt.from(-1)]),
      'empty': const Nbt.list(<Nbt>[]),
      'text': const Nbt.text('12b'),
    };
    const String head = 'minecraft:player_head[rotation=0]';
    final Uint8List data = tileData(head, <String, Nbt>{...fields, 'x': const Nbt.int32(4), 'id': const Nbt.text('minecraft:skull')})!;
    final (String id, Map<String, Nbt> read) = tileEntity(head, data)!;
    expect(id, 'minecraft:skull');
    expect(snbt(Nbt.compound(read)), snbt(Nbt.compound(fields)));
    expect(read.keys, isNot(contains('nbt')));
    final Map<String, dynamic> json = jsonDecode(ObjectFile.read(ObjectFile(1, 1, 1, <String>[head], Int16List(4), <BlockTile>[(x: 0, y: 0, z: 0, data: data)]).write())
        .tiles.single.data.sublist(2 + 'minecraft:player_head'.length + 2).let(utf8.decode)) as Map<String, dynamic>;
    expect(json['profile'], <String, dynamic>{'id': <int>[1, -2, 3, 2147483647], 'name': 'a\\b\n"c"'});
    expect(json['odd key'], 2.0);
    expect(tileData('minecraft:stone', fields), isNull);
    expect(tileData(_chest, const <String, Nbt>{'id': Nbt.text('minecraft:chest')}), isNull);
  });

  test('damaged and foreign files say so', () {
    final Uint8List file = _file('Schematic', _sponge(2));
    final Uint8List plain = Uint8List.fromList(gzip.decode(file));
    expect(readNbt(plain).$1, 'Schematic');
    for (int length = 0; length < plain.length; length += 7) {
      expect(() => readBuild('a.schem', Uint8List.sublistView(plain, 0, length), air: true), throwsFormatException, reason: '$length');
    }
    for (int length = 2; length < file.length; length += 5) {
      expect(() => readBuild('a.schem', Uint8List.sublistView(file, 0, length), air: true), throwsFormatException, reason: '$length');
    }
    Object message(Map<String, Nbt> fields) {
      try {
        readBuild('a.schem', _file('Schematic', fields), air: true);
        return 'read';
      } on FormatException catch (error) {
        return error.message;
      }
    }

    expect(message(<String, Nbt>{'Materials': const Nbt.text('Alpha'), 'Width': const Nbt.short(1)}), 'This schematic is from before Minecraft 1.13. Save it again as .schem.');
    expect(message(_sponge(2)..['Version'] = const Nbt.int32(4)), 'Studio does not know version 4 of this format.');
    expect(message(_sponge(2)..['Palette'] = _palette(<String>['minecraft:air'])), 'The file is not a schematic or a structure.');
    expect(message(_sponge(2)..['Length'] = const Nbt.short(-1)), 'The file is not a schematic or a structure.');
    expect(() => readBuild('a.txt', plain, air: true), throwsFormatException);
  });
}

extension<T> on T {
  R let<R>(R Function(T value) change) => change(this);
}
