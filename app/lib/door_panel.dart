part of 'studio.dart';

Widget drawDoors(State<Studio> studio, String object, {required bool edits}) => (studio as _Studio)._doorPanel(object, edits);

extension _DoorPanel on _Studio {
  Widget _doorPanel(String object, bool edits) {
    final ObjectSize? size = sizeOf(pack, object);
    if (size == null) return const SizedBox.shrink();
    final _DoorState ui = doorUI.of(object);
    final List<ListedDoor> doors = listedOf(object);
    final List<ListedMarker> markers = markedOf(object);
    final Map<int, String> unfit = doorProblems(<ObjectDoor>[for (final ListedDoor each in doors) each.door], size),
        misplaced = markerProblems(<BlockMarker>[for (final ListedMarker each in markers) each.marker], size, pack.files[object]!);
    return stack(<Widget>[
      if (doors.isNotEmpty) group('Doors'),
      for (final (int i, ListedDoor listed) in doors.indexed)
        _placeRow(
          'Door ${i + 1}',
          '${i + 1}  ·  ${sideName(listed.door.side)}  ·  ${listed.door.width} × ${listed.door.height}',
          _kindsOf(listed.door),
          active: ui.chosen == i,
          choose: () => ui.choose(door: ui.chosen == i ? null : i),
          problem: unfit[i],
          fields: edits ? () => _doorFields(object, i, listed, size) : null,
        ),
      if (markers.isNotEmpty) group('Markers'),
      for (final (int i, ListedMarker listed) in markers.indexed)
        _placeRow(
          'Marker ${i + 1}',
          '${i + 1}  ·  ${_markerName(listed.marker)}',
          '${listed.marker.x}, ${listed.marker.y}, ${listed.marker.z}',
          active: ui.marker == i,
          choose: () => ui.choose(marker: ui.marker == i ? null : i),
          problem: misplaced[i],
          fields: edits ? () => _markerFields(object, i, listed) : null,
        ),
    ], gap: 2);
  }

  String _kindsOf(ObjectDoor door) =>
      door.leadsTo.isEmpty ? door.kind : '${door.kind}  ›  ${door.exits.isEmpty ? 'Nothing' : door.exits.join(', ')}';

  String _markerName(BlockMarker marker) => switch (targetPath(markerType, marker.marker)) {
    final String file when pack.files.containsKey(file) => nameOf(file).title,
    _ => marker.marker,
  };

  Widget _placeRow(
    String name,
    String text,
    String detail, {
    required bool active,
    required void Function() choose,
    String? problem,
    Widget Function()? fields,
  }) => stack(<Widget>[
    rowItem(
      name,
      () => setState(choose),
      text: text,
      active: active,
      trailing: Container(
        constraints: const BoxConstraints(maxWidth: 140),
        child: label(detail, size: 11, muted: true),
      ),
    ),
    if (problem != null) inset(label(capital(problem), size: 12, color: paint.problem, wrap: true), x: 8, y: 0),
    if (active && fields != null) inset(fields(), x: 8, y: 4),
  ], gap: 1);

  Widget _whole(String name, String title, int value, void Function(int value) put, [({num min, num max})? range]) => Expanded(
    child: inspectorField(
      '$name ${title.toLowerCase()}',
      value,
      (dynamic to) => put(to as int),
      title: title,
      min: range?.min,
      max: range?.max,
      inline: false,
    ),
  );

  Widget _move(_DoorAim aim) => tool(
    'Move',
    () => setState(() => doorUI.aim == aim ? doorUI.stop() : doorUI.start(aim)),
    active: doorUI.aim == aim,
  );

  Widget _doorFields(String object, int number, ListedDoor listed, ObjectSize size) {
    final ObjectDoor door = listed.door;
    final String name = 'Door ${number + 1}';
    void put(ObjectDoor next) => putDoor(object, number, next);
    return stack(<Widget>[
      bar(<Widget>[
        for (final String side in IrisEnums.DoorSide)
          tool(sideName(side), side == door.side ? () {} : () => put(door.on(side, size)), active: side == door.side, height: 24, padding: 6),
      ], gap: 3),
      Row(spacing: 6, children: <Widget>[
        _whole(name, 'X', door.x, (int x) => put(door.changed(x: x))),
        _whole(name, 'Y', door.y, (int y) => put(door.changed(y: y))),
        _whole(name, 'Z', door.z, (int z) => put(door.changed(z: z))),
      ]),
      Row(spacing: 6, children: <Widget>[
        _whole(name, 'Width', door.width, (int width) => put(door.changed(width: width)), IrisObjectDoor.widthRange),
        _whole(name, door.flat ? 'Length' : 'Height', door.height, (int height) => put(door.changed(height: height)), IrisObjectDoor.heightRange),
        Expanded(
          child: inspectorField('$name kind', door.kind, (dynamic kind) => put(door.changed(kind: '$kind')), title: 'Kind', inline: false),
        ),
      ]),
      label('Leads to', size: 12, muted: true),
      bar(<Widget>[
        tool('Own kind', () => put(door.changed(leadsTo: const <String>[])), active: door.leadsTo.isEmpty, height: 24, padding: 6),
        tool('Nothing', () => put(door.changed(leadsTo: const <String>[nowhereKind])),
            active: door.leadsTo.isNotEmpty && door.exits.isEmpty, height: 24, padding: 6),
        for (final String kind in door.exits)
          if (door.leadsTo.isNotEmpty)
            _Press(
              'Remove $kind',
              () => put(door.changed(leadsTo: <String>[...door.exits]..remove(kind))),
              active: true,
              height: 24,
              padding: 6,
              child: Row(mainAxisSize: MainAxisSize.min, spacing: 4, children: <Widget>[label(kind, size: 13), ArcaneIcon.x(size: IconSize.xs)]),
            ),
        tool('Add kind', () => _addKind(door, put), height: 24, padding: 6),
      ], gap: 3),
      if (door.flat) _switch(label: 'Turns freely', value: door.turns, onChanged: (bool turns) => put(door.changed(turns: turns))),
      _switch(label: 'Cuts an opening', value: door.cuts, onChanged: (bool cuts) => put(door.changed(cuts: cuts))),
      bar(<Widget>[
        _move(_DoorAim.move),
        action('Delete door', () => _deletePlace(object, listed.entry, doorType), quiet: true),
      ]),
    ], gap: 6);
  }

  /// Offers the kinds of all doors of the pack. Others can be typed.
  void _addKind(ObjectDoor door, void Function(ObjectDoor) put) {
    final List<String> own = door.leadsTo.isEmpty ? const <String>[] : door.exits;
    final Set<String> kinds = <String>{
      for (final String file in index.byType[doorType] ?? const <String>[])
        for (final ListedDoor listed in listedDoors(pack, index.doorsIn(file)?.doors)) ...<String>[listed.door.kind, ...listed.door.exits],
    }..removeAll(own);
    pickChoice(
      'Leads to',
      '',
      Choices.values(kinds.toList()..sort(), open: true),
      (String kind) => put(door.changed(leadsTo: kind == nowhereKind ? const <String>[nowhereKind] : <String>{...own, kind}.toList())),
    );
  }

  Widget _markerFields(String object, int number, ListedMarker listed) {
    final BlockMarker marker = listed.marker;
    final String name = 'Marker ${number + 1}';
    final String? file = targetPath(markerType, marker.marker);
    void put(BlockMarker next) => putMarker(object, number, next);
    return stack(<Widget>[
      Row(spacing: 2, children: <Widget>[
        Expanded(
          child: choiceRow(
            name.toLowerCase(),
            marker.marker,
            widget.schemas.values.resource(markerType, index),
            (String key) => put(marker.changed(marker: key)),
            title: 'Marker',
            placeholder: 'Choose',
            other: createResource(
              type: markerType,
              linked: (Pack next, String key) => putMarker(object, number, marker.changed(marker: key), from: next),
            ),
          ),
        ),
        if (file != null && pack.files.containsKey(file))
          tool('Open ${called(file)}', () => openResource(file), icon: ArcaneIcon.externalLink),
      ]),
      Row(spacing: 6, children: <Widget>[
        _whole(name, 'X', marker.x, (int x) => put(marker.changed(x: x))),
        _whole(name, 'Y', marker.y, (int y) => put(marker.changed(y: y))),
        _whole(name, 'Z', marker.z, (int z) => put(marker.changed(z: z))),
      ]),
      bar(<Widget>[
        _move(_DoorAim.remark),
        action('Delete marker', () => _deletePlace(object, listed.entry, markerType), quiet: true),
      ]),
    ], gap: 6);
  }

  void _deletePlace(String object, int entry, String list) {
    doorUI.choose();
    editObject(object, (List<dynamic> entries) => entries.removeAt(entry), list: list);
  }
}
