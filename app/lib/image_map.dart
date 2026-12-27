import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as im;

import 'atlas.dart';
import 'counted.dart';
import 'iris_values.dart';
import 'pack.dart';
import 'png.dart';
import 'water_config.dart' show flagOr;

String rgbKey(int rgb) =>
    '#${(rgb & 0xffffff).toRadixString(16).toUpperCase().padLeft(6, "0")}';

class PngSource {
  final int width, height, depth, channels;
  final Uint8List bytes, samples;
  String get layout => switch (channels) {
    1 => 'Grayscale',
    3 => 'RGB',
    _ => 'RGBA',
  };
  List<String> get types => switch (channels) {
    1 => ['GRAYSCALE_HEIGHT', 'BINARY_MASK', 'GRAYSCALE_MASK'],
    3 => ['RGB_HEIGHT', 'COLOR_MAP'],
    4 => ['RGB_HEIGHT', 'COLOR_MAP', 'ALPHA_MASK'],
    _ => throw StateError('Unknown PNG layout'),
  };
  PngSource._(this.bytes, this.samples, this.width, this.height, this.depth, this.channels);
  factory PngSource(Uint8List bytes) {
    if (bytes.length < 33) {
      throw const FormatException('Incomplete PNG header.');
    }
    final header = ByteData.sublistView(bytes);
    if (header.getUint32(0) != 0x89504e47 ||
        header.getUint32(4) != 0x0d0a1a0a ||
        header.getUint32(8) != 13 ||
        header.getUint32(12) != 0x49484452) {
      throw const FormatException('Choose a PNG image.');
    }
    final w = header.getUint32(16), h = header.getUint32(20), depth = bytes[24];
    if (math.min(w, h) < IrisImageMapCompiler.MINIMUM_DIMENSION ||
        math.max(w, h) > IrisImageMapCompiler.MAXIMUM_DIMENSION ||
        w * h > IrisImageMapCompiler.MAXIMUM_PIXELS) {
      throw const FormatException(
        'Iris accepts up to ${IrisImageMapCompiler.MAXIMUM_DIMENSION} pixels per side and ${IrisImageMapCompiler.MAXIMUM_PIXELS} total pixels.',
      );
    }
    final channels = switch (bytes[25]) {
      0 => 1,
      2 => 3,
      6 => 4,
      _ => 0,
    };
    if (channels == 0 || (depth != 8 && !(depth == 16 && channels == 1))) {
      throw const FormatException(
        'Image maps require 8 or 16-bit grayscale or 8-bit RGB or RGBA. Convert indexed images before import.',
      );
    }
    final Uint8List samples = Png.read(bytes)?.samples ?? _samples(bytes, channels * depth ~/ 8);
    if (samples.length != w * h * channels * depth ~/ 8) {
      throw const FormatException('Cannot decode this PNG.');
    }
    return PngSource._(bytes, samples, w, h, depth, channels);
  }

  /// The samples of a file [Png] leaves to the image package.
  static Uint8List _samples(Uint8List bytes, int step) {
    final im.Image? image = im.decodePng(bytes, frame: 0);
    if (image == null) throw const FormatException('Cannot decode this PNG.');
    final Uint8List result = Uint8List(image.width * image.height * step);
    int at = 0;
    for (final im.Pixel p in image) {
      if (step == 2) result[at] = p.r.toInt() >> 8;
      result[at + (step == 2 ? 1 : 0)] = p.r.toInt();
      if (step > 2) {
        result[at + 1] = p.g.toInt();
        result[at + 2] = p.b.toInt();
      }
      if (step > 3) result[at + 3] = p.a.toInt();
      at += step;
    }
    return result;
  }

  int rgb(int x, int y) {
    final int at = (y * width + x) * channels;
    if (channels == 1) return (_level(at) * 255).round() * 0x010101;
    return samples[at] << 16 | samples[at + 1] << 8 | samples[at + 2];
  }

  double opacity(int x, int y) => channels == 4 ? samples[(y * width + x) * 4 + 3] / 255 : 1;

  /// The sample of a pixel in a grayscale file.
  int grey(int at) => depth == 8 ? samples[at] : samples[at * 2] << 8 | samples[at * 2 + 1];

  double _level(int at) =>
      depth == 8 ? samples[at] / 255 : (samples[at * 2] << 8 | samples[at * 2 + 1]) / 65535;

  /// Keep the most frequent colours for large photographs without keeping
  /// an entry per pixel. Any source pixel can also be picked directly.
  late final Map<int, int> colours = _measure();
  int omitted = 0;
  Map<int, int> _measure() {
    final histogram = <int, int>{};
    int last = -1, run = 0;
    void count() {
      if (histogram.length >= 8192 && !histogram.containsKey(last)) {
        omitted += run;
      } else {
        histogram[last] = (histogram[last] ?? 0) + run;
      }
    }

    for (int y = 0; y < height; y++) {
      for (int x = 0; x < width; x++) {
        final key = rgb(x, y);
        if (key != last && run > 0) {
          count();
          run = 0;
        }
        last = key;
        run++;
      }
    }
    count();
    final ordered = histogram.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return Map.fromEntries(ordered);
  }
}

double _value(dynamic raw, double fallback) =>
    raw is num && raw.isFinite ? raw.toDouble() : fallback;
PlanePoint _origin(dynamic pair, Json missing) {
  final Map<dynamic, dynamic> origin = pair is Map ? pair : missing;
  return (
    x: _value(origin['x'], IrisImageMapOrigin.x),
    z: _value(origin['z'], IrisImageMapOrigin.z),
  );
}

typedef PlanePoint = ({double x, double z});

class ImagePlacement {
  final double scale, x, z, sx, sz;
  final bool flipX, flipZ;
  final String rotation;
  factory ImagePlacement(Json map) {
    final PlanePoint world = _origin(map['origin'], IrisImageMap.origin);
    final PlanePoint source = _origin(
      map['sourceOrigin'],
      IrisImageMap.sourceOrigin,
    );
    return ImagePlacement._(
      scale: math.max(
        IrisImageMap.MINIMUM_SCALE,
        _value(map['blocksPerPixel'], IrisImageMap.blocksPerPixel),
      ),
      x: world.x,
      z: world.z,
      sx: source.x,
      sz: source.z,
      flipX: flagOr(map['mirrorX'], IrisImageMap.mirrorX),
      flipZ: flagOr(map['mirrorZ'], IrisImageMap.mirrorZ),
      rotation: '${map["rotation"] ?? IrisImageMap.rotation}',
    );
  }
  ImagePlacement._({
    required this.scale,
    required this.x,
    required this.z,
    required this.sx,
    required this.sz,
    required this.flipX,
    required this.flipZ,
    required this.rotation,
  });
  PlanePoint world(double px, double py) {
    final a = (px - sx) * (flipX ? -1 : 1), b = (py - sz) * (flipZ ? -1 : 1);
    final (u, v) = switch (rotation) {
      'DEG_90' => (-b, a),
      'DEG_180' => (-a, -b),
      'DEG_270' => (b, -a),
      'DEG_0' || _ => (a, b),
    };
    return (x: x + scale * u, z: z + scale * v);
  }

  // Match the multiply/add order of CompiledIrisImageMap. Reassociating
  // the translation can move a coordinate just below a NEAREST pixel edge.
  late final _matrix = _inverse();
  (double, double, double, double, double, double) _inverse() {
    final xx = (flipX ? -1.0 : 1.0) / scale, zz = (flipZ ? -1.0 : 1.0) / scale;
    final (a, b, c, d) = switch (rotation) {
      'DEG_90' => (0.0, xx, -zz, 0.0),
      'DEG_180' => (-xx, 0.0, 0.0, -zz),
      'DEG_270' => (0.0, -xx, zz, 0.0),
      'DEG_0' || _ => (xx, 0.0, 0.0, zz),
    };
    return (a, b, sx - a * x - b * z, c, d, sz - c * x - d * z);
  }

  PlanePoint image(double wx, double wz) {
    final (a, b, dx, c, d, dz) = _matrix;
    return (x: a * wx + b * wz + dx, z: c * wx + d * wz + dz);
  }
}

double _threshold(double n, double limit, double span) =>
    span <= 0 ? (n >= limit ? 1 : 0) : ((n - limit) / span).clamp(0, 1);

/// The stored source is never resampled or re-encoded. Calculations use its
/// raw channels and apply transformations in IrisImageMapCompiler order.
class ImageField {
  final PngSource source;
  final Json doc;
  final String type;
  final ImagePlacement placement;
  final diagnostics = <String>[];
  late final double min = _value(
    doc['minimumHeight'],
    IrisImageMap.minimumHeight,
  );
  late final double max = _value(
    doc['maximumHeight'],
    IrisImageMap.maximumHeight,
  );
  late final double shift = _value(
    doc['verticalOffset'],
    IrisImageMap.verticalOffset,
  );
  late final double fallback = _value(
    doc['fallbackValue'],
    IrisImageMap.fallbackValue,
  );
  late final double tolerance = _value(
    doc['colorTolerance'],
    IrisImageMap.colorTolerance,
  );
  late final String bounds =
      '${doc['outOfBounds'] ?? IrisImageMap.outOfBounds}';
  late final String sampling = '${doc['sampling'] ?? IrisImageMap.sampling}';
  late final String alpha = '${doc['alpha'] ?? IrisImageMap.alpha}';
  late final String unknownColor =
      '${doc['unknownColor'] ?? IrisImageMap.unknownColor}';
  late final bool _clamp = flagOr(doc['clamp'], IrisImageMap.clamp);
  late final Map<int, String> legend = {
    if (doc['colors'] is Json)
      for (final e in (doc['colors'] as Json).entries)
        if (RegExp(r'^#[0-9A-Fa-f]{6}$').hasMatch(e.key))
          int.parse(e.key.substring(1), radix: 16): '${e.value}',
  };
  final _matches = <int, String?>{};
  static const ambiguous = 'Ambiguous';
  int unknown = 0, conflicts = 0, transparent = 0;
  late final bool categorical = type == 'COLOR_MAP';
  late final bool heights = type.endsWith('_HEIGHT');

  /// One value for each pixel, or for each sample a pixel can have when [_bySample].
  late final Float32List _values;
  late final bool _bySample;
  ImageField(this.source, this.doc)
    : type = '${doc['type'] ?? IrisImageMap.type}',
      placement = ImagePlacement(doc) {
    if (!source.types.contains(type)) {
      throw FormatException(
        '$type is incompatible with ${source.layout} ${source.depth}-bit. Choose ${source.types.join(" or ")}.',
      );
    }
    if ((categorical || type == 'BINARY_MASK') && sampling != 'NEAREST') {
      diagnostics.add('$type needs NEAREST sampling.');
    }
    if (type == 'ALPHA_MASK' && alpha != 'IGNORE') {
      diagnostics.add('ALPHA_MASK needs alpha IGNORE.');
    }
    if (heights && max < min) {
      diagnostics.add('Maximum height is below minimum height.');
    }
    if (categorical) {
      if (legend.isEmpty) {
        diagnostics.add('Assign a target to at least one color.');
      }
      if ((bounds == 'FALLBACK' ||
              unknownColor == 'FALLBACK' ||
              alpha == 'MASK' ||
              alpha == 'TRANSPARENT_IS_FALLBACK') &&
          '${doc['fallbackTarget'] ?? IrisImageMap.fallbackTarget}'
              .trim()
              .isEmpty) {
        diagnostics.add('Select a fallback target.');
      }
      _checkLegend();
    } else {
      _values = _decode();
    }
    if (transparent > 0 && alpha == 'ERROR') {
      diagnostics.add('${counted(transparent, 'pixel has', 'pixels have')} transparency.');
    }
  }
  factory ImageField.load(Pack pack, String key, [PngSource? source]) {
    final path = 'image-maps/$key.json';
    final Uint8List? file = pack.files[path];
    if (file == null) throw FormatException('Missing $path');
    final doc = pack.read(path);
    final raw = pack.files['images/${doc["source"]}.png'];
    if (raw == null) throw FormatException('Missing PNG for $key.');
    source ??= decoded(raw);
    final (Uint8List, ImageField)? kept = _recent.remove(path);
    final ImageField field = kept != null && identical(kept.$1, file) && identical(kept.$2.source, source)
        ? kept.$2
        : ImageField(source, doc);
    _recent[path] = (file, field);
    int pixels = 0;
    for (final (_, ImageField e) in _recent.values) {
      pixels += e.source.width * e.source.height;
    }
    while (pixels > IrisImageMapCompiler.MAXIMUM_PIXELS) {
      final PngSource oldest = _recent.remove(_recent.keys.first)!.$2.source;
      pixels -= oldest.width * oldest.height;
    }
    return field;
  }

  /// The pixels a loaded map has of [bytes], or new ones.
  static PngSource decoded(Uint8List bytes) {
    for (final (_, ImageField field) in _recent.values) {
      if (identical(field.source.bytes, bytes)) return field.source;
    }
    return PngSource(bytes);
  }

  /// Each change of a view asks for the same maps again. Together they are no
  /// larger than the largest map.
  static final Map<String, (Uint8List, ImageField)> _recent = <String, (Uint8List, ImageField)>{};

  /// The kept maps hold the pack they were read from.
  static void forget() => _recent.clear();
  String? match(int rgb) {
    if (legend.containsKey(rgb)) return legend[rgb];
    if (tolerance <= 0) return null;
    if (_matches.containsKey(rgb)) return _matches[rgb];
    String? result;
    int square(int n) => n * n;
    for (final e in legend.entries) {
      final d =
          square((e.key >> 16) - (rgb >> 16)) +
          square(((e.key >> 8) & 255) - ((rgb >> 8) & 255)) +
          square((e.key & 255) - (rgb & 255));
      if (d > tolerance * tolerance) continue;
      if (result != null) {
        result = ambiguous;
        break;
      }
      result = e.value;
    }
    if (_matches.length < 16384) _matches[rgb] = result;
    return result;
  }

  void _checkLegend() {
    int partial = 0, last = -1;
    String? hit;
    for (int y = 0; y < source.height; y++) {
      for (int x = 0; x < source.width; x++) {
        final opacity = source.opacity(x, y);
        if (opacity < 1) {
          transparent++;
          if (alpha == 'MASK' && opacity > 0) partial++;
          if (opacity == 0 &&
              (alpha == 'MASK' || alpha == 'TRANSPARENT_IS_FALLBACK')) {
            continue;
          }
        }
        final rgb = source.rgb(x, y);
        if (rgb != last) hit = match(last = rgb);
        if (hit == null) {
          unknown++;
        } else if (hit == ambiguous) {
          conflicts++;
        }
      }
    }
    if (unknown > 0 && unknownColor == 'ERROR') {
      diagnostics.add('${counted(unknown, 'pixel has', 'pixels have')} no target.');
    }
    if (conflicts > 0) {
      diagnostics.add('${counted(conflicts, 'pixel matches', 'pixels match')} multiple legend colors.');
    }
    if (partial > 0) {
      diagnostics.add(
        '${counted(partial, 'pixel has', 'pixels have')} partial alpha. MASK requires binary alpha.',
      );
    }
  }

  Float32List _decode() {
    final w = source.width, h = source.height;
    final invert = flagOr(doc['inverted'], IrisImageMap.inverted),
        exp = _value(doc['curveExponent'], IrisImageMap.curveExponent);
    final threshold = _value(doc['threshold'], IrisImageMap.threshold),
        falloff = _value(doc['falloff'], IrisImageMap.falloff);
    final binary = type == 'BINARY_MASK', masked = alpha == 'MASK';
    double value(double v, double a) {
      if (invert) v = 1 - v;
      if (exp != 1) v = math.pow(v, exp).toDouble();
      if (binary) v = _threshold(v, threshold, falloff);
      if (masked) v *= a;
      return v.clamp(0, 1);
    }

    final radius = _value(
      doc['smoothingRadius'],
      IrisImageMap.smoothingRadius.toDouble(),
    ).round().clamp(0, IrisImageMapCompiler.MAXIMUM_SMOOTHING_RADIUS);
    _bySample = source.channels == 1 && radius == 0;
    final Float32List levels = Float32List(source.channels > 1 ? 0 : 1 << source.depth);
    for (int i = 0; i < levels.length; i++) {
      levels[i] = value(i / (levels.length - 1), 1);
    }
    if (_bySample) return levels;
    final values = Float32List(w * h);
    final Uint8List samples = source.samples;
    if (source.channels == 1) {
      for (int i = 0; i < values.length; i++) {
        values[i] = levels[source.grey(i)];
      }
    } else {
      final colour = type == 'RGB_HEIGHT', hides = alpha == 'TRANSPARENT_IS_FALLBACK';
      for (int i = 0, at = 0; i < values.length; i++, at += source.channels) {
        final a = source.channels == 4 ? samples[at + 3] / 255 : 1.0;
        if (a < 1) transparent++;
        values[i] = a == 0 && hides
            ? fallback
            : value(colour ? (samples[at] << 16 | samples[at + 1] << 8 | samples[at + 2]) / 16777215.0 : a, a);
      }
    }
    if (radius > 0) {
      final buffer = Float32List(math.max(w, h));
      void smooth(int start, int n, int step) {
        for (int k = 0; k < n; k++) {
          buffer[k] = values[start + k * step];
        }
        double sum = 0;
        for (int k = -radius; k <= radius; k++) {
          sum += buffer[k.clamp(0, n - 1)];
        }
        for (int k = 0; k < n; k++) {
          values[start + k * step] = sum / (2 * radius + 1);
          sum +=
              buffer[math.min(n - 1, k + radius + 1)] -
              buffer[math.max(0, k - radius)];
        }
      }

      for (int j = 0; j < h; j++) {
        smooth(j * w, w, 1);
      }
      for (int i = 0; i < w; i++) {
        smooth(i, h, w);
      }
    }
    return values;
  }

  int _index(int p, int n) {
    if (p >= 0 && p < n) return p;
    switch (bounds) {
      case 'CLAMP':
        return p.clamp(0, n - 1);
      case 'REPEAT':
        return p % n;
      case 'MIRROR':
        final k = p % (2 * n);
        return k < n ? k : 2 * n - 1 - k;
      case 'ERROR':
        throw const FormatException('Sample falls outside the source.');
      case 'FALLBACK' || _:
        return -1;
    }
  }

  double _cell(int x, int z) {
    final i = _index(x, source.width), j = _index(z, source.height);
    if (i < 0 || j < 0) return fallback;
    final int at = j * source.width + i;
    return _values[_bySample ? source.grey(at) : at];
  }

  double height(double wx, double wz) {
    final value = min + (max - min) * sample(wx, wz) + shift;
    return !_clamp || min > max ? value : value.clamp(min, max);
  }

  String? target(double wx, double wz) {
    final p = placement.image(wx, wz);
    final i = _index(p.x.floor(), source.width),
        j = _index(p.z.floor(), source.height);
    final fallback = doc['fallbackTarget']?.toString();
    if (i < 0 ||
        j < 0 ||
        (source.opacity(i, j) == 0 &&
            (alpha == 'MASK' || alpha == 'TRANSPARENT_IS_FALLBACK'))) {
      return fallback;
    }
    return match(source.rgb(i, j)) ??
        (unknownColor == 'FALLBACK' ? fallback : null);
  }

  double sample(double wx, double wz) {
    if (categorical) {
      throw const FormatException('A color map has no scalar channel.');
    }
    final p = placement.image(wx, wz);
    final i = p.x.floor(), j = p.z.floor();
    final dx = p.x - i, dz = p.z - j;
    if (sampling == 'NEAREST' || dx == 0 && dz == 0) return _cell(i, j);
    double cubic(double a, double b, double c, double d, double t) =>
        .5 *
        (2 * b +
            (c - a) * t +
            (2 * a - 5 * b + 4 * c - d) * t * t +
            (-a + 3 * b - 3 * c + d) * t * t * t);
    double row(int z) => cubic(
      _cell(i - 1, z),
      _cell(i, z),
      _cell(i + 1, z),
      _cell(i + 2, z),
      dx,
    );
    if (sampling == 'BICUBIC') {
      return cubic(row(j - 1), row(j), row(j + 1), row(j + 2), dz).clamp(0, 1);
    }
    double line(int z) =>
        dx == 0 ? _cell(i, z) : _cell(i, z) * (1 - dx) + _cell(i + 1, z) * dx;
    return dz == 0 ? line(j) : line(j) * (1 - dz) + line(j + 1) * dz;
  }
}

/// The bindings a color map can have. A dimension takes one of each.
const List<String> colorApplications = ['SURFACE_BLOCK', 'REGION', 'BIOME'];

/// The bindings a dimension can have any number of.
const List<String> repeatedApplications = ['MASK', 'CUSTOM'];

List<String> imageApplications(String type) => [
  if (type.endsWith('_HEIGHT')) 'TERRAIN_HEIGHT',
  if (type.endsWith('_MASK')) 'MASK',
  if (type == 'COLOR_MAP') ...colorApplications,
  'CUSTOM',
];

class MapBindings {
  final Json dimension;
  MapBindings(this.dimension);
  List get list =>
      dimension['imageMaps'] is List ? dimension['imageMaps'] : const [];
  Iterable<Json> get items => list.whereType<Json>();
  Json? binding(String key) => items.where((e) => e['key'] == key).firstOrNull;
  void add(String name, String map, String application) {
    if (name.trim().isEmpty || binding(name) != null) {
      throw const FormatException('Choose a unique binding key.');
    }
    if (!repeatedApplications.contains(application) &&
        items.any((e) => e['application'] == application)) {
      throw FormatException(
        'This dimension already has a $application binding.',
      );
    }
    final list = dimension.putIfAbsent('imageMaps', () => <dynamic>[]);
    if (list is! List) {
      throw const FormatException('Invalid dimension imageMaps list.');
    }
    list.add(<String, dynamic>{
      'key': name,
      'map': map,
      'application': application,
    });
  }

  Iterable<Json> uses(String key) sync* {
    for (final binding in items) {
      if (binding['masks'] is List) {
        for (final mask in (binding['masks'] as List).whereType<Json>()) {
          if (mask['map'] == key) yield mask;
        }
      }
    }
  }

  void rename(String name, String next) {
    if (name == next) return;
    if (next.trim().isEmpty || binding(next) != null) {
      throw const FormatException('Choose a unique binding key.');
    }
    final current = binding(name);
    if (current == null) throw FormatException('Missing binding $name.');
    final incoming = uses(name).toList();
    current['key'] = next;
    for (final mask in incoming) {
      mask['map'] = next;
    }
  }

  void remove(String key) {
    if (uses(key).isNotEmpty) {
      throw const FormatException(
        'Remove the references to this mask before deleting it.',
      );
    }
    list.remove(binding(key));
    if (list.isEmpty) dimension.remove('imageMaps');
  }

  void applyMask(String name, String key) {
    final owner = binding(name);
    if (owner == null ||
        owner['application'] == 'MASK' ||
        binding(key)?['application'] != 'MASK') {
      throw const FormatException(
        'Choose an existing mask for a non-mask binding.',
      );
    }
    final masks = owner.putIfAbsent('masks', () => <dynamic>[]);
    if (masks is! List) {
      throw const FormatException('Expected masks to be a list.');
    }
    masks.add(<String, dynamic>{'map': key, 'operation': 'MULTIPLY'});
  }

  List<String> errors(Pack pack) {
    final result = <String>[];
    final names = <String>{}, roles = <String>{};
    for (final item in items) {
      final name = '${item['key'] ?? IrisImageMapBinding.key}',
          app = '${item['application'] ?? IrisImageMapBinding.application}';
      if (name.isEmpty || !names.add(name)) {
        result.add('Each image-map binding needs a unique key. Check “$name”.');
      }
      if (!repeatedApplications.contains(app) && !roles.add(app)) {
        result.add('Only one $app binding is allowed.');
      }
      final path = 'image-maps/${item['map']}.json';
      if (pack.files.containsKey(path)) {
        try {
          final data = pack.read(path);
          if (!imageApplications('${data['type'] ?? IrisImageMap.type}')
              .contains(app)) {
            result.add('$path is incompatible with $app.');
          }
          if (data['outOfBounds'] == 'ERROR' &&
              dimension['worldBoundary'] == null) {
            result.add('$name needs a world boundary for ERROR sampling.');
          }
        } on FormatException {
          result.add('Cannot read $path.');
        }
      }
      if (item['masks'] is List) {
        for (final mask in item['masks']) {
          if (mask is! Json ||
              mask['map'] is! String ||
              binding(mask['map'])?['application'] != 'MASK') {
            result.add('$name needs a named MASK binding.');
          }
          if (app == 'MASK') {
            result.add('A MASK binding cannot use another mask.');
          }
        }
      }
    }
    return result;
  }
}

class MaskLayers {
  final List<(ImageField, Json)> layers = [];
  MaskLayers(Pack pack, MapBindings bindings, Json? binding) {
    final references = binding?['masks'];
    if (references is! List) return;
    final cache = <String, ImageField>{};
    for (final ref in references.whereType<Json>()) {
      final linked = bindings.binding('${ref['map']}');
      if (linked == null || linked['application'] != 'MASK') {
        throw FormatException('Unknown mask ${ref["map"]}.');
      }
      final key = '${linked['map']}';
      layers.add((
        cache.putIfAbsent(key, () => ImageField.load(pack, key)),
        ref,
      ));
    }
  }
  double weight(double x, double z) {
    double value = 1;
    for (final (map, ref) in layers) {
      double v = map.sample(x, z);
      if (flagOr(ref['inverted'], IrisImageMapMask.inverted)) v = 1 - v;
      final limit = _value(ref['threshold'], IrisImageMapMask.threshold),
          span = _value(ref['falloff'], IrisImageMapMask.falloff);
      if (limit != 0 || span != 0) v = _threshold(v, limit, span);
      value = switch (ref['operation'] ?? IrisImageMapMask.operation) {
        'MINIMUM' => math.min(value, v),
        'MAXIMUM' => math.max(value, v),
        'ADD' => value + v,
        'SUBTRACT' => value - v,
        'MULTIPLY' || _ => value * v,
      };
      value = value.clamp(0, 1);
    }
    return value;
  }
}
