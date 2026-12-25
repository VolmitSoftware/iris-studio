import 'dart:typed_data';

import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/bundle_io.dart';
import 'package:iris_studio/iob.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/pack_kinds.dart';
import 'package:iris_studio/preview.dart' show Voxel;
import 'package:iris_studio/resources.dart';
import 'package:iris_studio/schema.dart';
import 'package:test/test.dart';

import 'resource_index_test.dart' show describe;

final Uint8List _object = encodeFixedObject(3, 3, 3, <Voxel>[
  for (int x = -1; x <= 1; x++) (x: x, y: -1, z: 0, block: 'minecraft:stone'),
]);
const Json _doors = <String, dynamic>{
  'doors': <Json>[<String, dynamic>{'side': 'SOUTH', 'position': <String, int>{'x': 1, 'y': 1, 'z': 2}}],
};
const Json _recipe = <String, dynamic>{'type': 'BUILDING'};
Json _place(List<String> keys) => <String, dynamic>{'place': keys, 'weight': 2};
Json _layout(List<Object> objects) => <String, dynamic>{
  'layout': <String, dynamic>{'site': <String, dynamic>{'objects': objects}},
};

const String _house = 'procedural/buildings/ginger-house.json', _piece = 'snippet/layout-piece/sweet/ginger-house.json';

Pack _pack(Map<String, Object> files) => Pack('realm', <String, Uint8List>{
  'dimensions/realm.json': encodeDocument(<String, Object>{'regions': <String>[]}),
  for (final MapEntry<String, Object> file in files.entries)
    file.key: file.value is Uint8List ? file.value as Uint8List : encodeDocument(file.value),
});

void main() {
  final Schemas schemas = Schemas(repositoryBundle('..', 'iris/editor'));
  PackNames namesOf(Map<String, Object> files) => PackInspector(schemas).index(_pack(files)).names;
  List<String> listed(PackNames names) => <String>[
    for (final List<String> files in names.files.values) ...files,
  ]..remove('dimensions/realm.json')..sort();
  List<String> found(PackNames names, String query) => names.search(query).expand((List<String> rank) => rank).toList()..sort();

  test('an object and its doors are one entry', () {
    final PackNames names = namesOf(<String, Object>{
      'objects/keep/hall.iob': _object,
      'doors/keep/hall.json': _doors,
      'doors/lost.json': _doors,
    });
    expect(listed(names), <String>['doors/lost.json', 'objects/keep/hall.iob']);
    expect(found(names, 'hall'), <String>['objects/keep/hall.iob']);
    expect(names.entryOf('doors/keep/hall.json'), 'objects/keep/hall.iob');
    expect(names.entryOf('objects/keep/hall.iob'), 'objects/keep/hall.iob');
    expect(names.entryOf('doors/lost.json'), 'doors/lost.json');
    expect(names.kindOf('doors/keep/hall.json'), PackKind.doors);
    expect(names.of('doors/keep/hall.json').full, 'Hall');
    expect(names.withParts(<String>['objects/keep/hall.iob']), <String>{'objects/keep/hall.iob', 'doors/keep/hall.json'});
    expect(names.withParts(<String>['doors/keep/hall.json']), <String>{'doors/keep/hall.json'});
  });

  test('an image belongs to the one image map that shows it', () {
    final Map<String, Object> files = <String, Object>{
      'images/land/hills.png': Uint8List(8),
      'images/spare.png': Uint8List(8),
      'image-maps/hills.json': <String, String>{'source': 'land/hills'},
    };
    final PackNames one = namesOf(files);
    expect(listed(one), <String>['image-maps/hills.json', 'images/spare.png']);
    expect(one.entryOf('images/land/hills.png'), 'image-maps/hills.json');
    expect(one.withParts(<String>['image-maps/hills.json']), hasLength(2));

    final PackNames two = namesOf(<String, Object>{...files, 'image-maps/more.json': <String, String>{'source': 'land/hills'}});
    expect(listed(two), contains('images/land/hills.png'));
    expect(two.withParts(<String>['image-maps/hills.json']), <String>{'image-maps/hills.json'});
  });

  test('a shared piece belongs to the one thing it places under its own name', () {
    final PackNames names = namesOf(<String, Object>{
      _house: _recipe,
      _piece: _place(<String>['procedural/buildings/ginger-house']),
      'snippet/layout-piece/sweet/lamps.json': _place(<String>['procedural/buildings/ginger-house']),
      'snippet/layout-piece/sweet/well.json': _place(<String>['well', 'procedural/buildings/ginger-house']),
      'objects/well.iob': _object,
    });
    expect(listed(names), <String>[
      'objects/well.iob', _house, 'snippet/layout-piece/sweet/lamps.json', 'snippet/layout-piece/sweet/well.json', //
    ]);
    expect(names.entryOf(_piece), _house);
    expect(names.withParts(<String>[_house]), <String>{_house, _piece});
  });

  test('a building belongs to the structure that is made of it and has its name', () {
    final Map<String, Object> files = <String, Object>{
      _house: _recipe,
      _piece: _place(<String>['procedural/buildings/ginger-house']),
      'structures/ginger-house.json': _layout(<Object>['snippet/layout-piece/sweet/ginger-house']),
    };
    final PackNames alone = namesOf(files);
    expect(listed(alone), <String>['structures/ginger-house.json']);
    expect(alone.entryOf(_piece), 'structures/ginger-house.json');
    expect(alone.withParts(<String>['structures/ginger-house.json']), <String>{'structures/ginger-house.json', _house, _piece});
    // The building without its structure is still a thing with a piece.
    expect(alone.withParts(<String>[_house]), <String>{_house, _piece});

    final PackNames shared = namesOf(<String, Object>{
      ...files,
      'structures/town.json': _layout(<Object>['snippet/layout-piece/sweet/ginger-house']),
    });
    expect(listed(shared), <String>[_house, 'structures/ginger-house.json', 'structures/town.json']);
  });

  test('the key of a part finds the entry that it belongs to', () {
    final PackNames names = namesOf(<String, Object>{
      'objects/keep/hall.iob': _object,
      'doors/keep/hall.json': _doors,
      'images/land/hills.png': Uint8List(8),
      'image-maps/world.json': <String, String>{'source': 'land/hills'},
      _house: _recipe,
      _piece: _place(<String>['procedural/buildings/ginger-house']),
      'structures/ginger-house.json': _layout(<Object>['snippet/layout-piece/sweet/ginger-house']),
    });
    for (final String key in <String>['doors/keep/hall', 'doors/keep/hall.json', 'keep/hall']) {
      expect(names.search(key).first, <String>['objects/keep/hall.iob'], reason: key);
    }
    for (final String key in <String>['procedural/buildings/ginger-house', 'snippet/layout-piece/sweet/ginger-house.json', 'sweet/ginger-house']) {
      expect(names.search(key), <List<String>>[<String>['structures/ginger-house.json'], for (int i = 0; i < 3; i++) <String>[]], reason: key);
    }
    expect(names.search('images/land/hills.png').first, <String>['image-maps/world.json']);
    expect(names.search('images/land/hills', PackKind.objects).expand((List<String> rank) => rank), isEmpty);
    // The words in the key of a part are among those of its entry.
    expect(names.search('hills').last, <String>['image-maps/world.json']);
  });

  test('a file goes with its parts, and nothing else does', () {
    final Pack pack = _pack(<String, Object>{
      for (final String key in const <String>['hall', 'hut']) ...<String, Object>{'objects/$key.iob': _object, 'doors/$key.json': _doors},
      'images/hills.png': Uint8List(8),
      'image-maps/hills.json': <String, String>{'source': 'hills'},
    });
    final ResourceIndex index = PackInspector(schemas).index(pack);
    Set<String> gone(List<String> files) => pack.files.keys.toSet().difference(index.without(files).files.keys.toSet());
    expect(gone(<String>['objects/hall.iob']), <String>{'objects/hall.iob', 'doors/hall.json'});
    expect(gone(<String>['doors/hall.json']), <String>{'doors/hall.json'});
    expect(gone(<String>['image-maps/hills.json', 'objects/hut.iob']), hasLength(4));
  });

  test('only the thing itself shows its picture on the lists', () {
    final Pack pack = _pack(<String, Object>{
      'objects/well.iob': _object,
      'objects/hut.iob': _object,
      _house: _recipe,
      _piece: _place(<String>['procedural/buildings/ginger-house']),
      'snippet/layout-piece/sweet/huts.json': _place(<String>['hut']),
      'snippet/object-placer/wells.json': _place(<String>['well']),
      'structures/ginger-house.json': _layout(<Object>['snippet/layout-piece/sweet/ginger-house']),
      'structures/camp.json': _layout(<Object>['snippet/layout-piece/sweet/huts']),
      'structures/village.json': _layout(<Object>['snippet/layout-piece/sweet/huts', _place(<String>['well'])]),
      'structures/plan.json': const <String, Object>{},
      // What the layout does to the look of its one object makes the picture its own.
      for (final (String key, Json look) in <(String, Json)>[
        ('dry', <String, dynamic>{'themes': <Object>[const <String, Object>{'materials': <Object>[]}]}),
        ('old', <String, dynamic>{'decay': .5}),
        ('walled', <String, dynamic>{'town': <String, dynamic>{'wall': <String, dynamic>{}}}),
        ('plain', <String, dynamic>{'themes': <Object>[]}),
      ])
        'structures/$key.json': <String, dynamic>{
          'layout': <String, dynamic>{...look, 'site': <String, dynamic>{'objects': <Json>[_place(<String>['hut'])]}},
        },
    });
    final ResourceIndex index = PackInspector(schemas).index(pack);
    expect(<String>[for (final String file in listed(index.names)) if (index.borrowsPicture(file)) file], <String>[
      'snippet/layout-piece/sweet/huts.json', 'snippet/object-placer/wells.json', 'structures/camp.json', 'structures/plain.json', //
    ]);
  });

  test('names that follow an edit know the parts like new ones', () {
    final PackInspector inspector = PackInspector(schemas);
    Pack pack = _pack(<String, Object>{
      'objects/hall.iob': _object,
      'objects/well.iob': _object,
      'objects/hut.iob': _object,
      'structures/village.json': _layout(<Object>[_place(<String>['well', 'hut'])]),
      'structures/camp.json': _layout(<Object>[]),
      'images/hills.png': Uint8List(8),
      'images/peaks.png': Uint8List(8),
      'image-maps/hills.json': <String, String>{'source': 'hills'},
      _house: _recipe,
      _piece: _place(<String>['procedural/buildings/ginger-house']),
      'structures/ginger-house.json': _layout(<Object>[]),
      'biomes/meadow.json': const <String, Object>{},
    });
    void edit(Map<String, Object?> changes) {
      pack = pack.edit(<String, Uint8List?>{
        for (final MapEntry<String, Object?> file in changes.entries)
          file.key: switch (file.value) { final Json document => encodeDocument(document), final Object? bytes => bytes as Uint8List? },
      });
      final PackNames names = inspector.index(pack).names, fresh = PackInspector(schemas).index(pack).names;
      expect(names.files, fresh.files, reason: '${changes.keys}');
      List<String> borrowed(ResourceIndex index) => pack.files.keys.where(index.borrowsPicture).toList();
      expect(borrowed(inspector.index(pack)), borrowed(PackInspector(schemas).index(pack)), reason: '${changes.keys}');
      expect(describe(inspector.index(pack)), describe(PackInspector(schemas).index(pack)), reason: '${changes.keys}');
    }

    inspector.index(pack).names;
    edit(<String, Object?>{'doors/hall.json': _doors});
    expect(inspector.index(pack).names.files, isNot(contains(PackKind.doors)));
    edit(<String, Object?>{'objects/hall.iob': null});
    expect(inspector.index(pack).names.files, contains(PackKind.doors));
    edit(<String, Object?>{'image-maps/hills.json': <String, dynamic>{'source': 'peaks'}});
    expect(inspector.index(pack).names.entryOf('images/peaks.png'), 'image-maps/hills.json');
    edit(<String, Object?>{'structures/ginger-house.json': _layout(<Object>['snippet/layout-piece/sweet/ginger-house'])});
    expect(inspector.index(pack).names.entryOf(_house), 'structures/ginger-house.json');
    edit(<String, Object?>{
      'biomes/meadow.json': <String, dynamic>{'objects': <Json>[_place(<String>['procedural/buildings/ginger-house'])]},
    });
    expect(inspector.index(pack).names.entryOf(_house), _house);
    // A structure has a picture of its own while it places more than one thing.
    for (final List<String> keys in <List<String>>[<String>['well'], <String>['well', 'hut'], <String>['hut']]) {
      edit(<String, Object?>{'structures/camp.json': _layout(<Object>[_place(keys)])});
      expect(inspector.index(pack).borrowsPicture('structures/camp.json'), keys.length == 1);
    }
  });
}
