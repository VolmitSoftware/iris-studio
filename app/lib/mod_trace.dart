/// Finds what a pack has of a mod and takes it out.
library;

import 'atlas.dart' show Json;
import 'iris_values.dart' show IrisBiomeCustom;
import 'mod_content.dart';
import 'mod_draft.dart';
import 'mod_facts.dart';
import 'mod_json.dart';
import 'mod_mix.dart';
import 'pack.dart';

/// A place of the pack that names something of the mod.
class ModTrace {
  final String file, id;

  /// Whether removing it would leave its owner without any block, item or biome, so that it goes too.
  final bool only;

  /// What [id] means where its setting tells, because a feature and a biome can have the same key.
  final ModPart? part;
  const ModTrace(this.file, this.id, {this.only = false, this.part});
}

/// Settings that an owner cannot be without, by group. It goes when it loses the last of a group.
const List<Set<String>> _needed = <Set<String>>[
  <String>{'block'}, <String>{'type'}, <String>{'entity'}, <String>{'biome'}, <String>{'place'}, <String>{'object'}, <String>{'palette'}, <String>{'loot'}, <String>{'tables'},
  <String>{'find'}, <String>{'replace'}, <String>{'structures', 'nativeStructures'}, <String>{'spawns', 'initialSpawns'},
  // Without these it would come everywhere.
  <String>{'whitelist'}, <String>{'groundWhitelist'}, <String>{'includedBiomes'}, <String>{'replaceableBlocks'}, <String>{'biomes'},
];

/// The settings that name files of a folder without the folder. Tests hold them against the schemas.
const Map<String, Set<String>> referenceFields = <String, Set<String>>{
  'biomes': <String>{
    'landBiomes', 'seaBiomes', 'shoreBiomes', 'caveBiomes', 'children', 'biome', 'childBiome', 'carving', 'carvingBiome', 'focus', 'fallbackTarget',
    'includedBiomes', 'excludedBiomes', 'biomes',
  },
  'blocks': <String>{'block'},
  'entities': <String>{'entity'},
  'loot': <String>{'tables', 'loot'},
  'objects': <String>{'place', 'object', 'allowedCollisions', 'forbiddenCollisions'},
  'spawners': <String>{'entitySpawners', 'spawners'},
  'structures': <String>{'structures'},
};

/// Files that stay, whatever they lose.
final RegExp _land = RegExp('^(dimensions|regions|biomes)/');

class ModStrip {
  /// Whether an id is one of the mod.
  final bool Function(String id) mine;
  ModStrip(this.mine);

  /// The files that are gone, by the way that other files name them.
  final Map<String, Set<String>> _lost = <String, Set<String>>{};
  final Set<String> _paths = <String>{};

  void _lose(String file) {
    final String path = file.substring(0, file.lastIndexOf('.')), folder = path.split('/').first;
    if (const <String>{'snippet', 'procedural'}.contains(folder)) _paths.add(path);
    for (final String field in referenceFields[folder] ?? const <String>{}) {
      (_lost[field] ??= <String>{}).add(path.substring(folder.length + 1));
    }
  }

  static final RegExp _id = RegExp(r'^#?([a-z0-9_.\-]+:[a-z0-9_./\-]+)(?:\[.*\])?$');
  static String? idIn(String text) => _id.firstMatch(text)?[1];
  bool _names(String text) => switch (idIn(text)) {
    null => false,
    final String id => mine(id),
  };

  Pack from(Pack pack, String namespace) {
    final PackDraft draft = PackDraft(pack);
    for (final String file in pack.files.keys) {
      if (file.startsWith('objects/') && file.endsWith('.iob') && FileFacts.inObject(pack, file.substring(8, file.length - 4)).any(mine)) {
        draft.remove(file);
        _lose(file);
      }
    }
    Iterable<String> todo = pack.files.keys.where((String file) => FileFacts.of(pack, file).namespaces.contains(namespace));
    while (todo.isNotEmpty || _lost.isNotEmpty || _paths.isNotEmpty) {
      final List<String> files = <String>[
        ...todo,
        if (_lost.isNotEmpty || _paths.isNotEmpty) ...pack.files.keys.where((String file) => file.endsWith('.json') && draft.has(file)),
      ];
      final Map<String, Set<String>> lost = <String, Set<String>>{..._lost};
      final Set<String> paths = <String>{..._paths};
      todo = const <String>[];
      _lost.clear();
      _paths.clear();
      for (final String file in files) {
        if (!draft.has(file)) continue;
        // Only what changes is worth a copy.
        final Object? document = draft.changed(file) ? draft.open(file) : documentIn(pack, file);
        if (document == null) continue;
        final _Pass pass = _Pass(_names, lost, paths);
        pass.changed = unmix(file, document, mine);
        final bool stays = pass.keep(document, '');
        if (stays || _land.hasMatch(file)) {
          if (pass.changed) draft.put(file, document);
        } else {
          draft.remove(file);
          _lose(file);
        }
      }
    }
    _part(draft, pack.files.keys.where((String file) => file.startsWith('biomes/') && file.endsWith('.json')).toList());
    return draft.finish();
  }

  /// Gives the biomes that stand for another biome now a custom one of their own. Those with the same id are one
  /// biome on the server.
  static void _part(PackDraft draft, List<String> files) {
    Json? biome(String file) => asJson(draft.changed(file) ? draft.open(file) : documentIn(draft.pack, file));
    String stands(Json? json) => '${json?['derivative']} ${json?['vanillaDerivative'] ?? json?['derivative']}';
    final List<String> moved = <String>[
      for (final String file in files)
        if (draft.changed(file) && draft.has(file) && stands(biome(file)) != stands(asJson(documentIn(draft.pack, file)))) file,
    ];
    if (moved.isEmpty) return;
    Json? custom(Object? entry) => asJson(entry is String ? documentIn(draft.pack, '$entry.json') : entry);
    String idOf(Object? entry) => '${custom(entry)?['id'] ?? IrisBiomeCustom.id}'.toLowerCase();
    final Map<String, String> owners = <String, String>{};
    void claim(String file) {
      final Json? json = biome(file);
      for (final Object? each in asList(json?['customDerivitives'])) {
        owners.putIfAbsent(idOf(each), () => stands(json));
      }
    }

    files.where((String file) => !moved.contains(file)).forEach(claim);
    for (final String file in moved) {
      final Json json = biome(file)!;
      final String mine = stands(json);
      final Object? list = json['customDerivitives'];
      if (list is! List<Object?>) continue;
      for (int i = 0; i < list.length; i++) {
        final String id = idOf(list[i]);
        String free = id;
        for (int number = 2; (owners[free] ?? mine) != mine; number++) {
          free = '${id}_$number';
        }
        owners[free] = mine;
        if (free != id) list[i] = <String, dynamic>{...?custom(list[i]), 'id': free};
      }
    }
  }
}

class _Pass {
  final bool Function(String text) names;
  final Map<String, Set<String>> lost;
  final Set<String> paths;
  bool changed = false;
  _Pass(this.names, this.lost, this.paths);

  /// False when [node], the value of [field] or [listed] there, cannot stay.
  bool keep(Object? node, String field, {bool listed = false}) => switch (node) {
    final String text => !names(text) && !paths.contains(text) && !(lost[field]?.contains(text) ?? false),
    final List<Object?> list => _list(list, field),
    // An object names its table of loot like this.
    final Json json when field == 'loot' && (lost['loot']?.contains(json['name']) ?? false) => false,
    final Json json => _object(json, listed: listed),
    _ => true,
  };

  /// What stands in for an entry of the mod.
  Object? _other(Object? node) {
    final Json? backup = asJson(asJson(node)?['backup']);
    if (backup == null || !names('${(node! as Json)['block']}')) return node;
    changed = true;
    return backup;
  }

  bool _list(List<Object?> list, String field) {
    if (list.isEmpty) return true;
    for (int i = 0; i < list.length; i++) {
      list[i] = _other(list[i]);
    }
    final int before = list.length;
    list.removeWhere((Object? each) => !keep(each, field, listed: true));
    if (list.length < before) changed = true;
    return list.isNotEmpty;
  }

  bool _object(Json json, {required bool listed}) {
    if (json.isEmpty) return true;
    final Set<String> gone = <String>{};
    for (final String key in json.keys.toList()) {
      final Object? value = json[key] = _other(json[key]);
      // Some settings have the name of one that is needed elsewhere.
      final bool settings = switch (key) {
        'structures' => value is List<Object?> && value.any((Object? each) => each is Json),
        'loot' => value is! List<Object?> || !value.any((Object? each) => asJson(each)?.containsKey('type') ?? false),
        // A cave or a grotto also comes without a biome of its own.
        'biome' => !listed,
        _ => false,
      };
      if (!names(key) && keep(value, key)) continue;
      changed = true;
      if (key == 'derivative' && json['vanillaDerivative'] is String && !names('${json['vanillaDerivative']}')) {
        json[key] = json['vanillaDerivative'];
        continue;
      }
      json.remove(key);
      if (!settings) gone.add(key);
    }
    return json.isNotEmpty && !_needed.any((Set<String> group) => group.any(gone.contains) && !group.any(json.containsKey));
  }
}

/// What [after] no longer has, file by file.
List<ModTrace> tracesBetween(Pack before, Pack after, String mod, bool Function(String id) mine) {
  final List<ModTrace> found = <ModTrace>[];
  for (final String file in before.files.difference(after.files)) {
    final bool only = !after.files.containsKey(file);
    final Set<(String, ModPart?)> ids = <(String, ModPart?)>{};
    void name(String text, ModPart? part) {
      if (ModStrip.idIn(text) case final String id when mine(id)) ids.add((id, part));
      if (_key(text, mod) case (final String id, final ModPart? told)) ids.add((id, told ?? part));
    }

    void walk(Object? node, ModPart? part) {
      if (node is String) {
        name(node, part);
      } else if (node is List) {
        for (final Object? each in node) {
          walk(each, part);
        }
      } else if (node is Json) {
        node.forEach((String key, Object? each) {
          name(key, part);
          walk(each, _parts[key] ?? part);
        });
      }
    }

    final (String, ModPart?)? own = only ? _key(file.substring(0, file.lastIndexOf('.')), mod) : null;
    if (own != null) {
      ids.add(own);
    } else if (file.endsWith('.json')) {
      walk(documentIn(before, file), null);
    } else if (file.startsWith('objects/')) {
      ids.addAll(<(String, ModPart?)>{
        for (final String block in FileFacts.inObject(before, file.substring(8, file.length - 4)))
          if (mine(block)) (block, null),
      });
    }
    for (final (String id, ModPart? part) in ids.isEmpty ? <(String, ModPart?)>{(mod, null)} : ids) {
      found.add(ModTrace(file, id, only: only, part: part));
    }
  }
  return found;
}

const Map<String, ModPart> _parts = <String, ModPart>{
  'importedFeatures': ModPart.feature,
  'importedStructures': ModPart.structure,
  'derivative': ModPart.biome,
  'includedBiomes': ModPart.biome,
  'excludedBiomes': ModPart.biome,
  'biomes': ModPart.biome,
  'landBiomes': ModPart.biome,
  'seaBiomes': ModPart.biome,
  'shoreBiomes': ModPart.biome,
  'caveBiomes': ModPart.biome,
  'children': ModPart.biome,
  'structures': ModPart.structure,
};

/// The key behind a path in a folder of the mod.
(String, ModPart?)? _key(String path, String mod) {
  final List<String> steps = path.split('/');
  final int at = steps.indexOf(mod);
  if (at < 0 || at > 2 || at == steps.length - 1) return null;
  final ModPart? part = switch (steps.first) {
    'snippet' => ModPart.feature,
    'biomes' => ModPart.biome,
    'structures' => ModPart.structure,
    _ => null,
  };
  return ('$mod:${steps.skip(at + 1).join('/')}', part);
}
