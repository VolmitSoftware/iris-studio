part of 'pack.dart';

/// SnippetFolder.keyOf accepts both snippet/range/hills and snippet/hills.
/// The Iris loader adds the suffix, even if the reference contains a dot.
String? snippetFile(String type, String reference) {
  if (!reference.startsWith('snippet/')) return null;
  final name = reference.startsWith('$type/')
      ? reference.substring(type.length + 1)
      : reference.substring('snippet/'.length);
  if (name.isEmpty ||
      name.split('/').any((p) => p.isEmpty || p == '.' || p == '..')) {
    return null;
  }
  return '$type/$name.json';
}

/// What an entry of a list stands for: itself, or all that the snippet file it names holds.
List<Json> snippetEntries(Pack pack, String type, Object? entry, [Set<String> within = const <String>{}]) {
  if (entry is Json) return <Json>[entry];
  final String? file = entry is String ? snippetFile(type, entry) : null;
  final Uint8List? bytes = pack.files[file];
  if (file == null || bytes == null || within.contains(file)) return const <Json>[];
  try {
    return switch (jsonDecode(utf8.decode(bytes))) {
      final List<dynamic> list => <Json>[
        for (final Object? held in list) ...snippetEntries(pack, type, held, <String>{...within, file}),
      ],
      final Json held => <Json>[held],
      _ => const <Json>[],
    };
  } on FormatException {
    return const <Json>[];
  }
}

/// Whether a snippet file has several entries, which only a list takes.
bool holdsEntries(Uint8List file) => file.where((int byte) => byte > 0x20).firstOrNull == 0x5B;

/// The same for a setting that is not in a list.
Json? snippetEntry(Pack pack, String type, Object? entry) => switch (entry) {
  final Json own => own,
  final String name => switch (pack.files[snippetFile(type, name)]) {
    final Uint8List file when !holdsEntries(file) => snippetEntries(pack, type, name).firstOrNull,
    _ => null,
  },
  _ => null,
};

/// World coordinates use an exclusive ceiling. The logical height is a
/// distance from the floor, while fluidHeight is an absolute world Y.
class WorldHeight {
  final int floor, ceiling, logical, sea;
  final String? rangeError, logicalError;
  const WorldHeight(
    this.floor,
    this.ceiling,
    this.logical,
    this.sea, {
    this.rangeError,
    this.logicalError,
  });

  factory WorldHeight.read(Json doc, [Pack? pack]) {
    final configured = doc.containsKey('dimensionHeight');
    final raw = doc['dimensionHeight'];
    Json? range = raw is Json ? raw : null;
    if (raw is String && pack != null) {
      final path = snippetFile('snippet/range', raw);
      if (path != null && pack.files.containsKey(path)) {
        try {
          range = pack.read(path);
        } on FormatException {
          // Surface a broken link on the dimension as well as the file.
        }
      }
    }
    String? rangeError;
    if (configured && range == null) {
      rangeError = 'dimensionHeight needs a range or a readable range snippet.';
    }
    num? number(dynamic value) {
      final n = value is num ? value : num.tryParse('$value');
      return n != null && n.isFinite ? n : null;
    }

    int endpoint(String key, int fallback) {
      final value = range?[key];
      if (value == null) return fallback;
      final n = number(value);
      if (n == null) {
        rangeError ??= 'dimensionHeight.$key must be a finite number.';
        return fallback;
      }
      // PackDimensionValidator casts each IrisRange double to a Java int.
      return n.clamp(-2147483648, 2147483647).toInt();
    }

    // An absent dimensionHeight uses IrisDimension's initializer. A partial
    // object (including a snippet) inherits IrisRange's own field defaults.
    final (num low, num high) = range == null
        ? (PackLimits.DEFAULT_MIN_Y, PackLimits.DEFAULT_MAX_Y)
        : (IrisRange.min, IrisRange.max);
    final floor = endpoint('min', low.toInt());
    final ceiling = endpoint('max', high.toInt());
    final logical = number(doc['logicalHeight'] ?? IrisDimension.logicalHeight);
    final valid =
        logical != null &&
        logical == logical.truncateToDouble() &&
        logical >= -2147483648 &&
        logical <= 2147483647;
    return WorldHeight(
      floor,
      ceiling,
      valid ? logical.toInt() : IrisDimension.logicalHeight,
      number(doc['fluidHeight'])?.clamp(-2147483648, 2147483647).toInt() ??
          IrisDimension.fluidHeight,
      rangeError: rangeError,
      logicalError: valid ? null : 'logicalHeight must be a whole number.',
    );
  }

  int get span => ceiling - floor;
  int get minSea => floor.clamp(_lowestSea, _highestSea + 1);
  int get maxSea => (ceiling - 1).clamp(_lowestSea - 1, _highestSea);
  static final int _lowestSea = IrisDimension.fluidHeightRange.min.toInt();
  static final int _highestSea = IrisDimension.fluidHeightRange.max.toInt();
  String? get boundsIssue {
    if (rangeError != null) return rangeError;
    const int step = IrisDimensionType.HEIGHT_STEP;
    const int top = IrisDimensionType.MAX_MIN_Y - IrisDimensionType.MAX_MIN_Y % step;
    if (floor < IrisDimensionType.MIN_MIN_Y ||
        floor > top ||
        floor % step != 0) {
      return 'Choose a floor from ${IrisDimensionType.MIN_MIN_Y} to $top in steps of $step.'
          .replaceFirst('-', '−');
    }
    if (span < IrisDimensionType.MIN_HEIGHT ||
        span > IrisDimensionType.MAX_HEIGHT ||
        span % step != 0) {
      return 'Choose a height of ${IrisDimensionType.MIN_HEIGHT} to '
          '${IrisDimensionType.MAX_HEIGHT} blocks in steps of $step.';
    }
    return null;
  }

  String? get issue =>
      boundsIssue ??
      logicalError ??
      (logical < 0 || logical > span
          ? 'logicalHeight must be between 0 and $span blocks.'
          : null);

  /// Preserve unknown inline fields and the original snippet reference when
  /// only changing sea level or logical height.
  void apply(Json doc, WorldHeight previous) {
    if (issue case final message?) throw FormatException(message);
    if (previous.boundsIssue != null ||
        floor != previous.floor ||
        ceiling != previous.ceiling) {
      final raw = doc['dimensionHeight'];
      doc['dimensionHeight'] = <String, dynamic>{
        if (raw is Json) ...raw,
        'min': floor,
        'max': ceiling,
      };
    }
    if (previous.logicalError != null || logical != previous.logical) {
      doc['logicalHeight'] = logical;
    }
    if (sea != previous.sea) doc['fluidHeight'] = sea;
  }
}
