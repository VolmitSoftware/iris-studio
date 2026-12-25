part of 'atlas.dart';

/// What an [Atlas] calls [block]: its id without states, and without the namespace of the game.
String atlasName(String block) => _plain(block.split('[').first);

String _plain(String id) => id.startsWith('minecraft:') ? id.substring('minecraft:'.length) : id;

/// Where a file of the game or of a mod lies in its jar.
String _assetPath(String folder, String id, String ending) {
  final int colon = id.indexOf(':');
  return 'assets/${colon < 0 ? 'minecraft' : id.substring(0, colon)}/$folder/${id.substring(colon + 1)}.$ending';
}

/// Blockstates, models and textures of mods. The jars come from anywhere, so a file that cannot be read counts as
/// missing.
class _ModArt {
  final Map<String, Uint8List> files;
  final _BlockModels models;
  final Map<String, Map<String, String>> _usual = <String, Map<String, String>>{};
  _ModArt(this.files, Map<String, String> game, _IrisShapes iris)
    : models = _BlockModels((String path) => switch (files[path]) {
        final Uint8List file => utf8.decode(file, allowMalformed: true),
        null => game[path] ?? iris.common(path),
      });

  bool has(String block) => files.containsKey(_assetPath('blockstates', block, 'json'));

  /// Tried in this order. The jar does not say which value a block has when none is given.
  static const List<String> _first = <String>[
    'false', 'none', 'north', 'y', 'bottom', 'lower', 'straight', 'single', 'floor', 'left', 'normal', //
  ];

  Map<String, String> state(String block, Map<String, String> given) =>
      <String, String>{..._usual[block] ??= _usualState(block), ...given};

  Map<String, String> _usualState(String block) {
    final Map<String, Set<String>> values = <String, Set<String>>{};
    void add(String name, String value) => (values[name] ??= <String>{}).add(value);
    void read(Object? condition) {
      if (condition is! Json) return;
      for (final MapEntry<String, dynamic>(:String key, :Object? value) in condition.entries) {
        if (value is List<dynamic>) {
          value.forEach(read);
        } else {
          '$value'.split('|').forEach((String one) => add(key, one));
        }
      }
    }

    try {
      final Json rules = models._file('blockstates', block);
      for (final String variant in (rules['variants'] as Json?)?.keys ?? const <String>[]) {
        for (final String pair in variant.split(',')) {
          if (pair.split('=') case [final String name, final String value]) add(name, value);
        }
      }
      for (final Object? part in rules['multipart'] as List<dynamic>? ?? const <dynamic>[]) {
        if (part is Json) read(part['when']);
      }
    } on FormatException {
      return const <String, String>{};
    } on TypeError {
      return const <String, String>{};
    }
    return <String, String>{
      for (final MapEntry<String, Set<String>>(:String key, :Set<String> value) in values.entries)
        key: _first.firstWhere(value.contains, orElse: () => value.reduce(_less)),
    };
  }

  static String _less(String a, String b) => switch ((int.tryParse(a), int.tryParse(b))) {
    (final int x, final int y) => x <= y ? a : b,
    _ => a,
  };

  static const int _largest = 64;

  /// The first frame of a texture, as a square.
  Pixels texture(String id) {
    final Uint8List? file = files[_assetPath('textures', id, 'png')];
    if (file == null || file.length < 24) return Pixels(16, 16);
    final ByteData header = ByteData.sublistView(file);
    final int w = header.getUint32(16), h = header.getUint32(20);
    if (w == 0 || h == 0 || w > 4096 || h > 65536 || w * h > 1 << 22) return Pixels(16, 16);
    try {
      final Pixels whole = Pixels.decode(file);
      if (whole.rgba.length != w * h) return Pixels(16, 16);
      final Pixels frame = h > w && h % w == 0 ? Pixels.view(w, w, Uint32List.sublistView(whole.rgba, 0, w * w)) : whole;
      final int edge = math.min(math.max(frame.width, frame.height), _largest);
      return frame.scaled(edge, edge);
    } catch (_) {
      return Pixels(16, 16);
    }
  }

  /// Mods colour grey textures in their code, nearly always as plants.
  static bool grey(Pixels texture) {
    int seen = 0;
    for (final int p in texture.rgba) {
      if (p >>> 24 == 0) continue;
      final int r = p & 255, g = p >> 8 & 255, b = p >> 16 & 255;
      if (math.max(r, math.max(g, b)) - math.min(r, math.min(g, b)) > 12) return false;
      seen++;
    }
    return seen > 0;
  }

  /// The model that an item shows on its own, whatever it depends on.
  String? itemModel(String item) {
    String? first(Object? node, int depth) {
      if (depth > 12) return null;
      if (node case {'model': final String name}) return name;
      final Iterable<Object?> children = switch (node) {
        final Json map => map.values,
        final List<dynamic> list => list,
        _ => const <Object?>[],
      };
      for (final Object? child in children) {
        if (first(child, depth + 1) case final String name) return name;
      }
      return null;
    }

    final int colon = item.indexOf(':');
    if (files.containsKey(_assetPath('items', item, 'json'))) return first(models._file('items', item), 0);
    final String older = '${item.substring(0, colon + 1)}item/${item.substring(colon + 1)}';
    return files.containsKey(_assetPath('models', older, 'json')) ? older : null;
  }
}

extension ModPictures on Atlas {
  /// The picture of an item: its layers, or the block it is. Null when there is none.
  Pixels? item(String id) {
    final String name = _plain(id);
    if (!name.contains(':')) return knows(name) ? icon(name) : null;
    return _items.putIfAbsent(name, () => _item(name));
  }

  /// Whether [item] finds something to draw, as far as the names of files tell.
  bool showsItem(String id) {
    final String name = _plain(id);
    return knows(name) || name.contains(':') && _modded.itemModel(name) != null;
  }

  /// The picture of [item] when nothing is left to draw for it.
  Pixels? drawnItem(String id) => _items[_plain(id)];

  Pixels? _item(String id) {
    try {
      final String? model = _modded.itemModel(id);
      if (model != null) {
        final Json layers = _modded.models._model(_plain(model), <String>{})['textures'] as Json? ?? const <String, dynamic>{};
        Pixels? picture;
        for (int i = 0; layers['layer$i'] is String; i++) {
          final String layer = _plain(layers['layer$i'] as String);
          final Pixels drawn = texture(layer);
          if (picture == null) {
            picture = Pixels(drawn.width, drawn.height)..draw(drawn, 0, 0);
          } else {
            picture.draw(drawn.scaled(picture.width, picture.height), 0, 0);
          }
        }
        if (picture != null && !picture.blank) {
          final int times = math.max(1, _ModArt._largest ~/ picture.width);
          return picture.scaled(picture.width * times, picture.height * times);
        }
        final _Geometry built = _assemble(id, const <String, String>{}, _modded.models.parts(<String, dynamic>{'model': model}));
        if (built.planes.isNotEmpty) return _render(id, const <String, String>{}, 1, geometry: built);
      }
    } on FormatException {
      return null;
    } on TypeError {
      return null;
    }
    return knows(id) ? icon(id) : null;
  }
}
