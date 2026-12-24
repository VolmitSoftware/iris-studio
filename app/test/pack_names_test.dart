import 'dart:math';
import 'dart:typed_data';

import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/bundle_io.dart';
import 'package:iris_studio/choices.dart';
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/iob.dart';
import 'package:iris_studio/landscapes.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/pack_keys.dart';
import 'package:iris_studio/pack_kinds.dart';
import 'package:iris_studio/pack_paths.dart';
import 'package:iris_studio/preview.dart' show Voxel;
import 'package:iris_studio/resources.dart';
import 'package:iris_studio/schema.dart';
import 'package:test/test.dart';

const Json _empty = <String, dynamic>{};

Uint8List _object(String block) => encodeFixedObject(1, 1, 1, <Voxel>[(x: 0, y: 0, z: 0, block: block)]);

Pack _pack(Map<String, Object> files) => Pack('realm', <String, Uint8List>{
  'dimensions/realm.json': encodeDocument(<String, Object>{'name': 'Realm'}),
  for (final MapEntry<String, Object> file in files.entries)
    file.key: file.value is Uint8List ? file.value as Uint8List : encodeDocument(file.value),
});

/// Names of one kind, or of all when they are said with what they are, have no doubles.
void _expectUnique(ResourceIndex index) {
  final Set<String> seen = <String>{};
  for (final String file in index.visibleFiles) {
    final PackName name = index.names.of(file);
    expect(name.title, isNotEmpty, reason: file);
    expect(seen.add('${name.what} ${name.full}'.toLowerCase()), isTrue, reason: '$file is ${name.what} ${name.full}');
  }
}

void main() {
  final Schemas schemas = Schemas(repositoryBundle('..', 'iris/editor'));
  ResourceIndex indexOf(Pack pack) => PackInspector(schemas).index(pack);
  Map<String, String> named(Map<String, Object> files) {
    final ResourceIndex index = indexOf(_pack(files));
    return <String, String>{for (final String file in files.keys) file: index.names.of(file).full};
  }

  test('a file is called by its own name, or else by the last part of its key', () {
    expect(
      named(<String, Object>{
        'biomes/cold/ice_shelf.json': <String, Object>{'name': 'Shelf of ice'},
        'biomes/hot-dunes.json': <String, Object>{'name': '  '},
        'entities/croak10.json': <String, Object>{'customName': '&aKing'},
        'loot/deep/oreChest.json': _empty,
      }),
      <String, String>{
        'biomes/cold/ice_shelf.json': 'Shelf of ice',
        'biomes/hot-dunes.json': 'Hot dunes',
        'entities/croak10.json': 'Croak 10',
        'loot/deep/oreChest.json': 'Ore chest',
      },
    );
  });

  test('files of one kind with one name say as much of where they are as it takes', () {
    expect(
      named(<String, Object>{
        'biomes/frozen/beach.json': _empty,
        'biomes/hot/beach.json': _empty,
        'biomes/beach.json': _empty,
        'regions/beach.json': _empty,
        'caves/a/b/hall.json': _empty,
        'caves/a/c/hall.json': _empty,
        'caves/d/c/hall.json': _empty,
      }),
      <String, String>{
        'biomes/frozen/beach.json': 'Beach · Frozen',
        'biomes/hot/beach.json': 'Beach · Hot',
        'biomes/beach.json': 'Beach · Biome',
        'regions/beach.json': 'Beach',
        'caves/a/b/hall.json': 'Hall · B',
        'caves/a/c/hall.json': 'Hall · C, A',
        'caves/d/c/hall.json': 'Hall · D',
      },
    );
    expect(
      named(<String, Object>{
        'regions/a.json': <String, Object>{'name': 'Coast'},
        'regions/b.json': <String, Object>{'name': 'coast'},
      }).values,
      <String>['Coast · A', 'coast · B'],
    );
  });

  test('all structures of a folder say what they are when one of them has to', () {
    expect(
      named(<String, Object>{
        'structures/castle/frozen.json': _empty, 'structures/castle/north.json': _empty,
        'structures/fort/north.json': _empty, 'structures/shrine/lava.json': _empty, 'structures/keep.json': _empty,
      }).values,
      <String>['Frozen · Castle', 'North · Castle', 'North · Fort', 'Lava', 'Keep'],
    );
  });

  test('the kind follows from the content and from how the pack uses a file', () {
    final Map<String, Object> files = <String, Object>{
      'objects/trees/oak.iob': _object('minecraft:stone'),
      'objects/green/elm.iob': _object('minecraft:oak_log'),
      'objects/green/fern.iob': _object('minecraft:fern'),
      'objects/green/boulder.iob': _object('minecraft:mossy_cobblestone'),
      'objects/things/cart.iob': _object('minecraft:oak_planks'),
      'objects/things/wall.iob': _object('minecraft:stone_bricks'),
      'procedural/hill/ash.json': <String, Object>{'rootRole': 'TRUNK'},
      'procedural/well.json': <String, Object>{'parts': <Object>[]},
      'procedural/gate.json': <String, Object>{'parts': <Object>[]},
      'structures/x.json': <String, Object>{'layout': <String, Object>{'compound': _empty}},
      'structures/y.json': <String, Object>{'layout': <String, Object>{'dungeon': _empty}},
      'structures/z.json': <String, Object>{'layout': <String, Object>{'town': _empty}},
      'structures/circle.json': <String, Object>{'layout': <String, Object>{'site': _empty}},
      'structures/old.json': <String, Object>{'startPool': 'start'},
      'jigsaw-pools/start.json': <String, Object>{'pieces': <Object>[<String, Object>{'piece': 'hall'}]},
      'jigsaw-pieces/hall.json': <String, Object>{'object': 'things/wall'},
      'snippet/block-data/moss.json': _empty,
      'notes/readme.txt': _object('minecraft:stone'),
    };
    final ResourceIndex index = indexOf(_pack(files));
    expect(<String, PackKind>{for (final String file in files.keys) file: index.names.kindOf(file)}, <String, PackKind>{
      'objects/trees/oak.iob': PackKind.trees,
      'objects/green/elm.iob': PackKind.plants,
      'objects/green/fern.iob': PackKind.plants,
      'objects/green/boulder.iob': PackKind.plants,
      'objects/things/cart.iob': PackKind.objects,
      'objects/things/wall.iob': PackKind.parts,
      'procedural/hill/ash.json': PackKind.trees,
      'procedural/well.json': PackKind.recipes,
      'procedural/gate.json': PackKind.recipes,
      'structures/x.json': PackKind.castles,
      'structures/y.json': PackKind.dungeons,
      'structures/z.json': PackKind.towns,
      'structures/circle.json': PackKind.structures,
      'structures/old.json': PackKind.structures,
      'jigsaw-pools/start.json': PackKind.parts,
      'jigsaw-pieces/hall.json': PackKind.parts,
      'snippet/block-data/moss.json': PackKind.shared,
      'notes/readme.txt': PackKind.other,
    });
  });

  test('a file that is missing has the name its key says', () {
    final ResourceIndex index = indexOf(_pack(_empty.cast<String, Object>()));
    expect(index.names.of('biomes/frozen/beach.json').full, 'Beach · Frozen');
  });

  test('every noun of a list with several types says something else', () {
    final List<String> nouns = <String>[
      for (final PackKind kind in PackKind.values)
        if (!const <PackKind>{PackKind.shared, PackKind.images, PackKind.water}.contains(kind)) kind.noun,
      for (final String type in <String>['images', 'image-maps', 'jigsaw-pools', 'jigsaw-pieces', ...schemas.snippets.keys]) typeNoun(type),
    ];
    expect(nouns.toSet(), hasLength(nouns.length), reason: '$nouns');
  });

  test('a key follows from a name', () {
    expect(
      <String>[for (final String name in <String>['Old Stone Tower', "Miner's Café 2", '  Größe__9 ', 'Ænima', 'Лес', '---', 'a' * 90]) slug(name)],
      <String>['old-stone-tower', 'miners-cafe-2', 'groesse-9', 'aenima', '', '', 'a' * 48],
    );
    final PackPaths paths = PackPaths(<String>['biomes/hot/Beach.json', 'biomes/beach-2.json', 'objects/trees/oak.iob']);
    expect(freeFile(paths, 'biomes', 'Beach'), 'biomes/beach-3.json');
    expect(freeFile(paths, 'objects', 'Oak', tree: true), 'objects/trees/oak-2.iob');
    expect(freeFile(paths, 'biomes', 'Лес'), 'biomes/biome.json');
    expect(freeFile(paths, 'snippet/block-data', 'Moss'), 'snippet/block-data/moss.json');
  });

  test('the name and the key change together with everything that refers to them', () {
    final ResourceIndex index = indexOf(_pack(<String, Object>{
      'regions/coast.json': <String, Object>{'landBiomes': <Object>['cold/beach']},
      'biomes/cold/beach.json': <String, Object>{'name': 'Beach', 'children': <Object>['cold/beach']},
      'biomes/dune.json': _empty,
    }));
    final (Pack next, String dest) = index.renameTo('biomes/cold/beach.json', 'Ice Edge');
    expect(dest, 'biomes/cold/ice-edge.json');
    expect(next.read(dest), <String, Object>{'name': 'Ice Edge', 'children': <Object>['cold/ice-edge']});
    expect(next.read('regions/coast.json')['landBiomes'], <Object>['cold/ice-edge']);
    expect(next.files, isNot(contains('biomes/cold/beach.json')));

    expect(index.renameTo('biomes/cold/beach.json', 'beach').$2, 'biomes/cold/beach.json');
    expect(index.renameTo('biomes/cold/beach.json', 'beach').$1.read('biomes/cold/beach.json')['name'], 'beach');
    expect(index.renameTo('biomes/cold/beach.json', 'Dune').$2, 'biomes/cold/dune-2.json');
    expect(index.renameTo('biomes/dune.json', 'High dune').$1.read('biomes/high-dune.json'), _empty);

    final (Pack twice, String copy) = index.copyTo('biomes/cold/beach.json', 'Beach copy');
    expect(copy, 'biomes/cold/beach-copy.json');
    expect(twice.read(copy)['name'], 'Beach copy');
    expect(twice.read('regions/coast.json')['landBiomes'], <Object>['cold/beach']);

    final (Pack realm, String own) = index.renameTo('dimensions/realm.json', 'Far lands');
    expect((realm.key, own), ('far-lands', 'dimensions/far-lands.json'));
  });

  test('names in random packs have no doubles, and no change breaks a reference', () {
    final Random random = Random(11);
    T any<T>(List<T> list) => list[random.nextInt(list.length)];
    const List<String> texts = <String>['beach', 'Beach', 'ice_edge', 'IceEdge', 'oak1', 'a', 'b', 'trees', 'old'];
    const Map<String, String?> types = <String, String?>{
      'biomes': 'objects', 'regions': 'biomes', 'structures': null, 'procedural': null, 'objects': null, 'caves': null, 'loot': null, 'jigsaw-pieces': 'objects',
    };
    for (int round = 0; round < 60; round++) {
      final Map<String, Object> files = <String, Object>{};
      final Set<String> folded = <String>{};
      for (int i = 0; i < 40; i++) {
        final String type = any(types.keys.toList());
        final String key = <String>[for (int n = random.nextInt(4); n >= 0; n--) any(texts)].join('/');
        final String file = '$type/$key.${extensionFor(type)}';
        if (!folded.add(file.toLowerCase())) continue;
        files[file] = type == 'objects'
            ? _object(any(<String>['minecraft:stone', 'minecraft:oak_planks']))
            : <String, dynamic>{if (random.nextBool()) 'name': any(<String>['Beach', 'beach', 'Old oak'])};
      }
      List<String> keys(String type) => <String>[
        for (final String file in files.keys)
          if (file.startsWith('$type/')) referenceKey(type, file),
      ];
      files.updateAll((String file, Object value) {
        if (value is! Json) return value;
        final List<String> objects = keys('objects'), biomes = keys('biomes');
        if (file.startsWith('biomes/') && objects.isNotEmpty) {
          return <String, dynamic>{...value, 'objects': <Object>[<String, Object>{'place': <Object>[any(objects), any(objects)]}]};
        }
        if (file.startsWith('regions/') && biomes.isNotEmpty) return <String, dynamic>{...value, 'landBiomes': <Object>[any(biomes)]};
        if (file.startsWith('jigsaw-pieces/') && objects.isNotEmpty) return <String, dynamic>{...value, 'object': any(objects)};
        return value;
      });
      Pack pack = _pack(files);
      final PackInspector inspector = PackInspector(schemas);
      List<String> missing(ResourceIndex index) => <String>[
        for (final String target in index.usedBy.keys)
          if (!index.pack.files.containsKey(target)) target,
      ];
      int links(ResourceIndex index) => index.uses.values.fold(0, (int sum, List<Link> list) => sum + list.length);

      for (int step = 0; step < 12; step++) {
        final ResourceIndex index = inspector.index(pack);
        _expectUnique(index);
        // The same files in another order, read at once, are called the same.
        final ResourceIndex other = indexOf(Pack(pack.key, <String, Uint8List>{
          for (final String file in pack.files.keys.toList()..shuffle(random)) file: pack.files[file]!,
        }));
        for (final String file in index.visibleFiles) {
          expect(index.names.of(file).full, other.names.of(file).full, reason: file);
          expect(index.names.kindOf(file), other.names.kindOf(file), reason: file);
        }
        expect(missing(index), isEmpty);
        final String file = any(index.visibleFiles.where((String path) => !path.startsWith('dimensions/')).toList());
        final String name = any(<String>['Beach', 'Ice edge', 'Oak 1', 'Лес', 'New thing', index.names.titleOf(file)]);
        final int before = links(index);
        switch (random.nextInt(3)) {
          case 0:
            pack = index.renameTo(file, name).$1;
            expect(pack.files, hasLength(index.pack.files.length));
            expect(links(inspector.index(pack)), before);
          case 1:
            final (Pack next, String copy) = index.copyTo(file, name);
            expect(next.files.keys.toSet().difference(pack.files.keys.toSet()), <String>{copy});
            pack = next;
          default:
            final String type = Schemas.forPath(file);
            final String made = freeFile(index.paths, type, name);
            expect(pack.files, isNot(contains(made)));
            pack = pack.write(made, type == 'objects' ? _object('minecraft:stone') : <String, dynamic>{});
        }
        expect(pack.files.keys.map((String path) => path.toLowerCase()).toSet(), hasLength(pack.files.length));
      }
    }
  });

  test('a search finds names, words in any order and pasted keys', () {
    final PackNames names = indexOf(_pack(<String, Object>{
      'biomes/frozen/beach.json': _empty,
      'biomes/hot/beach.json': _empty,
      'biomes/hot/long_beach.json': _empty,
      'biomes/hot/x9.json': <String, Object>{'name': 'Beach end'},
      'biomes/hot.json': _empty,
      'regions/beach.json': _empty,
    })).names;
    List<List<String>> found(String query, [PackKind? kind]) => <List<String>>[
      for (final List<String> rank in names.search(query, kind)) <String>[for (final String file in rank) names.of(file).full],
    ];
    expect(found('beach', PackKind.biomes), <List<String>>[
      <String>['Beach · Frozen', 'Beach · Hot'], <String>['Beach end'], <String>['Long beach'], <String>[],
    ]);
    expect(found('beach')[0], hasLength(3));
    expect(found('beach frozen')[3], <String>['Beach · Frozen']);
    expect(found('frozen/beach')[0], <String>['Beach · Frozen']);
    expect(found('biomes/hot/x9.json')[0], <String>['Beach end']);
    expect(found('hot/x9 ')[0], <String>['Beach end']);
    expect(found('biomes/hot'), <List<String>>[
      <String>['Hot'], <String>[], <String>[], <String>['Beach · Hot', 'Beach end', 'Long beach'],
    ]);
    expect(found('region beach')[3], <String>['Beach']);
    expect(found(' ').expand((List<String> rank) => rank), isEmpty);
  });

  test('a key that says nothing alone gets the name of its folder', () {
    expect(keyTitle('objects/trees/spruce/17.iob'), 'Spruce 17');
    expect(keyTitle('objects/trees/oak/talldrift3/objects/-o.iob'), 'Talldrift 3 O');
    expect(keyTitle('objects/17.iob'), '17');
    expect(keyTitle('objects/trees/spruce/fir17.iob'), 'Fir 17');
  });

  test('a plural finds the things that are named after one', () {
    final PackNames names = indexOf(_pack(<String, Object>{'loot/old/castle.json': _empty, 'loot/moss.json': _empty})).names;
    expect(names.search('castles')[3], <String>['loot/old/castle.json']);
    expect(names.search('moss')[0], <String>['loot/moss.json']);
  });

  test('the lists are in the order that people count', () {
    final PackNames names = indexOf(_pack(<String, Object>{
      for (final String key in <String>['oak10', 'oak9', 'birch', 'x/oak9']) 'biomes/$key.json': _empty,
    })).names;
    expect(names.sorted(PackKind.biomes).map(names.titleOf), <String>['Birch', 'Oak 9', 'Oak 9', 'Oak 10']);
    expect(names.sorted(PackKind.castles), isEmpty);
  });

  test('choices are found by key and say what they are when two are called the same', () {
    final ResourceIndex index = indexOf(_pack(<String, Object>{
      'objects/trees/oak.iob': _object('minecraft:oak_log'),
      'objects/ruins/oak.iob': _object('minecraft:stone'),
      'objects/trees/fir.iob': _object('minecraft:oak_log'),
    }));
    final List<Choice> choices = index.choicesOf(index.targets('objects'), type: 'objects');
    expect(<(String, String, String)>[for (final Choice each in choices) (each.key, each.name, each.detail)], <(String, String, String)>[
      ('trees/fir', 'Fir', ''), ('ruins/oak', 'Oak', 'Plant or rock'), ('trees/oak', 'Oak', 'Tree'),
    ]);
  });

  test('names stay the same objects when an edit does not touch them', () {
    final Pack pack = _pack(<String, Object>{
      'biomes/a/beach.json': _empty, 'biomes/b/beach.json': _empty, 'regions/coast.json': _empty,
    });
    final PackInspector inspector = PackInspector(schemas);
    final PackNames names = inspector.index(pack).names;
    expect(inspector.index(pack.write('biomes/a/beach.json', <String, Object>{'color': '#ffffff'})).names, same(names));
    final PackNames renamed = inspector.index(pack.write('biomes/a/beach.json', <String, Object>{'name': 'Dune'})).names;
    expect(renamed.of('biomes/a/beach.json').full, 'Dune');
    expect(renamed.of('biomes/b/beach.json').full, 'Beach');
  });

  test('every sample has names of its own', () {
    for (final Foundation foundation in Foundation.values) {
      final Pack pack = (Creation(foundation, catalog: LandscapeCatalog(repositoryBundle('..', 'landscapes')))
            ..key = 'valley'
            ..name = 'Valley')
          .build();
      final ResourceIndex index = indexOf(pack);
      _expectUnique(index);
      expect(index.names.files[PackKind.other] ?? const <String>[], isEmpty, reason: foundation.name);
    }
  });
}
