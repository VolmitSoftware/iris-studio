part of 'studio.dart';

enum _DoorAim { choose, add, move }

/// What the views of one object remember about its doors.
class _DoorState {
  String object = '';
  int? chosen;
  bool shown = true;
  _DoorAim aim = _DoorAim.choose;
  Model? _marked;
  Object? _key;

  /// Whether the next click on a wall gets a door.
  bool get aims => aim != _DoorAim.choose;
  void stop() => aim = _DoorAim.choose;

  _DoorState of(String file) {
    if (object != file) {
      object = file;
      chosen = null;
      stop();
    }
    return this;
  }

  /// [plain] with the doors of [file] in it.
  Model marked(_Studio app, String file, Model plain) {
    of(file);
    final ObjectSize? size = sizeOf(app.pack, file);
    if (!shown || size == null) return plain;
    final List<ObjectDoor> doors = app.doorsOf(file);
    final Object key = (plain, doors.map((ObjectDoor door) => '${door.written}').join(), chosen);
    if (_key == key) return _marked!;
    _key = key;
    return _marked = markedDoors(plain, size, doors, chosen: chosen);
  }
}

/// The doors of saved objects. Views show them, and Pack changes them.
extension _DoorTool on _Studio {
  List<ListedDoor> listedOf(String object) => switch (index.doorsIn(partnerOf(object)!)) {
    final List<dynamic> written => listedDoors(pack, written),
    null => const <ListedDoor>[],
  };

  List<ObjectDoor> doorsOf(String object) => <ObjectDoor>[for (final ListedDoor listed in listedOf(object)) listed.door];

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
        doorEditor(object),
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
    if (side == Side.pack && ui.aims) {
      return <Widget>[
        label('Click a wall', size: 12, bold: true),
        for (final String wall in IrisEnums.DoorSide)
          tool(_wallName(wall), () => _aimed(object, ui.aim == _DoorAim.add ? const ObjectDoor().on(wall, sizeOf(pack, object)!) : _chosenDoor(object)!.on(wall, sizeOf(pack, object)!))),
        tool('Cancel', () => setState(ui.stop)),
      ];
    }
    return <Widget>[
      if (listedOf(object).isNotEmpty) tool('Doors', () => setState(() => ui.shown = !ui.shown), active: ui.shown),
      if (side == Side.pack)
        tool('Add door', () => setState(() => ui
          ..shown = true
          ..aim = _DoorAim.add)),
    ];
  }

  String _wallName(String side) => words(side.toLowerCase());
  ObjectDoor? _chosenDoor(String object) => doorsOf(object).elementAtOrNull(doorUI.chosen ?? -1);

  /// What a click in the picture of [object] does.
  _Aiming? doorAim(String object) => side != Side.pack && !doorUI.shown ? null : (Sight sight, SliceBox? cut) {
    final _DoorState ui = doorUI.of(object);
    final ObjectSize size = sizeOf(pack, object)!;
    final Model whole = models.first;
    final Model model = cut == null
        ? whole
        : (Model()..voxels.addAll(whole.voxels.where((Voxel v) => cut.x.contains(v.x) && cut.y.contains(v.y) && cut.z.contains(v.z))));
    if (side != Side.pack || !ui.aims) {
      final int? door = ui.shown ? doorSeen(model, size, doorsOf(object), sight) : null;
      if (door != ui.chosen) setState(() => ui.chosen = door);
      return;
    }
    final ObjectDoor? place = doorwayAt(model, size, sight);
    if (place == null) return;
    _aimed(object, ui.aim == _DoorAim.add ? place : _chosenDoor(object)!.at(place).within(size));
  };

  /// Puts the new or the moved door in its place.
  void _aimed(String object, ObjectDoor door) {
    final _DoorState ui = doorUI;
    final bool added = ui.aim == _DoorAim.add;
    if (!added) return _putDoor(object, ui.chosen!, door);
    _editDoors(object, (List<dynamic> doors) => doors.add(door.written));
    setState(() => ui.chosen = doorsOf(object).length - 1);
  }

  void _putDoor(String object, int number, ObjectDoor door) {
    final ListedDoor listed = listedOf(object)[number];
    _editDoors(object, (List<dynamic> doors) => doors[listed.entry] = door.into(doors[listed.entry] as Json, listed.door));
  }

  void _editDoors(String object, void Function(List<dynamic> doors) edit) {
    doorUI.stop();
    final Pack next;
    try {
      next = editDoors(pack, object, edit);
    } on FormatException catch (error) {
      return setState(() => message = error.message);
    }
    // The last door takes the open file with it.
    final bool leaves = !next.files.containsKey(path);
    change(() => history!.edit(next));
    if (leaves) openResource(object, section: 'Design', remember: false);
  }

  Widget _doorRow(String object, int number, ListedDoor listed, String? problem) {
    final ObjectDoor door = listed.door;
    final bool active = doorUI.chosen == number;
    return stack(<Widget>[
      rowItem(
        'Door ${number + 1}',
        () => setState(() => doorUI
          ..stop()
          ..chosen = active ? null : number),
        text: '${number + 1}  ·  ${_wallName(door.side)}  ·  ${door.width} × ${door.height}',
        active: active,
        trailing: label(door.kind, size: 11, muted: true),
      ),
      if (problem != null) inset(label(capital(problem), size: 12, color: paint.problem, wrap: true), x: 8, y: 0),
    ], gap: 1);
  }

  Widget doorList(String object, {Widget Function(int number, ListedDoor listed)? editor}) {
    final List<ListedDoor> doors = listedOf(object);
    if (doors.isEmpty) return const SizedBox.shrink();
    final Map<int, String> problems = doorProblems(<ObjectDoor>[for (final ListedDoor each in doors) each.door], sizeOf(pack, object)!);
    final int? chosen = doorUI.of(object).chosen;
    return stack(<Widget>[
      group('Doors'),
      for (final (int i, ListedDoor listed) in doors.indexed) ...<Widget>[
        _doorRow(object, i, listed, problems[i]),
        if (i == chosen && editor != null) inset(editor(i, listed), x: 8, y: 4),
      ],
    ], gap: 2);
  }

  Widget doorEditor(String object) => doorList(object, editor: (int number, ListedDoor listed) => _doorFields(object, number, listed));

  Widget _doorFields(String object, int number, ListedDoor listed) {
    final ObjectDoor door = listed.door;
    void delete() {
      doorUI.chosen = null;
      _editDoors(object, (List<dynamic> doors) => doors.removeAt(listed.entry));
    }

    final ObjectSize size = sizeOf(pack, object)!;
    final bool moving = doorUI.aim == _DoorAim.move;
    void put(ObjectDoor next) => _putDoor(object, number, next);
    Widget whole(String title, int value, ObjectDoor Function(int value) next, [({num min, num max})? range]) => Expanded(
      child: inspectorField(
        'Door ${number + 1} ${title.toLowerCase()}',
        value,
        (dynamic to) => put(next(to as int)),
        title: title,
        min: range?.min,
        max: range?.max,
        inline: false,
      ),
    );
    return stack(<Widget>[
      bar(<Widget>[
        for (final String wall in IrisEnums.DoorSide)
          tool(_wallName(wall), wall == door.side ? () {} : () => put(door.on(wall, size)), active: wall == door.side, height: 24, padding: 6),
      ], gap: 3),
      Row(spacing: 6, children: <Widget>[
        whole('X', door.x, (int x) => door.changed(x: x)),
        whole('Y', door.y, (int y) => door.changed(y: y)),
        whole('Z', door.z, (int z) => door.changed(z: z)),
      ]),
      Row(spacing: 6, children: <Widget>[
        whole('Width', door.width, (int width) => door.changed(width: width), IrisObjectDoor.widthRange),
        whole('Height', door.height, (int height) => door.changed(height: height), IrisObjectDoor.heightRange),
        Expanded(
          child: inspectorField('Door ${number + 1} kind', door.kind, (dynamic kind) => put(door.changed(kind: '$kind')), title: 'Kind', inline: false),
        ),
      ]),
      bar(<Widget>[
        tool('Move', () => setState(() => doorUI
          ..shown = true
          ..aim = moving ? _DoorAim.choose : _DoorAim.move), active: moving),
        action('Delete door', delete, quiet: true),
      ]),
    ], gap: 6);
  }
}
