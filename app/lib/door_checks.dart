part of 'resources.dart';

/// The link of an object to the file with its doors. The key makes it, not a setting.
Iterable<Link> _doorLink(Pack pack, String path) sync* {
  if (!path.startsWith('objects/') || !pack.files.containsKey(path)) return;
  if (partnerOf(path) case final String doors when pack.files.containsKey(doors)) {
    yield Link(path, doors, doorType, loadKey(doors), const <dynamic>[doorType]);
  }
}

/// The doors and markers that Iris refuses. It checks all of them, also those of objects that
/// nothing places.
Map<String, SettingLocation> _doorErrors(Pack pack, PackPaths paths, Map<String, ResourceFacts> facts) {
  final Map<String, SettingLocation> problems = <String, SettingLocation>{};
  void report(String path, List<dynamic> trail, String text) =>
      problems['$path  /  ${trail.isEmpty ? '' : '${trailLabel(trail)}   '}$text'] = (file: path, trail: trail);

  for (final String path in paths.byType[doorType] ?? const <String>[]) {
    final DoorFile? written = facts[path]?.doors;
    if (written == null) continue;
    final String object = partnerOf(path)!;
    if (!pack.files.containsKey(object)) {
      report(path, const <dynamic>[], 'needs $object');
      continue;
    }
    final List<ListedDoor> doors = listedDoors(pack, written.doors);
    final List<ListedMarker> markers = listedMarkers(pack, written.markers);
    if (sizeOf(pack, object) case final ObjectSize size) {
      doorProblems(<ObjectDoor>[for (final ListedDoor door in doors) door.door], size).forEach((int door, String text) {
        report(path, <dynamic>[doorType, doors[door].entry], text);
      });
      if (!isObjectFile(pack.files[object]!)) continue;
      markerProblems(<BlockMarker>[for (final ListedMarker each in markers) each.marker], size, pack.files[object]!).forEach((int marker, String text) {
        report(path, <dynamic>[markerType, markers[marker].entry], text);
      });
    }
  }
  return problems;
}

typedef _PlacedPiece = ({String list, int entry, int place, String key, Json piece, List<ObjectDoor> doors});

/// The saved objects that a [list] of [layout] places, also through snippets, with their doors.
Iterable<_PlacedPiece> _placedIn(Pack pack, Map<String, ResourceFacts> facts, Json layout, String list) sync* {
  if (layout[list] case final List<dynamic> entries) {
    for (final (int entry, Object? written) in entries.indexed) {
      for (final Json piece in snippetEntries(pack, 'snippet/layout-piece', written)) {
        if (piece['place'] case final List<dynamic> keys) {
          for (final (int place, Object? key) in keys.indexed) {
            final String? file = key is String ? targetPath('objects', key) : null;
            if (file == null || !file.endsWith('.iob') || !pack.files.containsKey(file)) continue;
            yield (
              list: list, entry: entry, place: place, key: key as String, piece: piece,
              doors: <ObjectDoor>[for (final ListedDoor door in listedDoors(pack, facts[partnerOf(file)]?.doors?.doors)) door.door], //
            );
          }
        }
      }
    }
  }
}

/// Whether the objects of an assembly have the doors they need. The rules are those of Iris,
/// see AssemblyCheck.
class _AssemblyCheck {
  final Pack pack;
  final Map<String, ResourceFacts> facts;
  final Json assembly;
  final void Function(List<dynamic> trail, String text) report;

  _AssemblyCheck(this.pack, this.facts, this.assembly, this.report) {
    final Map<String, List<_PlacedPiece>> lists = <String, List<_PlacedPiece>>{
      for (final String list in const <String>['start', 'pieces', 'caps']) list: _placedIn(pack, facts, assembly, list).toList(),
    };
    final List<_PlacedPiece> next = <_PlacedPiece>[...lists['pieces']!, ...lists['caps']!];
    final List<ObjectDoor> ways = <ObjectDoor>[for (final _PlacedPiece piece in next) ...piece.doors];
    for (final _PlacedPiece piece in <_PlacedPiece>[...lists['start']!, ...next]) {
      final List<dynamic> trail = <dynamic>[piece.list, piece.entry, 'place', piece.place];
      if (piece.doors.isEmpty && (piece.list != 'start' || lists['pieces']!.isNotEmpty)) {
        report(trail, '${piece.key} has no doors');
      }
      if (flagOr(piece.piece['followGround'], IrisLayoutPiece.followGround)) _follower(piece, trail);
      if (piece.list == 'caps' || lists['pieces']!.isEmpty) continue;
      for (final (int i, ObjectDoor door) in piece.doors.indexed) {
        // Iris lets a door that leads to its own kind end anywhere.
        if (door.exits.every((String kind) => kind == door.kind) || ways.any(door.joins)) continue;
        report(trail, 'door ${i + 1} of ${piece.key} leads to ${door.exits.join(' or ')}, and no piece or cap has a door of that kind and size');
      }
    }
    // Without a draw a range gives its middle, which is 0 only when nothing is asked.
    if (recipeValue(assembly['openCorners'], 1, fallback: IrisAssemblyLayout.openCorners) > 0 && lists['start']!.isNotEmpty && lists['start']!.every(_onSurface)) {
      report(const <dynamic>['openCorners'], 'needs a start under the ground');
    }
  }

  bool _onSurface(_PlacedPiece piece) =>
      !flagOr(assembly['buried'], IrisAssemblyLayout.buried) || (piece.piece['sink'] is num ? piece.piece['sink'] as num : IrisLayoutPiece.sink) > 0;

  void _follower(_PlacedPiece piece, List<dynamic> trail) {
    if (piece.place == 0 && !_onSurface(piece)) {
      report(<dynamic>[piece.list, piece.entry, 'followGround'], 'needs a sink of at least 1 in a buried assembly');
    }
    if (piece.doors.any((ObjectDoor door) => door.flat)) {
      report(trail, '${piece.key} has a door in its top or bottom and cannot follow the ground');
    }
  }
}

extension Partners on ResourceIndex {
  /// What the file with doors at [path] lists.
  DoorFile? doorsIn(String path) => _facts[path]?.doors;

  /// The object or the doors that share the key of [path], when the pack has them.
  String? partnerIn(String path) => switch (partnerOf(path)) {
    final String partner when pack.files.containsKey(partner) => partner,
    _ => null,
  };
}
