import 'package:iris_studio/pack_kinds.dart';
import 'package:iris_studio/preview_map.dart' show mapLayers;
import 'package:iris_studio/view_list.dart';
import 'package:test/test.dart';

void main() {
  test('the map has every layer of Iris once', () {
    expect(studioLayers.map((MapLayer layer) => layer.id).toSet(), mapLayers.values.toSet());
    expect(studioLayers, hasLength(mapLayers.length));
  });

  test('no two places or layers share a key or a name that opens them', () {
    final List<String> keys = <String>[
      for (final TreePlace place in treePlaces)
        if (place.key.isNotEmpty) place.key,
      for (final MapLayer layer in studioLayers) layer.key,
    ];
    expect(keys.toSet(), hasLength(keys.length));
    // The keys of the map.
    expect(keys.toSet().intersection(<String>{'G', 'S', 'B', 'W', 'R'}), isEmpty);
    final List<String> names = <String>[
      for (final TreePlace place in treePlaces) place.name,
      for (final MapLayer layer in studioLayers) layerTitle(layer),
    ];
    expect(names.toSet(), hasLength(names.length));
  });

  test('every kind has one place, and the places of a group stand together', () {
    expect(treePlaces.map((TreePlace place) => place.kind).nonNulls, PackKind.values);
    final List<String> groups = <String>[];
    for (final TreePlace place in treePlaces) {
      if (groups.isEmpty || groups.last != place.group) groups.add(place.group);
    }
    expect(groups, <String>['World', 'Land', 'Nature', 'Builds', 'Life', 'Shared', 'Iris', 'Project']);
    expect(placeNamed('Caves')?.kind, PackKind.caves);
    expect(placeNamed(stylesView)?.kind, isNull);
    expect(placeNamed('Views'), isNull);
  });

  final Map<PackKind, List<String>> pack = <PackKind, List<String>>{
    PackKind.trees: <String>['objects/trees/oak.iob', 'procedural/trees/ash.json'],
    PackKind.caves: <String>['caves/hall.json'],
  };
  List<String> lines(List<TreeRow> rows) => <String>[
    for (final TreeRow row in rows)
      switch (row) {
        TreeHeading(:final String text, :final bool open) => '$text${open ? '' : ' folded'}',
        TreeItem(:final TreePlace place, :final int? count, :final bool open) =>
          '  ${place.name}${count == null ? '' : ' $count'}${open ? ' open' : ''}',
        TreeFile(:final String file) => '    $file',
      },
  ];
  List<String>? listOf(PackKind kind) => kind == PackKind.water ? null : pack[kind] ?? const <String>[];
  const Set<String> shown = <String>{'Water', 'Caves', 'Trees', 'Plants and rocks', 'Overview'};
  bool shows(TreePlace place) => shown.contains(place.name);

  test('only the open list shows its things, under its place', () {
    expect(lines(treeRows(listOf, open: (PackKind kind) => kind == PackKind.trees, shows: shows)), <String>[
      'Land',
      '  Water',
      '  Caves 1',
      'Nature',
      '  Trees 2 open',
      '    objects/trees/oak.iob',
      '    procedural/trees/ash.json',
      '  Plants and rocks 0',
      'Project',
      '  Overview',
    ]);
  });

  test('a folded group keeps its heading only, and one page is no list', () {
    expect(lines(treeRows(listOf, open: (PackKind kind) => true, shows: shows, folded: const <String>{'Nature'})), <String>[
      'Land',
      '  Water',
      '  Caves 1 open',
      '    caves/hall.json',
      'Nature folded',
      'Project',
      '  Overview',
    ]);
  });

  test('a group without places has no heading', () {
    expect(treeRows(listOf, open: (PackKind kind) => true, shows: (TreePlace place) => false), isEmpty);
  });

  test('a list shows the things of open kinds under their headings', () {
    final Map<PackKind, List<String>> things = <PackKind, List<String>>{
      PackKind.trees: <String>['objects/trees/oak.iob'],
      PackKind.objects: <String>['procedural/a.json', 'procedural/b.json'],
      PackKind.parts: <String>[],
    };
    final List<ThingRow> rows = thingRows(things, (PackKind kind) => kind == PackKind.objects);
    expect(rows.map((ThingRow row) => row.file ?? '${row.kind.title} ${row.count}'), <String>[
      'Trees 1',
      'Objects 2',
      'procedural/a.json',
      'procedural/b.json',
    ]);
  });

  test('a list with a single kind needs no heading', () {
    final List<ThingRow> rows = thingRows(<PackKind, List<String>>{
      PackKind.caves: <String>['caves/a.json'],
    }, (PackKind kind) => false);
    expect(rows.single.file, 'caves/a.json');
  });
}
