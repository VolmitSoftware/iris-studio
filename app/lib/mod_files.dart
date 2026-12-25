/// The files of a mod jar or a datapack that Studio reads. Classes, sounds and the like stay packed.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'atlas.dart' show Json;
import 'mod_json.dart';
import 'pack_files.dart' show checkPath;
import 'zip.dart';

const int _maxFile = 32 << 20, _maxTotal = 256 << 20, _maxDepth = 4, _maxJars = 256;
const String _meta = 'pack.mcmeta', _manifest = 'META-INF/MANIFEST.MF', _fabric = 'fabric.mod.json';
const List<String> _tomls = <String>['META-INF/neoforge.mods.toml', 'META-INF/mods.toml'];
final RegExp _inner = RegExp(r'^META-INF/(jars|jarjar)/[^/]+\.jar$');

final RegExp _data = RegExp(
  r'^data/[^/]+/(?:(?:worldgen|tags|dimension|dimension_type|(?:neo)?forge/biome_modifier|lithostitched|context_(?:int|float)_provider)/.+\.json|structures?/.+\.nbt)$',
);
final RegExp _assets = RegExp(
  r'^assets/(?!minecraft/)[^/]+/(?:(?:blockstates|models|items)/.+\.json|textures/(?:block|item)/.+\.(?:png|png\.mcmeta)|lang/en_us\.json)$',
);

/// Patterns of files that a pack hides in the packs below it. One that is missing fits everything.
typedef PackFilter = ({String? namespace, String? path});

typedef _Mod = ({String id, String name, String version, String? game});

/// One jar or datapack, and the jars inside it.
class ModUnit {
  /// The id of the mod. Empty when the file does not tell one.
  final String id, name, version;
  final bool datapack;

  /// The data format of a datapack, no newer than the one it is read for.
  final int? format;

  /// The version of Minecraft that a mod is written for, as far as it says.
  final String? game;
  final List<PackFilter> filter;

  /// By path, as the running version of Minecraft sees them.
  final Map<String, Uint8List> files;
  final List<ModUnit> inner;

  /// The same mod without everything that Studio does not read.
  final Uint8List archive;
  const ModUnit._({
    required this.id,
    required this.name,
    required this.version,
    required this.datapack,
    required this.format,
    required this.game,
    required this.filter,
    required this.files,
    required this.inner,
    required this.archive,
  });

  /// [dataFormat] and [resourceFormat] choose the overlays.
  factory ModUnit.read(Uint8List bytes, {required int dataFormat, required int resourceFormat}) =>
      _Reader(dataFormat, resourceFormat).unit(bytes, 0);

  /// This one, then the ones inside.
  Iterable<ModUnit> get all => <ModUnit>[this].followedBy(inner.expand((ModUnit unit) => unit.all));

  /// The files of all of them. The outer jar wins.
  Map<String, Uint8List> where(bool Function(String path) wanted) {
    final Map<String, Uint8List> found = <String, Uint8List>{};
    for (final ModUnit unit in all) {
      for (final MapEntry<String, Uint8List> file in unit.files.entries) {
        if (wanted(file.key)) found.putIfAbsent(file.key, () => file.value);
      }
    }
    return Map<String, Uint8List>.fromEntries(
      found.entries.toList()
        ..sort((MapEntry<String, Uint8List> a, MapEntry<String, Uint8List> b) => a.key.compareTo(b.key)),
    );
  }
}

/// The texture files that a model names.
Iterable<String> modelTextures(Json model) sync* {
  for (final Object? value in (asJson(model['textures']) ?? const <String, dynamic>{}).values) {
    final Object? name = value is Json ? value['sprite'] : value;
    if (name is! String || name.startsWith('#') || name.isEmpty) continue;
    final String id = fullId(name);
    yield 'assets/${namespaceOf(id)}/textures/${id.substring(id.indexOf(':') + 1)}.png';
  }
}

class _Reader {
  final int _dataFormat, _resourceFormat;
  int _left = _maxTotal, _jars = _maxJars;
  _Reader(this._dataFormat, this._resourceFormat);

  Uint8List? _take(ZipEntry? entry) {
    if (entry == null || entry.size > _maxFile || entry.size > _left) return null;
    try {
      final Uint8List bytes = entry.inflate();
      _left -= bytes.length;
      return bytes;
    } on Object {
      // A damaged file is left out, whatever the decoder makes of it.
      return null;
    }
  }

  ModUnit unit(Uint8List bytes, int depth) {
    final Map<String, ZipEntry> entries = _entries(bytes);
    final Map<String, Uint8List> kept = <String, Uint8List>{};
    Uint8List? keep(String path) {
      final Uint8List? own = kept[path] ?? _take(entries[path]);
      return own == null ? null : kept[path] = own;
    }

    final Json? meta = modJson(keep(_meta)), fabric = modJson(keep(_fabric));
    final _Mod? mod = _describe(fabric, keep);
    final Json? pack = asJson(meta?['pack']);
    // The pack format of a mod is often years old, and nothing reads it there.
    final int? newest = mod == null ? _range(pack, 'supported_formats').$2 ?? _major(pack?['pack_format']) : null;
    final int format = newest == null || _dataFormat >= 0 && _dataFormat < newest ? _dataFormat : newest;
    final List<({String folder, bool data, bool assets})> overlays = _overlays(meta, format);
    final List<String> tops = <String>['', for (final ({String folder, bool data, bool assets}) each in overlays) '${each.folder}/'];
    for (final String top in tops) {
      final Set<String> pictures = <String>{};
      for (final String path in entries.keys) {
        if (!path.startsWith(top)) continue;
        final String local = path.substring(top.length);
        if (!_data.hasMatch(local) && !_assets.hasMatch(local)) continue;
        final Uint8List? file = keep(path);
        if (file == null || !local.startsWith('assets/') || !local.contains('/models/') || !local.endsWith('.json')) continue;
        final Json? model = modJson(file);
        if (model != null) pictures.addAll(modelTextures(model));
      }
      for (final String picture in pictures) {
        if (picture.startsWith('assets/minecraft/')) continue;
        for (final String path in <String>['$top$picture', '$top$picture.mcmeta']) {
          if (entries.containsKey(path)) keep(path);
        }
      }
    }

    final List<ModUnit> inner = <ModUnit>[];
    if (depth < _maxDepth) {
      for (final String path in _innerJars(entries, fabric)) {
        if (_jars-- <= 0) break;
        final Uint8List? jar = _take(entries[path]);
        if (jar == null) continue;
        try {
          final ModUnit unit = this.unit(jar, depth + 1);
          if (unit.inner.isEmpty && !unit.files.keys.any(_isContent)) continue;
          inner.add(unit);
          kept[path] = unit.archive;
        } on FormatException {
          continue;
        }
      }
    }

    final Map<String, Uint8List> files = <String, Uint8List>{
      for (final MapEntry<String, Uint8List> file in kept.entries)
        if (_isContent(file.key)) file.key: file.value,
    };
    for (final ({String folder, bool data, bool assets}) overlay in overlays) {
      for (final MapEntry<String, Uint8List> file in kept.entries) {
        if (!file.key.startsWith('${overlay.folder}/')) continue;
        final String local = file.key.substring(overlay.folder.length + 1);
        if (local.startsWith('data/') ? overlay.data : overlay.assets) files[local] = file.value;
      }
    }
    final String own = switch (pack?['id']) {
      final String id when RegExp(r'^[a-z0-9_.\-]+$').hasMatch(id) => id,
      _ => '',
    };
    final List<String> order = kept.keys.toList()..sort();
    return ModUnit._(
      id: mod?.id ?? own,
      name: mod?.name ?? titleOf(own),
      version: mod?.version ?? '',
      datapack: mod == null,
      format: mod == null && format >= 0 ? format : null,
      game: mod?.game,
      filter: <PackFilter>[
        for (final Object? each in asList(asJson(meta?['filter'])?['block']))
          if (asJson(each) case final Json block) (namespace: block['namespace']?.toString(), path: block['path']?.toString()),
      ],
      files: files,
      inner: inner,
      archive: writeZip(<String, Uint8List>{for (final String path in order) path: kept[path]!}, modified: DateTime(1980)),
    );
  }

  static bool _isContent(String path) => path.startsWith('data/') || path.startsWith('assets/');

  Map<String, ZipEntry> _entries(Uint8List bytes) {
    final Map<String, ZipEntry> entries = <String, ZipEntry>{};
    for (final ZipEntry entry in zipDirectory(bytes)) {
      if (entry.folder || entry.link) continue;
      try {
        checkPath(entry.name);
      } on FormatException {
        continue;
      }
      entries.putIfAbsent(entry.name, () => entry);
    }
    // A datapack from a download page often lies in a folder of its own.
    if (entries.containsKey(_meta) || entries.keys.any((String path) => path.startsWith('data/') || path.startsWith('META-INF/'))) {
      return entries;
    }
    final String? top = entries.keys.where((String path) => path.endsWith('/$_meta')).fold(null, (String? best, String path) {
      return best == null || path.length < best.length ? path : best;
    });
    if (top == null) return entries;
    final String folder = top.substring(0, top.length - _meta.length);
    return <String, ZipEntry>{
      for (final MapEntry<String, ZipEntry> entry in entries.entries)
        if (entry.key.startsWith(folder)) entry.key.substring(folder.length): entry.value,
    };
  }

  Iterable<String> _innerJars(Map<String, ZipEntry> entries, Json? fabric) => <String>{
    ...entries.keys.where(_inner.hasMatch),
    for (final Object? jar in asList(fabric?['jars']))
      if (asJson(jar)?['file'] case final String path when entries.containsKey(path) && path.endsWith('.jar')) path,
  };

  /// The overlays without a condition. Only the mod itself knows whether a condition holds.
  List<({String folder, bool data, bool assets})> _overlays(Json? meta, int format) => <({String folder, bool data, bool assets})>[
    for (final Object? each in asList(asJson(meta?['overlays'])?['entries']))
      if (each case {'directory': final String folder} when RegExp(r'^[-_a-zA-Z0-9.]+$').hasMatch(folder))
        (folder: folder, data: _covers(each as Json, format), assets: _covers(each, _resourceFormat)),
  ];

  static bool _covers(Json overlay, int format) {
    final (int? least, int? most) = _range(overlay, 'formats');
    return least != null && most != null && least <= format && format <= most;
  }

  static int? _major(Object? value) => switch (value) {
    final num format || [final num format, ...] => format.toInt(),
    _ => null,
  };

  /// The formats that [holder] names, in the present form or in the older one under [older].
  static (int?, int?) _range(Json? holder, String older) {
    final Object? formats = holder?[older];
    final (Object? low, Object? high) = switch (formats) {
      {'min_inclusive': final Object? low, 'max_inclusive': final Object? high} => (low, high),
      [final num low, final num high] => (low, high),
      _ => (formats, formats),
    };
    return (_major(holder?['min_format'] ?? low), _major(holder?['max_format'] ?? high));
  }

  _Mod? _describe(Json? fabric, Uint8List? Function(String path) keep) {
    if (fabric?['id'] case final String id when id.isNotEmpty) {
      return (
        id: id,
        name: '${fabric!['name'] ?? titleOf(id)}',
        version: '${fabric['version'] ?? ''}',
        game: lowestVersion(asList(asJson(fabric['depends'])?['minecraft']).join(' ')),
      );
    }
    for (final String path in _tomls) {
      final Uint8List? file = keep(path);
      if (file == null) continue;
      final List<_Table> tables = _tables(utf8.decode(file, allowMalformed: true));
      final Map<String, String>? mod = tables.where((_Table table) => table.name == 'mods').firstOrNull?.values;
      final String? id = mod?['modId'];
      if (id == null) continue;
      String version = mod!['version'] ?? '';
      if (version.contains(r'${')) version = _jarVersion(keep(_manifest)) ?? '';
      String? needs(String other) => tables
          .where((_Table table) => table.name.startsWith('dependencies') && table.values['modId'] == other)
          .map((_Table table) => lowestVersion(table.values['versionRange'] ?? ''))
          .nonNulls
          .firstOrNull;
      final String? loader = needs('neoforge');
      return (
        id: id,
        name: mod['displayName'] ?? titleOf(id),
        version: version,
        game: needs('minecraft') ?? (loader == null ? null : gameOfNeoForge(loader)),
      );
    }
    return null;
  }

  static String? _jarVersion(Uint8List? manifest) {
    if (manifest == null) return null;
    final String text = utf8.decode(manifest, allowMalformed: true).replaceAll(RegExp(r'\r?\n '), '');
    return RegExp(r'^Implementation-Version: *(.+?) *$', multiLine: true).firstMatch(text)?[1];
  }
}

/// The lower end of a version range of Maven or of Fabric, or null when it has none.
String? lowestVersion(String range) {
  final Iterable<String> lows = RegExp(r'(<=?|,)?\s*(\d+(?:\.\d+)*)')
      .allMatches(range)
      .where((RegExpMatch each) => each[1] == null)
      .map((RegExpMatch each) => each[2]!);
  return lows.fold(null, (String? best, String each) => best == null || _compare(each, best) < 0 ? each : best);
}

List<int> _numbers(String version) => <int>[for (final String part in version.split('.')) int.tryParse(part) ?? 0];

int _compare(String a, String b) {
  final List<int> left = _numbers(a), right = _numbers(b);
  for (int i = 0; i < left.length || i < right.length; i++) {
    final int gap = (i < left.length ? left[i] : 0) - (i < right.length ? right[i] : 0);
    if (gap != 0) return gap;
  }
  return 0;
}

/// NeoForge 21.1.219 is for Minecraft 1.21.1, and 26.1.2.75 is for 26.1.2.
String gameOfNeoForge(String version) {
  final List<String> parts = version.split('.');
  final bool yearly = _numbers(version).first >= 26;
  final List<String> game = <String>[if (!yearly) '1', ...parts.take(yearly ? 3 : 2)];
  while (game.length > 2 && game.last == '0') {
    game.removeLast();
  }
  return game.join('.');
}

typedef _Table = ({String name, Map<String, String> values});

/// The texts of each `[[table]]`. The rest of TOML has no use here.
List<_Table> _tables(String toml) {
  final List<_Table> found = <_Table>[];
  final RegExp token = RegExp(
    r'''"""([\s\S]*?)"""|\'\'\'([\s\S]*?)\'\'\'|"((?:[^"\\\n]|\\.)*)"|'([^'\n]*)'|#[^\n]*|\[\[?\s*([^\]\n]+?)\s*\]\]?|([A-Za-z0-9_\-]+)\s*=|\n''',
  );
  bool start = true;
  String? key;
  for (final RegExpMatch match in token.allMatches(toml)) {
    if (match[0] == '\n') {
      start = true;
      key = null;
      continue;
    }
    if (match[5] case final String table when start) {
      found.add((name: table, values: <String, String>{}));
    } else if (match[6] case final String name when start) {
      key = name;
    } else if (match[1] ?? match[2] ?? match[3] ?? match[4] case final String text when key != null && found.isNotEmpty) {
      found.last.values.putIfAbsent(
        key,
        () => match[3] == null ? text.trim() : text.replaceAllMapped(RegExp(r'\\(.)'), (Match each) => each[1]!),
      );
      key = null;
    }
    start = false;
  }
  return found;
}
