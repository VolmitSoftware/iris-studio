/// Reads the content of a mod jar or a datapack.
library;

import 'dart:typed_data';

import 'atlas.dart' show Json;
import 'mod_captured.dart';
import 'mod_content.dart';
import 'mod_files.dart';
import 'mod_json.dart';
import 'mod_land.dart';
import 'vanilla_land.dart';

/// Everything of one file that Studio needs. Plain data, so another thread can make it.
class ModJar {
  /// Names the file itself: the outer mod, or the namespace that a datapack mostly fills.
  final String id;

  /// One for each namespace with content.
  final List<ModContent> mods;

  /// Blockstates, models, items and textures by their path in the jar, such as
  /// `assets/create/models/block/zinc_ore.json`.
  final Map<String, Uint8List> media;

  /// The files that describe land, by their path in the jar and as they are: `data/terralith/worldgen/noise/...`.
  final Map<String, Uint8List> data;

  /// The jar cut to what Studio reads. Reading it gives the same again.
  final Uint8List archive;

  /// For a datapack, the data format that its files are written in.
  final int? format;

  /// For a mod, the version of Minecraft that its files are written for. Null when it does not say.
  final String? game;
  final List<PackFilter> filter;

  /// The land of the connected server that the mod runs on. Null for a file.
  final CapturedLand? server;
  const ModJar({
    required this.id,
    required this.mods,
    required this.media,
    required this.data,
    required this.archive,
    this.format,
    this.game,
    this.filter = const <PackFilter>[],
    this.server,
  });
}

/// Throws a [FormatException] when [jar] is no archive. Files that cannot be read are left out.
/// Without [vanilla], references to Minecraft's own tags and features stay open.
Future<ModJar> readModJar(Uint8List jar, {VanillaLand? vanilla}) async {
  final VanillaLand base = vanilla ?? VanillaLand.none;
  final ModUnit outer = ModUnit.read(jar, dataFormat: base.dataFormat, resourceFormat: base.resourceFormat);
  final List<ModUnit> units = outer.all.toList();
  final Map<String, Uint8List> assets = outer.where((String path) => path.startsWith('assets/'));
  final Map<String, _Assets> looks = <String, _Assets>{};
  assets.forEach((String path, Uint8List file) {
    final int end = path.indexOf('/', 7);
    (looks[path.substring(7, end)] ??= _Assets()).add(path.substring(end + 1), file);
  });
  final Map<String, ModLand> lands = readLand(<Map<String, Uint8List>>[
    for (final ModUnit unit in units.reversed) unit.files,
  ], base);

  final List<ModContent> mods = <ModContent>[];
  for (final String id in <String>{...looks.keys, ...lands.keys}.toList()..sort()) {
    final ModUnit unit = units.where((ModUnit unit) => unit.id == id).firstOrNull ??
        units.firstWhere((ModUnit unit) => unit.files.keys.any((String path) => path.startsWith('assets/$id/') || path.startsWith('data/$id/')));
    final _Assets look = looks[id] ?? _Assets();
    final ModLand land = lands[id] ?? ModLand.none;
    final ModContent mod = look.content(
      id,
      name: unit.id == id ? unit.name : titleOf(id),
      version: unit.version,
      source: unit.datapack ? ModSource.datapack : ModSource.jar,
      land: land,
    );
    if (mod.blocks.isEmpty && mod.items.isEmpty && mod.entities.isEmpty && !lands.containsKey(id)) continue;
    mods.add(mod);
  }
  final Map<String, Uint8List> data = outer.where((String path) => path.startsWith('data/'));
  return ModJar(
    id: outer.id.isEmpty ? _mainNamespace(data.keys.followedBy(assets.keys)) : outer.id,
    mods: mods,
    media: <String, Uint8List>{
      for (final MapEntry<String, Uint8List> file in assets.entries)
        if (!file.key.contains('/lang/')) file.key: file.value,
    },
    data: data,
    archive: outer.archive,
    format: outer.format,
    game: outer.game,
    filter: outer.filter,
  );
}

String _mainNamespace(Iterable<String> paths) {
  final Map<String, int> counts = <String, int>{};
  for (final String path in paths) {
    final String id = path.split('/')[1];
    counts[id] = (counts[id] ?? 0) + 1;
  }
  final List<String> order = counts.keys.toList()..sort((String a, String b) => a == 'minecraft' ? 1 : b == 'minecraft' ? -1 : counts[b]!.compareTo(counts[a]!));
  return order.firstOrNull ?? 'unknown';
}

/// The assets of one namespace.
class _Assets {
  final Map<String, Map<String, List<String>>> _blocks = <String, Map<String, List<String>>>{};
  final List<String> _items = <String>[], _models = <String>[];
  Json _names = const <String, dynamic>{};

  void add(String path, Uint8List file) {
    if (path == 'lang/en_us.json') {
      _names = modJson(file) ?? _names;
    } else if (path.startsWith('blockstates/')) {
      final Json? state = modJson(file);
      if (state != null) _blocks[_name(path, 'blockstates/')] = blockProperties(state);
    } else if (path.startsWith('items/')) {
      _items.add(_name(path, 'items/'));
    } else if (path.startsWith('models/item/')) {
      _models.add(_name(path, 'models/item/'));
    }
  }

  static String _name(String path, String folder) => path.substring(folder.length, path.lastIndexOf('.'));

  String? _title(String kind, String id, String path) =>
      _names['$kind.$id.${path.replaceAll('/', '.')}'] is String ? _names['$kind.$id.${path.replaceAll('/', '.')}'] as String : null;

  ModContent content(String id, {required String name, required String version, required ModSource source, required ModLand land}) {
    final bool named = _names.keys.any((String key) => key.startsWith('item.$id.') || key.startsWith('block.$id.'));
    // Jars from before item definitions also keep the parts of an item as models.
    final List<String> items = _items.isNotEmpty || !named
        ? (_items.isNotEmpty ? _items : _models)
        : <String>[for (final String item in _models) if (_title('item', id, item) != null || _title('block', id, item) != null) item];
    final List<String> entities = <String>[
      for (final MapEntry<String, dynamic> each in _names.entries)
        if (each.key.split('.') case ['entity', final String space, final String entity] when space == id && each.value is String && entity.isNotEmpty) entity,
    ]..sort();
    final Map<String, String> titles = <String, String>{};
    void entitle(Iterable<String> paths, List<String> kinds) {
      for (final String path in paths) {
        for (final String kind in kinds) {
          if (_title(kind, id, path) case final String title) titles.putIfAbsent('$id:$path', () => title);
        }
      }
    }

    entitle(_blocks.keys, const <String>['block']);
    entitle(items, const <String>['item', 'block']);
    entitle(entities, const <String>['entity']);
    entitle(<String>[for (final String key in land.biomes.keys) key.substring(id.length + 1)], const <String>['biome']);
    return ModContent(
      id: id,
      name: name,
      version: version,
      source: source,
      blocks: <String, Map<String, List<String>>>{for (final MapEntry<String, Map<String, List<String>>> each in _blocks.entries) '$id:${each.key}': each.value},
      items: <String>[for (final String item in items) '$id:$item'],
      entities: <String>[for (final String entity in entities) '$id:$entity'],
      titles: titles,
      land: land,
    );
  }
}

/// The values that each property has in a blockstate file.
Map<String, List<String>> blockProperties(Json blockstate) {
  final Map<String, Set<String>> found = <String, Set<String>>{};
  void add(String property, String value) {
    if (property.isEmpty) return;
    for (final String each in value.split('|')) {
      (found[property] ??= <String>{}).add(each.startsWith('!') ? each.substring(1) : each);
    }
  }

  for (final String variant in (asJson(blockstate['variants']) ?? const <String, dynamic>{}).keys) {
    for (final String pair in variant.split(',')) {
      final int split = pair.indexOf('=');
      if (split > 0) add(pair.substring(0, split).trim(), pair.substring(split + 1).trim());
    }
  }
  void condition(Object? when) {
    if (when is List) {
      when.forEach(condition);
    } else if (when is Json) {
      when.forEach((String key, Object? value) => value is List || value is Json ? condition(value) : add(key, '$value'));
    }
  }

  for (final Object? part in asList(blockstate['multipart'])) {
    condition(asJson(part)?['when']);
  }
  return <String, List<String>>{
    for (final String property in found.keys.toList()..sort()) property: _whole(found[property]!),
  };
}

/// A part of a model is often only there for one value, while the block has the others too.
List<String> _whole(Set<String> values) {
  for (final List<String> all in const <List<String>>[
    <String>['true', 'false'], <String>['none', 'low', 'tall'], <String>['up', 'side', 'none'],
  ]) {
    if (all.toSet().containsAll(values)) return all;
  }
  return values.toList();
}
