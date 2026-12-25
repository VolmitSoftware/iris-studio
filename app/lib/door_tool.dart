part of 'studio.dart';

/// What the next click in the picture does. The last two take a block, the two before a side.
enum _DoorAim {
  choose, add, move, mark, remark;

  bool get onBlock => this == mark || this == remark;
}

/// What the views of one object remember about its doors and markers.
class _DoorState {
  String object = '';
  int? chosen, marker;
  bool shown = true, marks = true;
  _DoorAim aim = _DoorAim.choose;
  Model? _marked;
  Object? _key;

  bool get aims => aim != _DoorAim.choose;
  void stop() => aim = _DoorAim.choose;

  void choose({int? door, int? marker}) {
    stop();
    chosen = door;
    this.marker = marker;
  }

  void start(_DoorAim next) {
    aim = next;
    next.onBlock ? marks = true : shown = true;
  }

  _DoorState of(String file) {
    if (object != file) {
      object = file;
      choose();
    }
    return this;
  }

  /// [plain] with the doors and markers of [file] in it.
  Model marked(_Studio app, String file, Model plain) {
    of(file);
    final ObjectSize? size = sizeOf(app.pack, file);
    if (size == null) return plain;
    final List<ObjectDoor> doors = shown ? app.doorsOf(file) : const <ObjectDoor>[];
    final List<BlockMarker> markers = marks ? app.markersOf(file) : const <BlockMarker>[];
    final Object key = (
      plain,
      doors.map((ObjectDoor door) => '${door.written}').join(),
      markers.map((BlockMarker marker) => '${marker.block}').join(),
      chosen,
      marker, //
    );
    if (_key == key) return _marked!;
    _key = key;
    return _marked = markedBlocks(markedDoors(plain, size, doors, chosen: chosen), size, markers, app.pack.files[file]!, chosen: marker);
  }
}

/// The doors and markers of saved objects. Views show them, and Pack changes them.
extension _DoorTool on _Studio {
  List<ListedDoor> listedOf(String object) => listedDoors(pack, index.doorsIn(partnerOf(object)!)?.doors);
  List<ListedMarker> markedOf(String object) => listedMarkers(pack, index.doorsIn(partnerOf(object)!)?.markers);

  List<ObjectDoor> doorsOf(String object) => <ObjectDoor>[for (final ListedDoor listed in listedOf(object)) listed.door];
  List<BlockMarker> markersOf(String object) => <BlockMarker>[for (final ListedMarker listed in markedOf(object)) listed.marker];

  /// The Design tab of a file with doors.
  Widget doorDesign(double w, double h) {
    final String object = partnerOf(path)!;
    final String? problem = pack.files.containsKey(object) ? readObject(object) : 'Missing ${called(object)}';
    if (problem != null) return inset(hint(problem));
    return splitView(
      w,
      h,
      objectScene(h, object: object, tools: doorTools(object)),
      stack(<Widget>[
        heading(nameOf(path).title),
        doorList(object, edits: true),
        rule(),
        rowItem(
          'Open object',
          () => openResource(object, section: 'Design'),
          leading: filePicture(object, 32),
          text: nameOf(object).title,
          height: 40,
        ),
      ], gap: 7),
    );
  }

  /// The buttons over the picture of [object].
  List<Widget> doorTools(String object) {
    final _DoorState ui = doorUI.of(object);
    // A step back can take away what is being moved.
    if (ui.aim == _DoorAim.move && ui.chosen! >= listedOf(object).length || ui.aim == _DoorAim.remark && ui.marker! >= markedOf(object).length) ui.choose();
    if (side == Side.pack && ui.aims) {
      return <Widget>[
        label(ui.aim.onBlock ? 'Click a block' : 'Click a side', size: 12, bold: true),
        if (!ui.aim.onBlock)
          for (final String side in IrisEnums.DoorSide)
            tool(sideName(side), () => _aimed(object, _aimedDoor(object).on(side, sizeOf(pack, object)!))),
        tool('Cancel', () => setState(ui.stop)),
      ];
    }
    return <Widget>[
      if (listedOf(object).isNotEmpty) tool('Doors', () => setState(() => ui.shown = !ui.shown), active: ui.shown),
      if (markedOf(object).isNotEmpty) tool('Markers', () => setState(() => ui.marks = !ui.marks), active: ui.marks),
      if (side == Side.pack) ...<Widget>[
        tool('Add door', () => setState(() => ui.start(_DoorAim.add))),
        tool('Add marker', () => setState(() => ui.start(_DoorAim.mark))),
      ],
    ];
  }

  String sideName(String side) => words(side.toLowerCase());
  ObjectDoor _aimedDoor(String object) => doorUI.aim == _DoorAim.add ? const ObjectDoor() : doorsOf(object)[doorUI.chosen!];

  /// What a click in the picture of [object] does.
  _Aiming? doorAim(String object) => side != Side.pack && !doorUI.shown && !doorUI.marks ? null : (Sight sight, SliceBox? cut) {
    final _DoorState ui = doorUI.of(object);
    final ObjectSize size = sizeOf(pack, object)!;
    final Model whole = models.first;
    final Model model = cut == null
        ? whole
        : (Model()..voxels.addAll(whole.voxels.where((Voxel v) => cut.x.contains(v.x) && cut.y.contains(v.y) && cut.z.contains(v.z))));
    final bool places = side == Side.pack && ui.aims;
    if (places && !ui.aim.onBlock) {
      final ObjectDoor? place = doorwayAt(model, size, sight);
      if (place != null) _aimed(object, ui.aim == _DoorAim.add ? place : _aimedDoor(object).at(place).within(size));
      return;
    }
    final (int, int, int)? block = blockAt(model, size, sight);
    final int? marker = markerSeen(ui.marks ? markersOf(object) : const <BlockMarker>[], block);
    if (places) {
      if (block != null && (marker == null || marker == ui.marker)) _mark(object, block);
      if (marker != null && ui.aim == _DoorAim.mark) setState(() => ui.choose(marker: marker));
      return;
    }
    final int? door = ui.shown ? doorSeen(model, size, doorsOf(object), sight) : null;
    if ((door, marker) == (ui.chosen, ui.marker)) return;
    // An open doorway is in front of the block behind it.
    setState(() => door == null ? ui.choose(marker: marker) : ui.choose(door: door));
  };

  /// Puts the new or the moved door in its place.
  void _aimed(String object, ObjectDoor door) {
    if (doorUI.aim == _DoorAim.move) return putDoor(object, doorUI.chosen!, door);
    editObject(object, (List<dynamic> doors) => doors.add(door.written));
    setState(() => doorUI.choose(door: doorsOf(object).length - 1));
  }

  void putDoor(String object, int number, ObjectDoor door) {
    final ListedDoor listed = listedOf(object)[number];
    editObject(object, (List<dynamic> doors) => doors[listed.entry] = door.into(doors[listed.entry] as Json, listed.door));
  }

  /// Puts the new or the moved marker on [block]. A new one is like the last, and the first asks.
  void _mark(String object, (int, int, int) block) {
    final (int x, int y, int z) = block;
    final List<BlockMarker> markers = markersOf(object);
    if (doorUI.aim == _DoorAim.remark) {
      return putMarker(object, doorUI.marker!, markers[doorUI.marker!].changed(x: x, y: y, z: z));
    }
    void add(String key, [Pack? from]) {
      editObject(object, (List<dynamic> list) => list.add(BlockMarker(x: x, y: y, z: z, marker: key).written), list: markerType, from: from);
      setState(() => doorUI.choose(marker: markersOf(object).length - 1));
    }

    if (markers.lastOrNull case final BlockMarker last) return add(last.marker);
    pickChoice(
      'Choose ${typeNoun(markerType)}',
      '',
      widget.schemas.values.resource(markerType, index),
      add,
      other: createResource(type: markerType, linked: (Pack next, String key) => add(key, next)),
    );
  }

  void putMarker(String object, int number, BlockMarker marker, {Pack? from}) {
    final ListedMarker listed = markedOf(object)[number];
    editObject(
      object,
      (List<dynamic> markers) => markers[listed.entry] = marker.into(markers[listed.entry] as Json, listed.marker),
      list: markerType,
      from: from,
    );
  }

  /// Changes the doors of [object], or another [list] of the same file.
  void editObject(String object, void Function(List<dynamic> entries) edit, {String list = doorType, Pack? from}) {
    doorUI.stop();
    final Pack next;
    try {
      next = editDoors(from ?? pack, object, edit, list: list);
    } on FormatException catch (error) {
      return setState(() => message = error.message);
    }
    // The last entry takes the open file with it.
    final bool leaves = !next.files.containsKey(path);
    change(() => history!.edit(next));
    if (leaves) openResource(object, section: 'Design', remember: false);
  }

  /// The doors and markers of [object] by number, with the settings of the chosen one when [edits] is set.
  Widget doorList(String object, {bool edits = false}) => index.doorsIn(partnerOf(object)!) == null
      ? const SizedBox.shrink()
      : loadPart(_LaterPart.doors, 96, () => door_desk.drawDoors(this, object, edits: edits), key: ValueKey<String>('doors/$object'));
}
