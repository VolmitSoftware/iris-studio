/// What Studio can show, and where each thing of a pack is seen. This knows nothing about
/// how it looks.
library;

import 'pack_kinds.dart';
import 'pack_paths.dart' show isResource;
import 'schema.dart';

/// The sides of the sidebar.
enum Side {
  views('Views'),
  pack('Pack'),
  iris('Iris');

  final String title;
  const Side(this.title);
}

class StudioView {
  final String group, name, icon, key;

  /// The types of the files it shows one at a time. A view of the world has none.
  final List<String> types;
  const StudioView(this.group, this.name, this.icon, this.key, [this.types = const <String>[]]);

  bool shows(String file) => isResource(file) && types.contains(Schemas.forPath(file));
}

const String mapView = 'Map', regionView = '3D world', cavesView = 'Caves', noiseView = 'Noise atlas';

const List<StudioView> studioViews = <StudioView>[
  StudioView('World', mapView, 'biomes', 'M'),
  StudioView('World', regionView, 'world-3d', '5'),
  StudioView('World', cavesView, 'caves', 'C', <String>['caves', 'snippet/cave-profile', 'snippet/cave-field-module']),
  StudioView('Shapes', noiseView, 'noise', 'N', <String>['generators', 'expressions']),
  StudioView('Shapes', 'Image maps', 'image-maps', 'I', <String>['image-maps', 'images']),
  StudioView('Blocks', 'Materials', 'palettes', 'P', <String>['biomes', 'dimensions', 'snippet/biome-palette', 'snippet/palette']),
  StudioView('Blocks', 'Objects', 'objects', 'O', <String>['objects', 'procedural']),
  StudioView('Buildings', 'Structures', 'procedural', 'J', <String>['structures', 'jigsaw-pieces', 'jigsaw-pools']),
];

StudioView? viewNamed(String name) => studioViews.where((StudioView view) => view.name == name).firstOrNull;

/// The view that shows [file], or null for a thing that has no picture of its own.
StudioView? viewOf(String file) => switch (Schemas.forPath(file)) {
  'dimensions' || 'regions' when isResource(file) => viewNamed(mapView),
  _ => studioViews.where((StudioView view) => view.shows(file)).firstOrNull,
};

/// One way to draw the map.
class MapLayer {
  final String id, name, icon, key;

  /// Whether it shows what a biome costs, not what the world is.
  final bool load;
  const MapLayer(this.id, this.name, this.icon, this.key, {this.load = false});
}

const List<MapLayer> studioLayers = <MapLayer>[
  MapLayer('BIOME', 'Biomes', 'biomes', '1'),
  MapLayer('REGION', 'Regions', 'regions', '2'),
  MapLayer('HEIGHT', 'Height', 'height', '3'),
  MapLayer('RIVER', 'Rivers', 'rivers', '4'),
  MapLayer('BIOME_LAND', 'Land', 'land-biomes', '6'),
  MapLayer('BIOME_SEA', 'Sea', 'sea-biomes', '7'),
  MapLayer('CAVE_LAND', 'Caves', 'caves', '8'),
  MapLayer('OBJECT_LOAD', 'Object load', 'objects', 'F6', load: true),
  MapLayer('DECORATOR_LOAD', 'Decorator load', 'land-biomes', 'F7', load: true),
  MapLayer('LAYER_LOAD', 'Layer load', 'palettes', 'F8', load: true),
];

MapLayer? layerNamed(String id) => studioLayers.where((MapLayer layer) => layer.id == id).firstOrNull;

/// What needs Iris to run, or a server to answer.
class IrisPage {
  final String group, name, icon, key;
  const IrisPage(this.group, this.name, this.icon, [this.key = '']);
}

const String connectionPage = 'Connection', changesPage = 'Server changes', monitorPage = 'Monitor';

const List<IrisPage> irisPages = <IrisPage>[
  IrisPage('Generate', 'Iris checks', 'world-3d'),
  IrisPage('Generate', 'Pregeneration', 'height', 'F9'),
  IrisPage('Connect', connectionPage, 'file'),
  IrisPage('Connect', changesPage, 'file'),
  IrisPage('Connect', monitorPage, 'profiler'),
];

/// The name that opens [layer] from outside, where a view can have the same name.
String layerTitle(MapLayer layer) => '$mapView: ${layer.name}';

/// The heading of a kind in a list of things, or one of them.
typedef ThingRow = ({PackKind kind, int count, bool open, String? file});

/// The rows of a list that shows [things] under their kinds. Only the [open] kinds list theirs.
List<ThingRow> thingRows(Map<PackKind, List<String>> things, bool Function(PackKind kind) open) => <ThingRow>[
  for (final MapEntry<PackKind, List<String>> group in things.entries)
    if (group.value.isNotEmpty) ...<ThingRow>[
      if (things.length > 1) (kind: group.key, count: group.value.length, open: open(group.key), file: null),
      if (things.length < 2 || open(group.key))
        for (final String file in group.value) (kind: group.key, count: 0, open: true, file: file),
    ],
];
