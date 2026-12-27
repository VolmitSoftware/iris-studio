import 'dart:typed_data';

import 'package:iris_studio/bundle_io.dart';
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/iob.dart' show encodeFixedObject;
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/preview.dart' show Voxel;
import 'package:iris_studio/resources.dart';
import 'package:iris_studio/schema.dart';
import 'package:test/test.dart';

typedef Doc = Map<String, dynamic>;

/// Iris refuses a whole pack for these layouts, so the export has to stop first.
void main() {
  final Schemas schemas = Schemas(repositoryBundle('..', 'iris/editor'));
  final Pack start = (Creation(Foundation.overworld)
        ..name = 'Hills'
        ..key = 'hills')
      .build();
  const String structure = 'structures/ring.json', stone = 'procedural/stone';

  Doc piece(String key) => <String, dynamic>{'place': <String>[key]};
  Pack holding(Doc layout, {Map<String, Object> files = const <String, Object>{}, bool used = true}) {
    Pack pack = start
        .write('$stone.json', <String, dynamic>{
          'materials': <Doc>[<String, dynamic>{'role': 'rock', 'block': 'minecraft:stone'}],
          'parts': <Doc>[<String, dynamic>{'box': <String, dynamic>{'width': 1, 'height': 2, 'depth': 1}, 'role': 'rock'}],
        })
        .write(structure, <String, dynamic>{'layout': layout});
    files.forEach((String path, Object doc) => pack = pack.write(path, doc));
    if (!used) return pack;
    return pack.write(pack.dimension, <String, dynamic>{
      ...pack.read(pack.dimension),
      'structures': <Doc>[<String, dynamic>{'structures': <String>['ring']}],
    });
  }

  ResourceIndex read(Pack pack) => PackInspector(schemas).index(pack);
  final Set<String> before = read(start).exportErrors;
  List<String> errors(Pack pack) => read(pack).exportErrors.difference(before).toList();
  const String needsObject = 'needs an object', needsStones = 'needs objects or a center';

  test('a site needs objects or a center', () {
    final Pack pack = holding(<String, dynamic>{'site': <String, dynamic>{'pattern': 'RING', 'objects': <Doc>[]}});
    expect(errors(pack), <String>['$structure  /  layout › site   $needsStones']);
    final SettingLocation at = read(pack).locations[errors(pack).single]!;
    expect(at.file, structure);
    expect(at.trail, <dynamic>['layout', 'site']);
    for (final String list in const <String>['objects', 'center']) {
      expect(errors(holding(<String, dynamic>{'site': <String, dynamic>{list: <Doc>[piece(stone)]}})), isEmpty, reason: list);
    }
  });

  test('the pieces of a site can come from a snippet that is not empty', () {
    final Doc layout = <String, dynamic>{'site': <String, dynamic>{'objects': <String>['snippet/layout-piece/stones']}};
    Pack stones(List<Doc> entries) => holding(layout, files: <String, Object>{'snippet/layout-piece/stones.json': entries});
    expect(errors(stones(<Doc>[piece(stone)])), isEmpty);
    expect(errors(stones(<Doc>[])), <String>['$structure  /  layout › site   $needsStones']);
  });

  test('every piece of a layout names an object', () {
    final Pack pack = holding(<String, dynamic>{
      'town': <String, dynamic>{
        'buildings': <Object>[piece(stone), piece('')],
        'center': <Object>['snippet/layout-piece/well'],
        'wall': <String, dynamic>{'towers': <String, dynamic>{'objects': <Doc>[<String, dynamic>{'place': <String>[]}]}},
      },
    }, files: <String, Object>{'snippet/layout-piece/well.json': piece(' ')});
    expect(errors(pack), unorderedEquals(<String>[
      '$structure  /  layout › town › buildings › #2 › place   $needsObject',
      '$structure  /  layout › town › wall › towers › objects › #1 › place   $needsObject',
      'snippet/layout-piece/well.json  /  place   $needsObject',
    ]));
  });

  test('an error comes and goes with the empty piece', () {
    final PackInspector inspector = PackInspector(schemas);
    Pack town(List<String> buildings) => holding(<String, dynamic>{
      'town': <String, dynamic>{'buildings': buildings.map(piece).toList()},
    });
    Set<String> found(Pack pack) => inspector.index(pack).exportErrors.difference(before);
    expect(found(town(<String>[stone])), isEmpty);
    expect(found(town(<String>[stone, ''])), <String>{'$structure  /  layout › town › buildings › #2 › place   $needsObject'});
    expect(found(town(<String>[stone])), isEmpty);
  });

  test('Iris also reads the layout of a structure that nothing places', () {
    expect(errors(holding(<String, dynamic>{'site': <String, dynamic>{}}, used: false)), <String>['$structure  /  layout › site   $needsStones']);
  });

  test('nothing is laid on ground that a site keeps', () {
    const Doc block = <String, dynamic>{'palette': <Doc>[<String, dynamic>{'block': 'minecraft:gravel'}]};
    const Doc laid = <String, dynamic>{'path': block, 'steps': block, 'floor': block, 'retaining': block, 'fence': <String, dynamic>{'palette': block}};
    Doc site(String ground, Doc settings) =>
        <String, dynamic>{'site': <String, dynamic>{'ground': ground, 'center': <Doc>[piece(stone)], ...settings}};
    expect(errors(holding(site('FOLLOW', laid))), isEmpty);
    expect(errors(holding(site('KEEP', const <String, dynamic>{'clearance': 9, 'maxSlope': .8}))), isEmpty);
    expect(errors(holding(site('KEEP', laid))), unorderedEquals(<String>[
      for (final String key in laid.keys) '$structure  /  layout › site › $key   does not go with ground KEEP',
    ]));
    final Pack compound = holding(<String, dynamic>{'compound': <String, dynamic>{'ground': 'KEEP', 'main': <Doc>[piece(stone)], 'buildings': <Doc>[piece(stone)]}});
    expect(errors(compound), <String>['$structure  /  layout › compound › ground   KEEP only goes with a site']);
    expect(read(compound).locations[errors(compound).single]!.trail, <dynamic>['layout', 'compound', 'ground']);
  });

  test('nothing leads to the doors of an object on ground that a site keeps', () {
    final Uint8List hall = encodeFixedObject(5, 4, 5, <Voxel>[
      for (int x = -2; x <= 2; x++)
        for (int z = -2; z <= 2; z++) (x: x, y: -2, z: z, block: 'minecraft:stone'),
    ]);
    Pack halls(String ground, Object objects, {bool doors = true}) {
      return holding(<String, dynamic>{'site': <String, dynamic>{'ground': ground, 'objects': objects}}, files: <String, Object>{
        'objects/keep/hall.iob': hall,
        'snippet/layout-piece/halls.json': <Doc>[piece(stone), piece('keep/hall')],
        'doors/keep/hall.json': <String, dynamic>{'doors': <Doc>[if (doors) <String, dynamic>{'side': 'SOUTH', 'position': <String, int>{'x': 2, 'y': 1, 'z': 4}}]},
      });
    }

    final List<Doc> inline = <Doc>[piece('keep/hall')];
    expect(errors(halls('FOLLOW', inline)), isEmpty);
    expect(errors(halls('KEEP', inline, doors: false)), isEmpty);
    expect(errors(halls('KEEP', inline)),
        <String>['$structure  /  layout › site › objects › #1 › place › #1   keep/hall has doors, which do not go with ground KEEP']);
    expect(errors(halls('KEEP', <String>['snippet/layout-piece/halls'])), hasLength(1));
  });

  test('only the pieces of an assembly and the buildings of a town follow the ground', () {
    final Doc follower = <String, dynamic>{...piece(stone), 'followGround': true};
    const String only = 'works only in an assembly and for the buildings of a town';
    final Pack town = holding(<String, dynamic>{'town': <String, dynamic>{'buildings': <Doc>[follower], 'center': <Doc>[follower]}});
    expect(errors(town), <String>['$structure  /  layout › town › center › #1 › followGround   $only']);
    final Map<String, Object> files = <String, Object>{'snippet/layout-piece/stones.json': <Doc>[piece(stone), follower]};
    final Doc site = <String, dynamic>{'site': <String, dynamic>{'objects': <String>['snippet/layout-piece/stones']}};
    expect(errors(holding(site, files: files)), <String>['$structure  /  layout › site › objects › #1 › followGround   $only']);
    expect(errors(holding(<String, dynamic>{'site': <String, dynamic>{'objects': <Doc>[<String, dynamic>{...follower, 'followGround': false}]}})), isEmpty);
  });

  test('a new layout in a pack without objects is flagged until it has one', () {
    for (final String kind in const <String>['town', 'compound', 'site']) {
      final Doc begun = schemas.initial(
        schemas.at('structures', null, <dynamic>['layout', kind]),
        reference: (String folder) => null,
      )! as Doc;
      if (kind == 'site') begun['center'] = <Doc>[piece('')];
      expect(errors(holding(<String, dynamic>{kind: begun})), hasLength(1), reason: kind);
    }
  });
}
