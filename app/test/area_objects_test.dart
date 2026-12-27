import 'dart:convert';

import 'package:iris_studio/area_objects.dart';
import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/bundle_io.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/recipes.dart';
import 'package:iris_studio/resources.dart';
import 'package:iris_studio/schema.dart';
import 'package:test/test.dart';

import 'object_fixture.dart';

const AreaOwner _biome = (file: biome, share: .25), _region = (file: region, share: 1);

/// A pack in which biomes, a region and islands place objects.
Pack _pack() {
  Pack pack = create();
  for (final String name in <String>['oak1', 'oak2', 'pine', 'rock, old', 'ice']) {
    pack = pack.write('objects/$name.iob', model);
  }
  Json place(List<String> names, {num? chance, int? density}) =>
      <String, dynamic>{'place': names, 'chance': ?chance, 'density': ?density};
  return pack
      .write('snippet/object-placer/pines.json', place(<String>['pine'], chance: .5))
      .write('procedural/tower.json', <String, dynamic>{...recipeTemplate(recipeTemplates.first), 'variants': 3})
      .write('biomes/isle.json', <String, dynamic>{
        'objects': <dynamic>[place(<String>['ice'])],
        'proceduralObjects': <String, dynamic>{
          'recipes': <dynamic>[place(<String>['procedural/tower#1'], chance: .4)],
        },
      })
      .write(biome, <String, dynamic>{
        ...pack.read(biome),
        'proceduralObjects': <String, dynamic>{
          'recipes': <dynamic>[place(<String>['procedural/tower'], chance: .02)],
        },
        'objects': <dynamic>[
          place(<String>['oak1', 'oak2', 'oak1'], chance: .3, density: 4),
          'snippet/object-placer/pines',
          place(<String>['gone', 'procedural/tower#2']),
        ],
        'floatingChildBiomes': <dynamic>[
          <String, dynamic>{
            'biome': 'isle',
            'topObjectMode': 'MERGE',
            'topObjectOverrides': <dynamic>[place(<String>['pine'])],
            'bottomObjectOverrides': <dynamic>[place(<String>['oak2'])],
          },
        ],
      })
      .write(region, <String, dynamic>{
        ...pack.read(region),
        'objects': <dynamic>[place(<String>['rock, old'], chance: .01)],
      });
}

void main() {
  final PackInspector inspector = PackInspector(Schemas(repositoryBundle('..', 'iris/editor')));
  final Pack pack = _pack();
  final ResourceIndex index = inspector.index(pack);
  Future<List<AreaObject>> read(List<AreaOwner> owners) async => (await AreaReader().read(index, owners, () => true))!;
  List<String> names(Iterable<AreaObject> rows) => <String>[for (final AreaObject row in rows) row.key];

  test('lists each object with the placement that names it', () async {
    final List<AreaObject> rows = await read(<AreaOwner>[_biome]);
    expect(
      <(String, String, num, int)>[
        for (final AreaObject row in rows)
          if (row.owner == biome) (row.key, jsonEncode(row.trail), row.chance, row.density),
      ],
      <(String, String, num, int)>[
        ('oak1', '["objects",0]', .3, 4),
        ('oak2', '["objects",0]', .3, 4),
        ('pine', '["objects",1]', .5, 1),
        ('gone', '["objects",2]', 1, 1),
        ('procedural/tower#2', '["objects",2]', 1, 1),
        ('procedural/tower', '["proceduralObjects","recipes",0]', .02, 1),
        ('pine', '["floatingChildBiomes",0,"topObjectOverrides",0]', 1, 1),
      ],
    );
    final AreaObject tower = rows.firstWhere((AreaObject row) => row.key == 'procedural/tower'), second = rows.firstWhere((AreaObject row) => row.key == 'procedural/tower#2');
    expect((tower.file, tower.variant, tower.variants), ('procedural/tower.json', null, 3));
    expect((second.file, second.variant, second.variants), ('procedural/tower.json', 2, 1));
    expect(rows.where((AreaObject row) => row.missing).single.key, 'gone');
  });

  test('islands bring the objects and recipes of their own biome', () async {
    final List<AreaObject> rows = await read(<AreaOwner>[_biome]);
    final AreaObject ice = rows.singleWhere((AreaObject row) => row.key == 'ice');
    expect((ice.owner, ice.share, jsonEncode(ice.trail)), ('biomes/isle.json', .25, '["objects",0]'));
    final AreaObject grown = rows.singleWhere((AreaObject row) => row.key == 'procedural/tower#1');
    expect((grown.owner, grown.chance, jsonEncode(grown.trail)), ('biomes/isle.json', .4, '["proceduralObjects","recipes",0]'));
    final List<AreaObject> both = await read(<AreaOwner>[_biome, (file: 'biomes/isle.json', share: .1)]);
    expect(both.singleWhere((AreaObject row) => row.key == 'ice').share, .1);
  });

  test('the owners of an area come with their share', () async {
    final List<AreaObject> rows = await read(<AreaOwner>[_region, _biome]);
    expect(rows.first.key, 'rock, old');
    expect(rows.first.share, 1);
    expect(rows.where((AreaObject row) => row.owner == biome).map((AreaObject row) => row.share).toSet(), <double>{.25});
  });

  test('reading stops when nobody waits for it', () async {
    expect(await AreaReader().read(index, <AreaOwner>[_region, _biome], () => false), isNull);
  });

  test('a broken file only loses its own objects', () async {
    final Pack broken = Pack(pack.key, <String, dynamic>{...pack.files, region: utf8.encode('{')}.cast());
    final List<AreaObject>? rows = await AreaReader().read(inspector.index(broken), <AreaOwner>[_region, _biome], () => true);
    expect(names(rows!), names(await read(<AreaOwner>[_biome])));
  });

  test('sorts by every column and keeps what is unknown last', () async {
    final List<AreaObject> rows = await read(<AreaOwner>[_region, _biome]);
    (int, int, int)? size(AreaObject row) => switch (row.key) {
      'oak1' => (3, 9, 3),
      'pine' => (5, 20, 5),
      _ => null,
    };
    List<String> sorted(AreaOrder order, {bool down = false}) => names(sortArea(rows, order, down: down, size: size));
    expect(sorted(AreaOrder.object).take(3), <String>['gone', 'ice', 'oak1']);
    expect(sorted(AreaOrder.object, down: true).first, 'procedural/tower#2');
    expect(sorted(AreaOrder.size).take(3), <String>['oak1', 'pine', 'pine']);
    expect(sorted(AreaOrder.size, down: true).take(3), <String>['pine', 'pine', 'oak1']);
    expect(sorted(AreaOrder.chance).take(2), <String>['rock, old', 'procedural/tower']);
    expect(sorted(AreaOrder.density, down: true).take(2), <String>['oak1', 'oak2']);
    expect(sorted(AreaOrder.share, down: true).first, 'rock, old');
    expect(rows.map((AreaObject row) => row.owner).toSet(), hasLength(3));
    final List<String> owners = <String>[for (final AreaObject row in sortArea(rows, AreaOrder.owner, size: size)) row.owner];
    expect(<String>{...owners}.length, 3);
    expect(owners, <String>[for (final String owner in <String>{...owners}) ...owners.where((String each) => each == owner)]);
  });

  test('finds objects by their name, their file and their biome', () async {
    final List<AreaObject> rows = await read(<AreaOwner>[_region, _biome]);
    expect(names(findArea(rows, 'oak')), <String>['oak1', 'oak2']);
    expect(names(findArea(rows, 'OAK 2')), <String>['oak2']);
    expect(names(findArea(rows, 'isle')), <String>['ice', 'procedural/tower#1']);
    expect(findArea(rows, ' '), hasLength(rows.length));
    expect(findArea(rows, 'nothing'), isEmpty);
  });

  test('the table has a line for each row and quotes what needs it', () async {
    final List<AreaObject> rows = await read(<AreaOwner>[_region, _biome]);
    final List<String> lines = areaTable(rows, size: (AreaObject row) => row.key == 'rock, old' ? (3, 4, 5) : null).split('\r\n');
    expect(lines.first, 'Object,Name,Width,Height,Depth,Variants,Placed by,Name of the owner,Placement,Chance,Density,Share of the area');
    expect(lines[1], '"objects/rock, old.iob","${rows.first.title}",3,4,5,1,$region,${rows.first.ownerTitle},Objects 1,0.01,1,1');
    expect(lines, hasLength(rows.length + 2));
    expect(lines.last, isEmpty);
  });
}
