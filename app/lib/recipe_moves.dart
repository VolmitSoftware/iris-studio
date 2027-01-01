part of 'recipes.dart';

/// A place for a part: on the part [parent], or on the ground without one.
/// The part goes before the entry [index] of the list there, or to its end.
typedef PartPlace = ({String? parent, PartSlot slot, int? index});

enum PartSide { above, onto, below }

/// Where a part lands in the list on screen: at one [side] of the row [row].
typedef PartLanding = ({int row, PartSide side, PartPlace place});

/// What a part brings along: several parts in its file, and so many levels of others below it.
/// The levels are counted up to one more than Iris allows.
typedef PartLoad = ({bool many, int levels});

/// The ways in which the arrow keys move a part.
enum PartStep { up, down, into, out }

/// The keys on the way to a part, and which of them is its number in a list. A copy is in none.
typedef _PartSpot = ({List<String> trail, int? at});

const String _partType = 'snippet/procedural-part';

/// Reads what [part] brings along, with what the files in [pack] hold.
PartLoad partLoad(RecipePart part, [Pack? pack]) {
  final Uint8List? file = part.file == null ? null : pack?.files[snippetFile(_partType, part.file!)];
  return (many: file != null && holdsEntries(file), levels: (_PartLevels(pack)..part(part.entry, 0)).most);
}

/// Counts the levels of parts below one, with those in its files. It keeps what it reads only for this count.
class _PartLevels {
  final Pack? pack;
  final Map<String, Object?> _read = <String, Object?>{};

  /// The deepest level at which each file was met. From there or above, the same file leads no deeper.
  final Map<String, int> _met = <String, int>{};

  /// The files around the current part. One that leads back to them ends there.
  final Set<String> _open = <String>{};
  int most = 0;
  _PartLevels(this.pack);

  void part(Object? entry, int level) {
    if (entry == null || most > PackLimits.MAX_PROCEDURAL_PART_DEPTH) return;
    most = math.max(most, level);
    if (entry is String) return _file(entry, level);
    if (entry is! Json) return;
    // Iris takes a file for a part, and never for a whole list of them.
    if (entry['children'] case final List<dynamic> children) {
      for (final Object? child in children) {
        part(child, level + 1);
      }
    }
    if (entry['choose'] case final List<dynamic> choices) {
      for (final Json choice in choices.whereType<Json>()) {
        part(choice['part'], level + 1);
      }
    }
    for (final PartShape shape in shapesByName.values) {
      if (shape.copies && entry[shape.id] is Json) part((entry[shape.id] as Json)['part'], level + 1);
    }
  }

  void _file(String reference, int level) {
    final String? file = snippetFile(_partType, reference);
    if (file == null || level <= (_met[file] ?? -1) || !_open.add(file)) return;
    _met[file] = level;
    switch (_read.putIfAbsent(file, () => _decode(pack?.files[file]))) {
      case final List<dynamic> entries:
        // A list stands for its entries, which are no level below it.
        for (final Object? entry in entries) {
          part(entry, level);
        }
      case final Json own:
        part(own, level);
    }
    _open.remove(file);
  }

  static Object? _decode(Uint8List? bytes) {
    try {
      return bytes == null ? null : jsonDecode(utf8.decode(bytes));
    } on FormatException {
      return null;
    }
  }
}

/// What a move does to the keys of the parts. Those on the moved part follow it, and its neighbors close up or make room.
class PartMove {
  final _PartSpot? _from, _to;
  const PartMove._(this._from, this._to);

  /// The same move the other way round.
  PartMove get back => PartMove._(_to, _from);

  /// The new key of the part that moved, or null when it is gone.
  String? get key => _to?.trail.join('.');

  /// The new key of the part [key], or null when it is gone.
  String? follow(String key) {
    final List<String> trail = key.split('.');
    final _PartSpot? from = _from, to = _to;
    if (from != null) {
      if (_leads(from.trail, trail)) {
        return to == null ? null : <String>[...to.trail, ...trail.skip(from.trail.length)].join('.');
      }
      _renumber(trail, from, -1);
    }
    if (to != null) _renumber(trail, to, 1);
    return trail.join('.');
  }

  static bool _leads(List<String> start, List<String> trail) =>
      trail.length >= start.length && Iterable<int>.generate(start.length).every((int i) => trail[i] == start[i]);

  static void _renumber(List<String> trail, _PartSpot spot, int by) {
    final int? at = spot.at;
    if (at == null || trail.length <= at || !_leads(spot.trail.sublist(0, at), trail)) return;
    final int place = int.parse(trail[at]), own = int.parse(spot.trail[at]);
    if (by > 0 ? place >= own : place > own) trail[at] = '${place + by}';
  }
}

extension PartSpots on RecipePart {
  /// What it takes a part as, the usual place first. What comes from a file takes none.
  List<PartSlot> get slots => <PartSlot>[
    if (file == null) ...<PartSlot>[
      if (kind == 'choose' && data['choose'] is List) PartSlot.option,
      if (holdsCopy && !needsCopy && data[kind] is Json && shape['part'] == null) PartSlot.copy,
      if (data['children'] is List?) PartSlot.child,
    ],
  ];

  /// What the part is to its parent.
  PartSlot get slot => option != null ? PartSlot.option : isCopy ? PartSlot.copy : PartSlot.child;

  _PartSpot get _spot => (
    trail: <String>[for (final Object? step in trail) '$step'],
    at: switch (slot) {
      PartSlot.child => trail.length - 1,
      PartSlot.option => trail.length - 2,
      PartSlot.copy => null,
    },
  );
}

/// Parts change places in the document. Read it again as a [Recipe] afterwards.
extension RecipeMoves on Recipe {
  bool removable(RecipePart part) => kept(part) == null;

  /// Why [part] has to stay where it is, or null when it can go.
  String? kept(RecipePart part) => switch (_place(part)) {
    null => part.parent!.needsCopy ? 'A group needs its copy.' : null,
    (final List<dynamic> list, _) => list.length == 1 && part.option != null ? 'Keep one part here.' : null,
  };

  /// What [part] has as an alternative and would lose at [place], such as its weight. The usual weight is no loss.
  Json lost(RecipePart part, PartPlace place) {
    final Object? choice = part.option == null || place.slot == PartSlot.option ? null : part.parent!.options[part.option!];
    return <String, dynamic>{
      if (choice is Json)
        for (final MapEntry<String, dynamic> setting in choice.entries)
          if (setting.key != 'part' && (setting.key != 'weight' || setting.value != ProceduralChoice.weight)) setting.key: setting.value,
    };
  }

  PartMove remove(RecipePart part) {
    if (kept(part) case final String why) throw StateError(why);
    _take(part);
    return PartMove._(part._spot, null);
  }

  /// Moves [part] to [place]. An alternative takes its weight along to others. Elsewhere it has to [discard] it.
  PartMove move(RecipePart part, PartPlace place, {PartLoad? load, bool discard = false}) {
    if (refusal(part, place, load: load) case final String why) throw StateError(why);
    if (!discard && lost(part, place).isNotEmpty) throw StateError('Only an alternative has these settings.');
    final _PartSpot from = part._spot;
    if (stays(part, place)) return PartMove._(from, from);
    final RecipePart? parent = place.parent == null ? null : byKey(place.parent!);
    final Object entry = switch (place.slot) {
      PartSlot.option when part.option != null => part.parent!.options[part.option!] as Object,
      PartSlot.option => <String, dynamic>{'part': part.entry},
      _ => part.entry,
    };
    int? index = place.index;
    if (index != null && _beside(part, place) && _place(part)!.$2 < index) index--;
    _take(part);
    final List<String> trail = parent == null ? const <String>[] : PartMove._(from, null).follow(parent.key)!.split('.');
    if (place.slot == PartSlot.copy) {
      parent!.shape['part'] = entry;
      return PartMove._(from, (trail: <String>[...trail, parent.kind, 'part'], at: null));
    }
    final bool option = place.slot == PartSlot.option;
    final String name = option ? 'choose' : parent == null ? 'parts' : 'children';
    final List<dynamic> list = ((parent?.data ?? doc)[name] ??= <dynamic>[]) as List<dynamic>;
    index ??= list.length;
    list.insert(index, entry);
    return PartMove._(from, (trail: <String>[...trail, name, '$index', if (option) 'part'], at: trail.length + 1));
  }

  /// Why [part] cannot go to [place], or null when it can. Without a [load] its files count as empty.
  String? refusal(RecipePart part, PartPlace place, {PartLoad? load}) {
    final RecipePart? parent = place.parent == null ? null : byKey(place.parent!);
    if (part.contains(parent)) return 'A branch cannot grow from itself.';
    if (place.index case final int index when index < 0 || index > _entries(parent, place.slot).length) return 'There is no room for it here.';
    if (_beside(part, place)) return null;
    if (kept(part) case final String why) return why;
    if (parent?.file != null) return 'A shared setting keeps its own children.';
    if (!(parent?.slots ?? const <PartSlot>[PartSlot.child]).contains(place.slot)) return 'There is no room for it here.';
    // The file of an alternative holds a weight as well, so it is no part.
    if (place.slot != PartSlot.option && part.option != null && part.parent!.options[part.option!] is! Json) {
      return 'A shared alternative stays among alternatives.';
    }
    final PartLoad own = load ?? partLoad(part);
    if (place.slot != PartSlot.child && own.many) return 'This shared setting holds several parts. Put it among the children.';
    if ((parent == null ? 0 : parent.depth + 1) + own.levels > PackLimits.MAX_PROCEDURAL_PART_DEPTH) {
      return 'Parts can nest ${PackLimits.MAX_PROCEDURAL_PART_DEPTH} levels deep.';
    }
    return null;
  }

  /// Whether [part] is at [place] already.
  bool stays(RecipePart part, PartPlace place) {
    if (!_beside(part, place)) return false;
    final (List<dynamic>, int)? own = _place(part);
    if (own == null) return true;
    final int index = place.index ?? own.$1.length;
    return index == own.$2 || index == own.$2 + 1;
  }

  /// The place one [step] away from [part], or null where there is none.
  PartPlace? neighbor(RecipePart part, PartStep step) {
    final RecipePart? parent = part.parent;
    final (List<dynamic>, int)? own = _place(part);
    switch (step) {
      case PartStep.up:
        return own == null || own.$2 == 0 ? null : (parent: parent?.key, slot: part.slot, index: own.$2 - 1);
      case PartStep.down:
        return own == null || own.$2 + 1 >= own.$1.length ? null : (parent: parent?.key, slot: part.slot, index: own.$2 + 2);
      case PartStep.into:
        if (own == null) return null;
        final RecipePart? above = nodes
            .where((RecipePart each) => each.parent == parent && each.slot == part.slot && _place(each)!.$2 == own.$2 - 1)
            .firstOrNull;
        return above == null || above.file != null ? null : _onto(above);
      case PartStep.out:
        if (parent == null) return null;
        final (List<dynamic>, int)? host = _place(parent);
        return host == null
            ? (parent: parent.parent!.key, slot: PartSlot.child, index: null)
            : (parent: parent.parent?.key, slot: parent.slot, index: host.$2 + 1);
    }
  }

  /// Where [part] lands at [y], counted in rows from the top of [rows]. Below them it goes to the end of the ground.
  /// Null where it cannot go and where it is already.
  PartLanding? landing(List<RecipePart> rows, RecipePart part, double y, {PartLoad? load}) {
    if (y < 0) return null;
    final PartLanding found = landingAt(rows, y);
    return stays(part, found.place) || refusal(part, found.place, load: load) != null ? null : found;
  }

  /// The place at [y] in the list, for a part that fits there or not.
  PartLanding landingAt(List<RecipePart> rows, double y) {
    final int row = math.min(y.floor(), rows.length);
    return row == rows.length
        ? (row: row, side: PartSide.onto, place: (parent: null, slot: PartSlot.child, index: null))
        : _landingOn(row, rows[row], rows.elementAtOrNull(row + 1), y - row);
  }

  PartLanding _landingOn(int row, RecipePart target, RecipePart? next, double y) {
    final RecipePart? first = next?.parent == target ? next : null;
    // A file takes nothing on it, so its row has no middle.
    final double edge = target.file == null ? .25 : .5;
    final PartSide side = y < edge ? PartSide.above : y >= 1 - edge ? PartSide.below : PartSide.onto;
    // Nothing stands beside a copy.
    if (side == PartSide.onto || target.isCopy || side == PartSide.below && (first?.isCopy ?? false)) {
      return (row: row, side: PartSide.onto, place: _onto(target));
    }
    if (side == PartSide.below && first != null) {
      return (row: row, side: side, place: (parent: target.key, slot: first.slot, index: _place(first)!.$2));
    }
    final int index = _place(target)!.$2 + (side == PartSide.below ? 1 : 0);
    return (row: row, side: side, place: (parent: target.parent?.key, slot: target.slot, index: index));
  }

  PartPlace _onto(RecipePart target) => (
    parent: target.key,
    slot: target.kind == 'choose' ? PartSlot.option : PartSlot.child,
    index: null,
  );

  List<dynamic> _entries(RecipePart? parent, PartSlot slot) =>
      switch (slot == PartSlot.option ? parent?.options : (parent?.data ?? doc)[parent == null ? 'parts' : 'children']) {
        final List<dynamic> entries when slot != PartSlot.copy => entries,
        _ => const <dynamic>[],
      };

  /// Whether [place] is in the list that holds [part].
  bool _beside(RecipePart part, PartPlace place) => place.parent == part.parent?.key && place.slot == part.slot;

  void _take(RecipePart part) {
    if (_place(part) case (final List<dynamic> list, final int i)) {
      list.removeAt(i);
      if (list.isEmpty) part.parent?.data.remove('children');
    } else {
      part.parent!.shape.remove('part');
    }
  }
}
