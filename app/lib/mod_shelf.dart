/// The mods of the open project.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'atlas.dart' show Json;
import 'mod_codec.dart';
import 'mod_content.dart';
import 'mod_jar.dart';
import 'mod_kept_land.dart';
import 'mod_link.dart';
import 'mod_store.dart';
import 'pack.dart';
import 'pack_kinds.dart' show words;

/// What Studio made from a feature or a structure.
class Built {
  /// What differs from the original, one short fact each.
  final List<String> notes;
  final List<String> files;
  const Built(this.notes, this.files);
}

/// The file of a server that a mod came from, as it was then.
class ServedFile {
  final String id, sha256;
  final bool datapack;

  /// Whether the server knew what land its mods make.
  final bool land;
  const ServedFile({required this.id, required this.sha256, required this.datapack, required this.land});
  ServedFile.of(ServerMods server, ServerMod mod)
    : this(id: mod.id, sha256: mod.sha256, datapack: mod.datapack, land: server.worldgen.isNotEmpty);
}

/// The files of [server] that the project does not have, or has from an older one.
List<(ServerMod, ProjectMod?)> offers(ServerMods server, List<ProjectMod> mods) => <(ServerMod, ProjectMod?)>[
  for (final ServerMod mod in server.mods)
    if (mod.namespaces.isNotEmpty)
      if (mods.where((ProjectMod each) => each._isOf(mod)).firstOrNull case final ProjectMod? old
          when old == null || old._isOlder(mod, server)) (mod, old),
];

/// One added file, or one plugin of the connected server.
class ProjectMod {
  final String key;

  /// Its first mod gives the file its name.
  final ModJar jar;

  /// Null for a plugin, which is only there while its server is connected.
  final StoredMod? stored;

  /// Null for a file that somebody added.
  final ServedFile? from;

  /// The land of the server that it came from. Null when that could not tell, and for a file.
  final KeptLand? land;

  /// What was built from it, whether the pack still has it or an undo can bring it back.
  final Map<(ModPart, String), Built> built;
  ProjectMod._(this.key, this.jar, {this.stored, this.from, this.land}) : built = _read(stored?.built ?? '');

  static Map<(ModPart, String), Built> _read(String text) {
    try {
      return <(ModPart, String), Built>{
        if (text.isNotEmpty)
          for (final Object? each in jsonDecode(text) as List<dynamic>)
            if (each case final Json json)
              (ModPart.values.byName(json['part'] as String), json['key'] as String): Built(
                List<String>.from(json['notes'] as List<dynamic>),
                List<String>.from(json['files'] as List<dynamic>),
              ),
      };
    } on Object {
      return <(ModPart, String), Built>{};
    }
  }

  String _written(bool Function(ModPart part, String key) lives) => jsonEncode(<Json>[
    for (final MapEntry<(ModPart, String), Built>(key: (ModPart part, String key), :Built value) in built.entries)
      if (lives(part, key)) <String, dynamic>{'part': part.name, 'key': key, 'notes': value.notes, 'files': value.files},
  ]);

  /// [from] is where a server had it, and [file] the name of a file that somebody added.
  factory ProjectMod.of(ModJar jar, {ServedFile? from, String file = '', KeptLand? land}) {
    final ModJar own = _named(land?.under(jar) ?? jar);
    final ModContent main = own.mods.first;
    final bool datapack = from?.datapack ?? main.source == ModSource.datapack;
    // Many datapacks only change files of Minecraft, and some those of a mod.
    final String id = main.id == 'minecraft' ? from?.id ?? _plain(file) : main.id;
    final String key = StoredMod.keyOf(datapack ? '$id$_pack' : id);
    return ProjectMod._(key, own, from: from, land: land, stored: StoredMod(key, jar.archive, from == null ? '' : jsonEncode(<String, dynamic>{
      'id': from.id,
      'sha256': from.sha256,
      'datapack': from.datapack,
      'land': from.land,
      'capture': land?.stored.key,
      'format': jar.format,
      'mods': own.mods.map(modToJson).toList(),
    })));
  }

  static const String _pack = '.datapack';

  /// The name of a file without its version and ending.
  static String _plain(String file) {
    final String name = file.replaceFirst(RegExp(r'\.[A-Za-z]+$'), ''), short = name.replaceFirst(RegExp(r'[\s_+-]+[\[(]?(v|mc)?\d.*$', caseSensitive: false), '');
    return (short.isEmpty ? name : short).trim();
  }

  factory ProjectMod.plugin(ModContent plugin) => ProjectMod._(StoredMod.keyOf(plugin.id), ModJar(
    id: plugin.id,
    mods: <ModContent>[plugin],
    media: const <String, Uint8List>{},
    data: const <String, Uint8List>{},
    archive: Uint8List(0),
  ));

  /// Null when an earlier version of Studio wrote something that this one does not know.
  static ProjectMod? again(StoredMod stored, ModJar jar, [Map<String, KeptLand> lands = const <String, KeptLand>{}]) {
    if (stored.server.isEmpty) return jar.mods.isEmpty ? null : ProjectMod._(stored.key, _named(jar), stored: stored);
    try {
      final Json said = jsonDecode(stored.server) as Json;
      final KeptLand? land = lands[said['capture']];
      return ProjectMod._(
        stored.key,
        _named(land?.under(jar) ?? jar, <ModContent>[for (final Json each in List<Json>.from(said['mods'] as List<dynamic>)) modFromJson(each)], said['format'] as int?),
        stored: stored,
        from: ServedFile(
          id: said['id'] as String,
          sha256: said['sha256'] as String,
          datapack: said['datapack'] as bool,
          land: said['land'] as bool,
        ),
        land: land,
      );
    } on Object {
      return null;
    }
  }

  /// [jar] with the mod that gives it its name first.
  static ModJar _named(ModJar jar, [List<ModContent>? mods, int? format]) {
    final List<ModContent> all = mods ?? jar.mods;
    return ModJar(
      id: jar.id,
      mods: <ModContent>[
        ...all.where((ModContent mod) => mod.id == jar.id),
        ...all.where((ModContent mod) => mod.id != jar.id),
      ],
      media: jar.media,
      data: jar.data,
      archive: jar.archive,
      format: format ?? jar.format,
      game: jar.game,
      filter: jar.filter,
      server: jar.server,
    );
  }

  bool _isOf(ServerMod mod) => from != null
      ? from!.id == mod.id && from!.datapack == mod.datapack
      : stored != null &&
            datapack == mod.datapack &&
            contents.any((ModContent content) => content.id != 'minecraft' && mod.namespaces.contains(content.id));

  bool _isOlder(ServerMod mod, ServerMods server) => land == null && _isLost || (from != null
      ? from!.sha256 != mod.sha256 || !from!.land && server.worldgen.isNotEmpty
      : mod.version.isNotEmpty && mod.version != version);

  /// Whether only a server can tell where some of its biomes lie.
  bool get _isLost => contents.any((ModContent mod) => mod.land.biomes.values.any((ModBiome biome) => biome.climate == null));

  List<ModContent> get contents => jar.mods;
  /// Whether nothing of [content] places [key] by itself. A mod may do that in its code, so only a datapack
  /// or a server can tell.
  bool placesNowhere(ModContent content, ModPart part, String key) =>
      (datapack || (from?.land ?? false)) &&
      switch (part) {
        ModPart.feature => content.land.features[key]?.biomes.isEmpty ?? false,
        ModPart.structure => content.land.structures[key]?.biomes.isEmpty ?? false,
        ModPart.biome => false,
      };

  bool get datapack => from?.datapack ?? source == ModSource.datapack;
  ModContent get main => contents.first;
  String get name => main.id == 'minecraft' ? words(key.endsWith(_pack) ? key.substring(0, key.length - _pack.length) : key) : main.name;
  String get version => main.version;
  ModSource get source => main.source;
}

class ModShelf {
  final ModStore? _store;
  final Future<ModJar> Function(Uint8List file) _read;
  final Map<String, ProjectMod> _added = <String, ProjectMod>{};

  /// The lands in the store, by their keys.
  final Map<String, KeptLand> _lands = <String, KeptLand>{};
  List<ProjectMod> _plugins = const <ProjectMod>[];
  final List<(Pack before, Pack after, ProjectMod mod)> _removed = <(Pack, Pack, ProjectMod)>[];
  Future<void> _turn = Future<void>.value();
  String _draft;

  /// Whether mods from storage are still missing.
  bool opening = false;

  /// Without a store the mods last as long as the window.
  ModShelf(this._store, this._draft, this._read);

  /// By name. A new list after every change.
  List<ProjectMod> get mods => _mods ??= <ProjectMod>[
    ..._added.values,
    ..._plugins.where((ProjectMod plugin) => !_added.containsKey(plugin.key)),
  ]..sort((ProjectMod a, ProjectMod b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  List<ProjectMod>? _mods;

  List<ModContent> get contents => _contents ??= <ModContent>[for (final ProjectMod mod in mods) ...mod.contents];
  List<ModContent>? _contents;

  Map<String, Uint8List> get media => _media ??= <String, Uint8List>{for (final ProjectMod mod in mods) ...mod.jar.media};
  Map<String, Uint8List>? _media;

  ProjectMod? at(String key) => mods.where((ProjectMod mod) => mod.key == key).firstOrNull;

  void _change() => _mods = _contents = _media = null;

  /// The land that a server [list]s, when a mod of the project came with it.
  KeptLand? landOf(Json list) => _added.values.map((ProjectMod mod) => mod.land).nonNulls.where((KeptLand land) => land.stored.key == KeptLand.keyOf(list)).firstOrNull;

  /// Store jobs run one after the other, in the order they were asked for.
  Future<T> _next<T>(Future<T> Function() job) {
    final Future<T> result = _turn.then((_) => job());
    _turn = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  /// Reads the stored mods and answers with the keys of those it could not read.
  Future<List<String>> open(void Function() changed) async {
    final ModStore? store = _store;
    if (store == null) return const <String>[];
    opening = true;
    final List<String> lost = <String>[];
    try {
      final List<StoredMod> stored = await _next(() => store.load(_draft));
      for (final StoredMod each in stored.where(KeptLand.isOne)) {
        if (KeptLand.again(each) case final KeptLand land) _lands[each.key] = land;
      }
      for (final StoredMod each in stored) {
        if (KeptLand.isOne(each) || _added.containsKey(each.key)) continue;
        ProjectMod? mod;
        try {
          mod = ProjectMod.again(each, await _read(each.archive), _lands);
        } on FormatException {
          mod = null;
        }
        if (mod == null) {
          lost.add(each.key);
        } else if (!_added.containsKey(each.key) && !_isRemoved(each.key)) {
          _added[each.key] = mod;
          _change();
          changed();
        }
      }
    } finally {
      opening = false;
      _sweep();
      changed();
    }
    return lost;
  }

  bool _isRemoved(String key) => _removed.any(((Pack, Pack, ProjectMod) each) => each.$3.key == key);

  /// Adds [mod] or replaces the one with its key. False when it stays only until Studio closes.
  Future<bool> put(ProjectMod mod) {
    _removed.removeWhere(((Pack, Pack, ProjectMod) each) => each.$3.key == mod.key);
    mod.built.addAll(_added[mod.key]?.built ?? const <(ModPart, String), Built>{});
    _added[mod.key] = mod;
    _change();
    final Future<bool> kept = _keep(mod);
    _sweep();
    return kept;
  }

  Future<bool> _keep(ProjectMod mod) async {
    final ModStore? store = _store;
    if (store == null || mod.stored == null) return true;
    try {
      return await _next(() async => await _keepLand(store, mod.land) && await store.keep(_draft, mod.stored!));
    } on Object {
      return false;
    }
  }

  Future<bool> _keepLand(ModStore store, KeptLand? land) async {
    if (land == null || _lands.containsKey(land.stored.key)) return true;
    if (!await store.keep(_draft, land.stored)) return false;
    _lands[land.stored.key] = land;
    return true;
  }

  /// Takes the lands out of the store that no mod has any more.
  void _sweep() {
    final ModStore? store = _store;
    if (store == null || opening) return;
    _next(() async {
      final Set<String> used = <String>{for (final ProjectMod mod in _added.values) ?mod.land?.stored.key};
      for (final String key in _lands.keys.where((String key) => !used.contains(key)).toList()) {
        _lands.remove(key);
        await store.drop(_draft, key);
      }
    }).ignore();
  }

  /// Stores what was built from [mod] and still [lives] in the pack. False when there is no room.
  Future<bool> keepBuilt(ProjectMod mod, bool Function(ModPart part, String key) lives) async {
    final ModStore? store = _store;
    if (store == null || mod.stored == null) return true;
    final String text = mod._written(lives);
    try {
      return await _next(() => store.keepBuilt(_draft, mod.key, text));
    } on Object {
      return false;
    }
  }

  /// [before] and [after] are the pack with and without what it took from [mod].
  void remove(ProjectMod mod, Pack before, Pack after) {
    _removed.add((before, after, mod));
    _takeAway(mod);
  }

  void _takeAway(ProjectMod mod) {
    _added.remove(mod.key);
    _change();
    final ModStore? store = _store;
    if (store != null) _next(() => store.drop(_draft, mod.key)).ignore();
    _sweep();
  }

  Future<bool> _keepAll(ProjectMod mod) async => await _keep(mod) && (mod.built.isEmpty || await keepBuilt(mod, (_, _) => true));

  /// An undo brings a removed mod back, and a redo takes it away again.
  bool follow(History history) {
    bool changed = false;
    for (final (Pack before, Pack after, ProjectMod mod) in _removed) {
      final int step = history.versions.indexWhere((Pack version) => identical(version, after));
      final bool there = step < 0 ? identical(history.current, before) : history.index < step;
      if (there == _added.containsKey(mod.key) || !there && step < 0) continue;
      changed = true;
      if (there) {
        _added[mod.key] = mod;
        _change();
        unawaited(_keepAll(mod));
      } else {
        _takeAway(mod);
      }
    }
    return changed;
  }

  /// Files that another program changed gave every step of the history another pack.
  void carry(Map<Pack, Pack> moved) {
    for (int i = 0; i < _removed.length; i++) {
      final (Pack before, Pack after, ProjectMod mod) = _removed[i];
      _removed[i] = (moved[before] ?? before, moved[after] ?? after, mod);
    }
  }

  /// Another window took the draft over, so this one goes on under a new id.
  Future<bool> move(String draft) async {
    if (draft == _draft) return true;
    _draft = draft;
    _lands.clear();
    final List<bool> kept = await Future.wait(_added.values.map(_keepAll));
    return !kept.contains(false);
  }

  set plugins(List<ModContent> plugins) {
    if (plugins.isEmpty && _plugins.isEmpty) return;
    _plugins = <ProjectMod>[for (final ModContent plugin in plugins) ProjectMod.plugin(plugin)];
    _change();
  }
}
