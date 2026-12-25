import 'dart:typed_data';

import 'atlas.dart' show Json;
import 'iris_noise.dart' show IrisPack;
import 'iris_values.dart' show IrisLoot;
import 'pack.dart';

/// The entries of a loot table in the order of Iris. A row that names a shared file can stand for several.
class LootEntries {
  final List<Json> _entries = <Json>[];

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
      _entries.addAll(snippetEntries(pack, 'snippet/loot', row));
      _rows.add(_entries.length);
    }
  }

  int get length => _entries.length;

  /// The id of the item, empty where the entry has none.
  String item(int entry) {
    final String id = '${_entries[entry]['type'] ?? IrisLoot.type}'.trim().toLowerCase();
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
  int amountIn(int slot) => _numbers[slot * 2 + 1];
}
