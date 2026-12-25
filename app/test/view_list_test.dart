import 'package:iris_studio/pack_kinds.dart';
import 'package:iris_studio/preview_map.dart' show mapLayers;
import 'package:iris_studio/view_list.dart';
import 'package:test/test.dart';

void main() {
  test('the map has every layer of Iris once', () {
    expect(studioLayers.map((MapLayer layer) => layer.id).toSet(), mapLayers.values.toSet());
    expect(studioLayers, hasLength(mapLayers.length));
  });

  test('no two views, layers or pages share a key or a name that opens them', () {
    final List<String> keys = <String>[
      for (final StudioView view in studioViews) view.key,
      for (final MapLayer layer in studioLayers) layer.key,
      for (final IrisPage page in irisPages)
        if (page.key.isNotEmpty) page.key,
    ];
    expect(keys.toSet(), hasLength(keys.length));
    // The keys of the map, of Edit in Pack and of Show in Views.
    expect(keys.toSet().intersection(<String>{'G', 'S', 'B', 'W', 'R', 'E', 'V'}), isEmpty);
    final List<String> names = <String>[
      for (final StudioView view in studioViews) view.name,
      for (final MapLayer layer in studioLayers) layerTitle(layer),
      for (final IrisPage page in irisPages) page.name,
    ];
    expect(names.toSet(), hasLength(names.length));
  });

  test('a thing is seen in the view of its type', () {
    expect(viewOf('dimensions/overworld.json')?.name, mapView);
    expect(viewOf('regions/frozen.json')?.name, mapView);
    expect(viewOf('biomes/frozen/peaks.json')?.name, 'Materials');
    expect(viewOf('snippet/palette/stone.json')?.name, 'Materials');
    expect(viewOf('caves/ice.json')?.name, cavesView);
    expect(viewOf('snippet/cave-profile/ice.json')?.name, cavesView);
    expect(viewOf('generators/hills.json')?.name, noiseView);
    expect(viewOf('images/world.png')?.name, 'Image maps');
    expect(viewOf('objects/trees/oak.iob')?.name, 'Objects');
    expect(viewOf('procedural/oak.json')?.name, 'Objects');
    expect(viewOf('structures/castle.json')?.name, 'Structures');
    expect(viewOf('jigsaw-pools/castle.json')?.name, 'Structures');
    for (final String file in <String>['loot/chest.json', 'entities/pig.json', 'mods/ores.json', 'snippet/decorator/moss.json', 'objects/spire.iob.bak']) {
      expect(viewOf(file), isNull, reason: file);
    }
  });

  test('a list shows the things of open kinds under their headings', () {
    final Map<PackKind, List<String>> things = <PackKind, List<String>>{
      PackKind.trees: <String>['objects/trees/oak.iob'],
      PackKind.recipes: <String>['procedural/a.json', 'procedural/b.json'],
      PackKind.parts: <String>[],
    };
    final List<ThingRow> rows = thingRows(things, (PackKind kind) => kind == PackKind.recipes);
    expect(rows.map((ThingRow row) => row.file ?? '${row.kind.title} ${row.count}'), <String>[
      'Trees 1',
      'Recipes 2',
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
