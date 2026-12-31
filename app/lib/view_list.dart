/// What the sidebar lists: the places of Studio and the things of a pack, in one tree. This
/// knows nothing about how it looks.
library;

import 'pack_kinds.dart';

const String mapView = 'Map', regionView = '3D world', stylesView = 'Noise styles';

/// A row of the tree that is always there: a page, or the list of the things of one [kind].
class TreePlace {
  final String group, name, icon, key;
  final PackKind? kind;
  const TreePlace(this.group, this.name, this.icon, [this.key = '']) : kind = null;
  TreePlace._of(PackKind this.kind, this.key) : group = kind.group, name = kind.title, icon = kind.icon;
}

const Map<PackKind, String> _listKeys = <PackKind, String>{
  PackKind.images: 'I',
  PackKind.caves: 'C',
  PackKind.objects: 'O',
  PackKind.structures: 'J',
};

/// Every place in the order of the tree.
final List<TreePlace> treePlaces = <TreePlace>[
  const TreePlace('World', mapView, 'map', 'M'),
  const TreePlace('World', regionView, 'region-3d', '5'),
  for (final PackKind kind in PackKind.values) ...<TreePlace>[
    TreePlace._of(kind, _listKeys[kind] ?? ''),
    if (kind == PackKind.noise) const TreePlace('Land', stylesView, 'palettes', 'N'),
  ],
  for (final StudioPage page in irisPages) TreePlace('Iris', page.name, page.icon, page.key),
  for (final StudioPage page in projectPages) TreePlace('Project', page.name, page.icon, page.key),
];

TreePlace? placeNamed(String name) => treePlaces.where((TreePlace place) => place.name == name).firstOrNull;

/// One row of the tree.
sealed class TreeRow {
  const TreeRow();
}

/// The name over the places of one group, which can be folded away.
class TreeHeading extends TreeRow {
  final String text;
  final bool open;
  const TreeHeading(this.text, {required this.open});
}

/// A place. Its [count] is null when it is one page and not a list.
class TreeItem extends TreeRow {
  final TreePlace place;
  final int? count;
  final bool open;
  const TreeItem(this.place, this.count, {required this.open});
}

/// A thing on an open list.
class TreeFile extends TreeRow {
  final PackKind kind;
  final String file;
  const TreeFile(this.kind, this.file);
}

/// The rows of the tree. [listOf] has the things of a kind, or null for one that is no list,
/// and only the lists that are [open] show theirs. [shows] leaves places out, and a group
/// without places has no heading. Of a [folded] group only the heading is left.
List<TreeRow> treeRows(
  List<String>? Function(PackKind kind) listOf, {
  required bool Function(PackKind kind) open,
  required bool Function(TreePlace place) shows,
  Set<String> folded = const <String>{},
}) {
  final List<TreeRow> rows = <TreeRow>[];
  String group = '';
  for (final TreePlace place in treePlaces) {
    if (!shows(place)) continue;
    final bool away = folded.contains(place.group);
    if (group != place.group) rows.add(TreeHeading(group = place.group, open: !away));
    if (away) continue;
    final PackKind? kind = place.kind;
    final List<String>? files = kind == null ? null : listOf(kind);
    final bool unfolded = files != null && open(kind!);
    rows.add(TreeItem(place, files?.length, open: unfolded));
    if (unfolded) rows.addAll(files.map((String file) => TreeFile(kind, file)));
  }
  return rows;
}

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
  MapLayer('DECORATOR_LOAD', 'Decorator load', 'plant', 'F7', load: true),
  MapLayer('LAYER_LOAD', 'Layer load', 'palettes', 'F8', load: true),
];

MapLayer? layerNamed(String id) => studioLayers.where((MapLayer layer) => layer.id == id).firstOrNull;

/// A page of Studio that is no thing of the pack.
class StudioPage {
  final String name, icon, key;
  const StudioPage(this.name, this.icon, [this.key = '']);
}

const String checksPage = 'Iris checks',
    speedPage = 'Speed test',
    connectionPage = 'Connection',
    changesPage = 'Server changes',
    monitorPage = 'Monitor',
    agentPage = 'Agent access (MCP)';

/// What needs Iris to run, or somebody outside of Studio.
const List<StudioPage> irisPages = <StudioPage>[
  StudioPage(checksPage, 'checks', 'F9'),
  StudioPage(speedPage, 'speed'),
  StudioPage(connectionPage, 'connection'),
  StudioPage(changesPage, 'changes'),
  StudioPage(monitorPage, 'monitor'),
  StudioPage(agentPage, 'agent'),
];

const String overviewPage = 'Overview', historyPage = 'History', linkedPage = 'Linked folder', exportPage = 'Export';

/// What is about the project as a whole.
const List<StudioPage> projectPages = <StudioPage>[
  StudioPage(overviewPage, 'overview'),
  StudioPage(historyPage, 'history'),
  StudioPage(linkedPage, 'folder'),
  StudioPage(exportPage, 'export'),
];

/// The name that opens [layer] from outside, where a list can have the same name.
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
