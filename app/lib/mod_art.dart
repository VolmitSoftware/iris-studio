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
}
