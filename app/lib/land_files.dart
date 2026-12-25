/// The files that describe land, by registry and key, with their tags and everything they refer to.
library;

import 'dart:typed_data';

import 'atlas.dart' show Json;
import 'mod_json.dart';

/// Folders that Minecraft renamed, with their present name.
const Map<String, String> _renamed = <String, String>{
  'configured_feature': 'feature',
  'configured_carver': 'carver',
  'blocks': 'block',
  'items': 'item',
  'entity_types': 'entity_type',
  'structures': 'structure',
};

/// Where [path] belongs: the registry, the key and whether it is a tag.
({String registry, String key, bool tag})? landKey(String path) {
  final List<String> parts = path.split('/');
  if (parts.length < 4 || parts.first != 'data') return null;
  final bool tag = parts[2] == 'tags';
  int at = tag ? 3 : 2;
  if (parts[at] == 'worldgen') at++;
  // The loaders keep theirs one folder deeper.
  final bool deeper = !tag && const <String>{'forge', 'neoforge', 'lithostitched'}.contains(parts[at]);
  if (parts.length < at + (deeper ? 3 : 2)) return null;
  final String registry = deeper ? '${parts[at]}/${parts[++at]}' : parts[at], name = parts.sublist(at + 1).join('/');
  final int end = name.lastIndexOf('.');
  if (end <= 0) return null;
  return (registry: _renamed[registry] ?? registry, key: '${parts[1]}:${name.substring(0, end)}', tag: tag);
}

/// The settings that hold other features.
final RegExp featureKey = RegExp(r'^(?:features?|default|feature_true|feature_false|.*_feature)$');

/// Layers of files, where a later one replaces entries of an earlier one and adds to its tags.
class LandFiles {
  static const int _maxNodes = 20000;
  final Map<String, Map<String, Uint8List>> _entries = <String, Map<String, Uint8List>>{};
  final Map<String, Map<String, List<Uint8List>>> _tags = <String, Map<String, List<Uint8List>>>{};
  final Map<String, Json?> _read = <String, Json?>{};
  final Map<String, Set<String>> _members = <String, Set<String>>{};
  final Map<String, List<String>> _listed = <String, List<String>>{};
  final Map<String, _Whole> _wholes = <String, _Whole>{};
  final Set<String> _open = <String>{};

  LandFiles(Iterable<Map<String, Uint8List>> layers) {
    for (final Map<String, Uint8List> layer in layers) {
      layer.forEach((String path, Uint8List file) {
        final ({String registry, String key, bool tag})? at = landKey(path);
        if (at == null) return;
        if (at.tag) {
          ((_tags[at.registry] ??= <String, List<Uint8List>>{})[at.key] ??= <Uint8List>[]).add(file);
        } else {
          (_entries[at.registry] ??= <String, Uint8List>{})[at.key] = file;
        }
      });
    }
  }

  List<String> keys(String registry) => (_entries[registry]?.keys.toList() ?? <String>[])..sort();
  bool has(String registry, String key) => _entries[registry]?.containsKey(key) ?? false;
  Json? entry(String registry, String key) =>
      _read.putIfAbsent('$registry $key', () => modJson(_entries[registry]?[key]));

  List<String> tags(String registry) => (_tags[registry]?.keys.toList() ?? <String>[])..sort();

  /// The members of a tag without the #. Null for a tag that nobody describes.
  Set<String>? members(String registry, String tag) {
    final String id = fullId(tag);
    if (_tags[registry]?.containsKey(id) ?? false) return _expand(registry, id);
    // The loaders have tags of their own for what Minecraft calls the same.
    if (const <String>{'c', 'forge', 'neoforge'}.contains(namespaceOf(id)) && id.contains(':is_')) {
      final String own = 'minecraft${id.substring(id.indexOf(':'))}';
      if (_tags[registry]?.containsKey(own) ?? false) return _expand(registry, own);
    }
    return null;
  }

  Set<String> _expand(String registry, String tag) => _members.putIfAbsent('$registry $tag', () {
    final Set<String> seen = <String>{tag}, found = <String>{};
    for (final List<String> open = <String>[tag]; open.isNotEmpty;) {
      for (final String id in _direct(registry, open.removeLast())) {
        if (!id.startsWith('#')) {
          found.add(id);
        } else if (seen.add(id.substring(1))) {
          open.add(id.substring(1));
        }
      }
    }
    return found;
  });

  /// What the files of a tag list, where a tag keeps its #.
  List<String> _direct(String registry, String tag) => _listed.putIfAbsent('$registry $tag', () {
    final List<String> found = <String>[];
    for (final Uint8List file in _tags[registry]?[tag] ?? const <Uint8List>[]) {
      final Json? json = modJson(file);
      if (json == null) continue;
      if (json['replace'] == true) found.clear();
      for (final Object? value in asList(json['values'])) {
        final Object? id = value is Json ? value['id'] : value;
        if (id is! String || id.isEmpty) continue;
        found.add(id.startsWith('#') ? '#${fullId(id.substring(1))}' : fullId(id));
      }
    }
    return found;
  });

  /// The ids that a list, a single id or a tag names.
  Set<String> holders(String registry, Object? value) => <String>{
    for (final Object? each in asList(value))
      if (each is String)
        if (each.startsWith('#')) ...?members(registry, each.substring(1)) else fullId(each),
  };

  /// A placed feature with everything it refers to in place: `feature` and `placement`.
  Json? placed(String key) => _whole('placed_feature', key)?.json;

  /// A feature the same way, with its settings beside its type.
  Json? feature(String key) => _whole('feature', key)?.json;

  /// A block state provider, or null when [key] is only a block.
  Json? provider(String key) => _whole('block_state_provider', key)?.json;

  _Whole? _whole(String registry, String key) {
    final String id = fullId(key), name = '$registry $id';
    if (_open.contains(name)) return null;
    final _Whole? known = _wholes[name];
    if (known != null) return known;
    final Json? raw = entry(registry, id);
    if (raw == null) return null;
    _open.add(name);
    final _Whole result = _wholes[name] = _Whole();
    result.json = (registry == 'feature' ? _feature(raw, result) : _walk(raw, result)) as Json;
    _open.remove(name);
    return result;
  }

  Object? _feature(Json raw, _Whole into) {
    final Object? type = raw['type'], config = raw['config'];
    return _walk(<String, dynamic>{
      'type': type is String ? fullId(type) : '',
      if (config is Json) ...<String, dynamic>{...config}..remove('type') else ...<String, dynamic>{...raw}..remove('type'),
    }, into);
  }

  static final RegExp _providerKey = RegExp(r'^(?:.*provider|to_place|ground_state|then|fallback)$');

  Object? _walk(Object? value, _Whole into, [String key = '']) {
    into.nodes++;
    if (value is List) {
      return <Object?>[
        for (final Object? each in value)
          if (key == 'features' && each is String && each.startsWith('#'))
            for (final String member in members('feature', each.substring(1)) ?? const <String>{}) _reference(member, into, bare: false)
          else
            each is String && key == 'features' ? _reference(each, into, bare: false) : _walk(each, into, key),
      ];
    }
    if (value is! Json) return value;
    final bool bare = value.containsKey('placement');
    final Object? type = value['type'];
    return <String, dynamic>{
      for (final MapEntry<String, dynamic> field in value.entries)
        field.key: switch (field.value) {
          final String id when featureKey.hasMatch(field.key) => _reference(id, into, bare: bare),
          final String id when field.key == 'data' && key == 'features' => _reference(id, into, bare: false),
          final String id when _providerKey.hasMatch(field.key) => _insert(_whole('block_state_provider', id), id, into),
          final Json inline when featureKey.hasMatch(field.key) && !inline.containsKey('feature') && inline.containsKey('type') =>
            _feature(inline, into),
          final Object? other => _walk(other, into, field.key == 'data' ? key : field.key),
        },
      if (type is String) 'type': fullId(type),
    };
  }

  /// [bare] says that a placement stands beside the reference, so that it names a feature.
  Object? _reference(String id, _Whole into, {required bool bare}) {
    final _Whole? first = _whole(bare ? 'feature' : 'placed_feature', id);
    return _insert(first ?? _whole(bare ? 'placed_feature' : 'feature', id), id, into);
  }

  Object? _insert(_Whole? found, String id, _Whole into) {
    // A reference stays a name where there is nothing to put, in a circle and past the limit.
    if (found == null || into.nodes + found.nodes > _maxNodes) return id;
    into.nodes += found.nodes;
    return found.json;
  }
}

class _Whole {
  Json json = const <String, dynamic>{};

  /// How much it is with everything inside it, however often it occurs there.
  int nodes = 0;
}
