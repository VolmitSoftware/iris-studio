/// The mods of each draft. They stay on this computer and never go into a pack.
library;

import 'dart:typed_data';

class StoredMod {
  /// Names the mod within its draft and is a safe file name.
  final String key;

  /// The jar cut to what Studio reads.
  final Uint8List archive;

  /// What the server said the mod adds, as JSON. Empty for a file.
  final String server;

  /// What Studio built from the mod, as JSON. Empty when it built nothing.
  final String built;
  StoredMod(this.key, this.archive, [this.server = '', this.built = '']) {
    if (!pattern.hasMatch(key)) throw ArgumentError.value(key, 'key');
  }

  static final RegExp pattern = RegExp(r'^[a-z0-9_][a-z0-9_.-]{0,63}$');

  static String keyOf(String id) {
    final String clean = id.toLowerCase().replaceAll(RegExp(r'[^a-z0-9_.-]'), '_');
    final String key = clean.isEmpty || !pattern.hasMatch(clean[0]) ? '_$clean' : clean;
    return key.length > 64 ? key.substring(0, 64) : key;
  }
}

abstract interface class ModStore {
  /// Whether a draft has mods, without reading them.
  Future<bool> holds(String draft);

  /// The mods of a draft by key.
  Future<List<StoredMod>> load(String draft);

  /// Stores [mod] without its [StoredMod.built]. False when there is no room. The store then holds what it held before.
  Future<bool> keep(String draft, StoredMod mod);

  /// Stores what was built from a mod, apart from its archive. False when there is no room.
  Future<bool> keepBuilt(String draft, String key, String built);

  /// Forgets a mod and what was built from it.
  Future<void> drop(String draft, String key);

  /// Forgets the mods of a draft that is gone.
  Future<void> forget(String draft);
}

extension ModCopies on ModStore {
  /// Stores the mods of the draft [from] for [to] as well. False when there is no room for all.
  Future<bool> copy(String from, String to) async {
    bool all = true;
    for (final StoredMod mod in await load(from)) {
      all = await keep(to, mod) && (mod.built.isEmpty || await keepBuilt(to, mod.key, mod.built)) && all;
    }
    return all;
  }
}

class MemoryMods implements ModStore {
  final Map<String, Map<String, StoredMod>> _drafts = <String, Map<String, StoredMod>>{};

  @override
  Future<bool> holds(String draft) async => _drafts[draft]?.isNotEmpty ?? false;

  @override
  Future<List<StoredMod>> load(String draft) async => <StoredMod>[
    ...?_drafts[draft]?.values,
  ]..sort((StoredMod a, StoredMod b) => a.key.compareTo(b.key));

  @override
  Future<bool> keep(String draft, StoredMod mod) async {
    final Map<String, StoredMod> mods = _drafts[draft] ??= <String, StoredMod>{};
    mods[mod.key] = StoredMod(mod.key, mod.archive, mod.server, mods[mod.key]?.built ?? '');
    return true;
  }

  @override
  Future<bool> keepBuilt(String draft, String key, String built) async {
    final StoredMod? mod = _drafts[draft]?[key];
    if (mod != null) _drafts[draft]![key] = StoredMod(key, mod.archive, mod.server, built);
    return true;
  }

  @override
  Future<void> drop(String draft, String key) async => _drafts[draft]?.remove(key);

  @override
  Future<void> forget(String draft) async => _drafts.remove(draft);
}
