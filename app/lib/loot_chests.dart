import 'dart:typed_data';

import 'atlas.dart' show ItemFace, Json, itemFace;
import 'entity_textures.dart' show dyeColors;
import 'iris_noise.dart' show IrisPack;
import 'iris_values.dart' show IrisLoot;
import 'pack.dart';

/// What the item of a loot entry looks like.
ItemFace lootFace(Json entry) {
  final String base = '${entry['dyeColor']}'.trim().toLowerCase();
  return (
    name: itemFace('${entry['type'] ?? IrisLoot.type}').name,
    dye: int.tryParse('${entry['leatherColor']}'.trim().replaceFirst(RegExp('^(#|0x)'), ''), radix: 16),
    base: dyeColors.containsKey(base) ? base : null,
    model: switch (entry['customModel']) { final num model => model, _ => null },
  );
}

/// The entries of a loot table in the order of Iris. A row that names a shared file can stand for several.
class LootEntries {
  final List<ItemFace> _faces = <ItemFace>[];

  /// The first entry of each row, and the end.
  final List<int> _rows = <int>[0];

  LootEntries.of(Pack pack, String file) {
    final Object? rows;
    try {
      rows = pack.files.containsKey(file) ? pack.read(file)['loot'] : null;
    } on FormatException {
      return;
    }
    if (rows is! List<dynamic>) return;
    for (final Object? row in rows) {
      _faces.addAll(snippetEntries(pack, 'snippet/loot', row).map(lootFace));
      _rows.add(_faces.length);
    }
  }

  int get length => _faces.length;

  ItemFace face(int entry) => _faces[entry];

  /// The id of the item, empty where the entry has none.
  String item(int entry) {
    final String id = _faces[entry].name;
    return id.isEmpty || id.contains(':') ? id : 'minecraft:$id';
  }

  /// How many of each entry one slot takes. [stacks] names the items that do not stack to 64.
  List<int> sizes(Map<String, int> stacks) => <int>[for (int i = 0; i < length; i++) stacks[item(i)] ?? 64];

  /// Null for a row that has no entry of its own.
  int? _entryOf(int row) => row + 1 < _rows.length && _rows[row + 1] - _rows[row] == 1 ? _rows[row] : null;
}

/// How often the entries of a loot table are in a chest.
class LootShares {
  /// The chests to count them in.
  static const int chests = 1000;
  final LootEntries entries;

  /// What IrisPack.chests says about them.
  final Int32List _numbers;
  const LootShares(this.entries, this._numbers);

  double of(int entry) => _numbers[IrisPack.chestSlots * 2 + entry] / chests;

  String percent(int entry) => '${(of(entry) * 100).toStringAsFixed(1).replaceFirst('.0', '')}%';
  String text(int entry) => '${percent(entry)} of chests';

  /// The [text] for a row of the file, or null where it stands for no entry or several.
  String? ofRow(int row) => switch (entries._entryOf(row)) {
    final int entry => text(entry),
    null => null,
  };
}

/// One chest with a loot table.
class ChestFilling {
  static const int slots = IrisPack.chestSlots;
  final LootEntries _entries;
  final Int32List _numbers;
  const ChestFilling(this._entries, this._numbers);

  bool get empty => !Iterable<int>.generate(slots).any((int slot) => _numbers[slot * 2] >= 0);

  /// The id of the item in [slot], or null for none.
  String? itemIn(int slot) => _numbers[slot * 2] < 0 ? null : _entries.item(_numbers[slot * 2]);
  ItemFace? faceIn(int slot) => _numbers[slot * 2] < 0 ? null : _entries.face(_numbers[slot * 2]);
  int amountIn(int slot) => _numbers[slot * 2 + 1];
}
