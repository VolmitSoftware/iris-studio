import 'dart:math' as math;
import 'dart:typed_data';

import 'atlas.dart';
import 'expression.dart';
import 'host.dart';
import 'image_map.dart';
import 'iris_data.dart';
import 'iris_options.dart';
import 'iris_values.dart';
import 'pack.dart';
import 'pixels.dart';
import 'schema.dart';
import 'turn.dart';
import 'water_config.dart' show flagOr;

part 'noise_quilt.dart';
part 'noise_seed.dart';

/// These tiles come from real Iris samples at a fixed seed. The draft uses
/// offsets into them for a responsive sketch between native renders.
class NoiseAtlas {
  final Map<String, Uint8List> _tiles = <String, Uint8List>{};
  final Map<String, Pixels> _icons = <String, Pixels>{};
  final Set<String> _requested = <String>{}, _flat = <String>{};

  NoiseAtlas([Map<String, Uint8List> tiles = const <String, Uint8List>{}]) {
    names = tiles.keys.toList();
    _tiles.addAll(tiles);
  }

  /// Every style of this Iris version, also those whose tile is not here.
  List<String> get names => _names;
  List<String> _names = const <String>[];
  Set<String> _known = const <String>{};
  set names(List<String> value) {
    _names = value;
    _known = value.toSet();
  }

  bool knows(String style) => _known.contains(style);

  Map<String, Uint8List> get tiles => _tiles;

  /// Called for a known style that is used before its tile arrives.
  void Function(String style)? request;

  /// Goes up when a preview drawn with a flat field can be drawn again.
  int get revision => _revision;
  int _revision = 0;

  /// Whether something was drawn without one of [tiles].
  bool add(Map<String, Uint8List> tiles) {
    final bool missed = tiles.keys.any(_requested.contains);
    _tiles.addAll(tiles);
    _requested.removeAll(tiles.keys);
    final int waiting = _flat.length;
    _flat.removeWhere(_tiles.containsKey);
    if (_flat.length < waiting) _revision++;
    return missed;
  }

  /// [style] is drawn flat, without another request, until a view loads its tile.
  void failed(String style) {
    _requested.add(style);
    _flat.add(style);
  }

  Uint8List? _tile(String style) {
    final Uint8List? tile = _tiles[style];
    if (tile != null) return tile;
    if (!_known.contains(style)) throw FormatException('No offline sample for $style.');
    if (request case final void Function(String style) ask when _requested.add(style)) ask(style);
    return null;
  }

  // The styles found in a document, or in all files of a pack.
  static final Expando<(Set<String>, Set<String>)> _named = Expando<(Set<String>, Set<String>)>();

  /// The noise that Iris gives a layer for its thickness.
  static const String signature = 'IRIS';

  /// Not the hidden files: the schemas that Iris keeps in a pack list every style.
  static bool namesStyles(String path) => path.endsWith('.json') && !path.startsWith('.');

  /// Styles named in [pack] and [override], and those that sketches use without a name.
  Set<String> stylesIn(Pack pack, [Json? override]) {
    final Set<String> styles = _stylesOf(pack.files, () => <String>{
      IrisGeneratorStyle.style,
      '${IrisNoiseGenerator.style['style']}',
      '${IrisDimension.regionStyle['style']}',
      signature,
      for (final MapEntry<String, Uint8List> file in pack.files.entries)
        if (namesStyles(file.key)) ...stylesOf(file.value),
    });
    return override == null ? styles : styles.union(stylesOf(encodeDocument(override)));
  }

  Set<String> _stylesOf(Object source, Set<String> Function() read) {
    final (Set<String>, Set<String>)? cached = _named[source];
    if (cached != null && identical(cached.$1, _known)) return cached.$2;
    final Set<String> found = read();
    _named[source] = (_known, found);
    return found;
  }

  /// A pack keeps the bytes of files that an edit leaves alone.
  Set<String> stylesOf(Uint8List text) => _stylesOf(text, () {
    final Set<String> found = <String>{};
    for (int i = 0; i < text.length - 1; i++) {
      if (text[i] != 0x22 || text[i + 1] < 0x41 || text[i + 1] > 0x5a) continue;
      final int start = i + 1;
      i = start;
      while (i < text.length &&
          (text[i] >= 0x41 && text[i] <= 0x5a || text[i] >= 0x30 && text[i] <= 0x39 || text[i] == 0x5f)) {
        i++;
      }
      if (i == text.length || text[i] != 0x22) continue;
      final String name = String.fromCharCodes(text, start, i);
      if (_known.contains(name)) found.add(name);
    }
    return found;
  });

  /// Takes the styles that another thread found in [text].
  void know(Uint8List text, Set<String> styles) => _named[text] = (_known, styles);

  Pixels icon(String name) {
    final Uint8List? tile = _tile(name);
    if (tile == null) return _blank;
    return _icons.putIfAbsent(name, () {
      final int size = math.sqrt(tile.length).round();
      return NoiseGrid(
        Float32List.fromList(<double>[for (final int v in tile) v / 255]),
        size,
      ).image();
    });
  }

  static final Pixels _blank =
      NoiseGrid(Float32List(160 * 160)..fillRange(0, 160 * 160, .5), 160).image();

  final Map<Uint8List, _Quilt> _quilts = Map<Uint8List, _Quilt>.identity();
  _Quilt _quilt(Uint8List tile) => _quilts.putIfAbsent(tile, () => _Quilt(tile));

  Sample source(String style, int salt) {
    final Uint8List? tile = _tile(style);
    if (tile == null) return _level(style);
    final _Quilt quilt = _quilt(tile);
    return quilt.seamless ? quilt.at(salt) : _mirrored(tile, salt);
  }

  /// The tile and its mirror images in turn, which breaks no pattern.
  static Sample _mirrored(Uint8List tile, int salt) {
    final int n = math.sqrt(tile.length).round(), turn = 2 * n - 2;
    final double left = n / 2 + (salt * 17).remainder(n ~/ 3), top = n / 2 + (salt * 23).remainder(n ~/ 3), step = n / _extent;
    final Sample read = _reader(tile, n);
    double fold(double v) {
      final double t = v % turn;
      return t < n - 1 ? t : turn - t;
    }

    return (double x, double z) => read(fold(left + x * step), fold(top + z * step));
  }

  /// The noise of [style] for a choice between entries. Cells stay whole, and
  /// turned pieces of the tile lie side by side, because its mirror image is
  /// easy to see on a map of regions. A jump between two pieces is one more border.
  Sample choice(String style, int salt) {
    final Uint8List? tile = _tile(style);
    if (tile == null) return _level(style);
    final int n = math.sqrt(tile.length).round(), key = salt & 0xffff;
    final Sample read = _reader(tile, n, whole: _quilt(tile).cells);
    final double step = n / _extent, phase = key * .37;
    const double size = 300, sway = 32, spare = _extent - size - 2 * sway - 4;
    // Neighbouring pixels lie in the same piece.
    double lastRow = double.nan, lastColumn = double.nan, left = 0, top = 0, cornerX = 0, cornerZ = 0;
    int roll = 0;
    return (double x, double z) {
      if (!x.isFinite || !z.isFinite) return double.nan;
      final double bentX = x + 20 * _wave(z * .0065 + phase) + 11 * _wave(z * .018 + x * .0059);
      final double bentZ = z + 20 * _wave(x * .0068 - phase) + 11 * _wave(x * .017 - z * .0046);
      final double row = (bentZ / size).floorToDouble(), shift = row % 2 / 2;
      final double column = (bentX / size - shift).floorToDouble();
      if (row != lastRow || column != lastColumn) {
        lastRow = row;
        lastColumn = column;
        roll = _roll(column.toInt(), row.toInt(), key);
        // Two mirror images side by side look like an ink blot.
        if (_facing(roll, _roll(column.toInt() + 1, row.toInt(), key))) roll ^= 4;
        left = (column + shift) * size;
        top = row * size;
        cornerX = sway + (roll >> 3 & 255) / 255 * spare;
        cornerZ = sway + (roll >> 11 & 255) / 255 * spare;
      }
      double u = x - left, v = z - top;
      if (roll & 1 != 0) u = size - u;
      if (roll & 2 != 0) v = size - v;
      if (roll & 4 != 0) (u, v) = (v, u);
      return read((cornerX + u) * step, (cornerZ + v) * step);
    };
  }

  /// How the piece at [column] and [row] is cut from the tile and turned.
  static int _roll(int column, int row, int key) {
    final int roll = (column * 73856093 ^ row * 19349663 ^ key * 83492791) & 0x7fffffff;
    return (roll ^ roll >> 13) * 1103 & 0x7fffffff;
  }

  /// Whether two neighbours in a row show the same part of the tile, the one the mirror image of the other.
  static bool _facing(int left, int right) {
    if ((left ^ right) & 7 != 1) return false;
    final int across = right & 4 != 0 ? 3 : 11;
    return ((left >> across & 255) - (right >> across & 255)).abs() < 48;
  }

  /// Close to a sine with a period of 1, without its cost at every pixel.
  static double _wave(double turns) {
    final double t = turns - turns.floorToDouble();
    return t < .5 ? 16 * t * (.5 - t) : 16 * (t - .5) * (t - 1);
  }

  /// The blocks along one side of a tile at zoom 1.
  static const double _extent = 512;

  Sample _level(String style) {
    _flat.add(style);
    return (double x, double z) => x.isFinite && z.isFinite ? .5 : double.nan;
  }

  /// Reads [tile] between its pixels. A [whole] cell keeps its value to its edge.
  static Sample _reader(Uint8List tile, int n, {bool whole = false}) => (double a, double b) {
      if (!a.isFinite || !b.isFinite) return double.nan;
      final i = math.min(a.floor(), n - 2), j = math.min(b.floor(), n - 2);
      final dx = a - i, dz = b - j;
      final k = j * n + i;
      if (whole) {
        final int nw = tile[k], ne = tile[k + 1], sw = tile[k + n], se = tile[k + n + 1];
        if (nw == ne && nw == sw && nw == se) return nw / 255;
        double share(int value) =>
            (nw == value ? (1 - dx) * (1 - dz) : 0) + (ne == value ? dx * (1 - dz) : 0) +
            (sw == value ? (1 - dx) * dz : 0) + (se == value ? dx * dz : 0);
        int most = nw;
        double best = share(nw);
        for (final int value in <int>[ne, sw, se]) {
          final double here = share(value);
          if (here > best) {
            most = value;
            best = here;
          }
        }
        return most / 255;
      }
      return ((tile[k] * (1 - dx) + tile[k + 1] * dx) * (1 - dz) +
              (tile[k + n] * (1 - dx) + tile[k + n + 1] * dx) * dz) /
          255;
    };
}

const noiseTemplates = {
  'Continents': [
    {
      'style': {'style': 'IRIS', 'zoom': 5.5},
      'seed': 411,
    },
    {
      'style': {'style': 'PERLIN'},
      'opacity': .23,
      'seed': 897,
    },
  ],
  'Ridges': [
    {
      'style': {'style': 'SIMPLEX', 'zoom': 2},
      'seed': 351,
      'sinCentered': true,
      'exponent': 3,
    },
  ],
  'Valleys': [
    {
      'style': {'style': 'FRACTAL_FBM_SIMPLEX'},
      'seed': 513,
      'negative': true,
      'exponent': 1.7,
    },
  ],
  'Dunes': [
    {
      'style': {'style': 'SIMPLEX', 'zoom': .7},
      'seed': 147,
      'bezier': true,
      'sinCentered': true,
    },
  ],
  'Eroded cliffs': [
    {
      'style': {'style': 'CELLULAR_HEIGHT', 'zoom': 2},
      'seed': 39,
      'fracture': [
        {
          'seed': 86,
          'style': {'style': 'PERLIN'},
          'zoom': .6,
        },
      ],
    },
    {
      'style': {'style': 'SIMPLEX'},
      'seed': 202,
      'opacity': .17,
    },
  ],
};

class NoiseGraph {
  final Json doc;
  NoiseGraph(this.doc);
  static const root = 'composite';
  static List<dynamic> trail(List<int> indices) => [
    for (final (i, index) in indices.indexed) ...[
      i == 0 ? root : 'fracture',
      index,
    ],
  ];
  dynamic at(List<int> indices) {
    dynamic value = doc;
    for (final key in trail(indices)) {
      if (value is Map && key is String) {
        value = value[key];
      } else if (value is List &&
          key is int &&
          key >= 0 &&
          key < value.length) {
        value = value[key];
      } else {
        return null;
      }
    }
    return value;
  }

  Iterable<List<int>> nodes([List<int> parent = const []]) sync* {
    final holder = at(parent);
    if (holder is! Json) return;
    final entries = holder[parent.isEmpty ? root : 'fracture'];
    if (entries is! List) return;
    for (int i = 0; i < entries.length; i++) {
      final node = [...parent, i];
      yield node;
      yield* nodes(node);
    }
  }

  List _list(List<int> parent) {
    final owner = at(parent);
    if (owner is! Json) throw const FormatException('Select a layer to edit.');
    final value = owner.putIfAbsent(
      parent.isEmpty ? root : 'fracture',
      () => <dynamic>[],
    );
    if (value is! List) {
      throw const FormatException('Expected a noise layer list.');
    }
    return value;
  }

  List<int> add(List<int> parent, Json layer) {
    final entries = _list(parent);
    entries.add(Schemas.copy(layer));
    return [...parent, entries.length - 1];
  }

  /// A layer may feed the output directly or displace a different branch.
  /// Paths are expressed in the tree before the move.
  bool canConnect(List<int> node, List<int> parent) {
    final owner = at(parent);
    if (node.isEmpty || at(node) == null || owner is! Json) return false;
    final field = parent.isEmpty ? root : 'fracture';
    if (owner.containsKey(field) && owner[field] is! List) return false;
    final common = math.min(node.length, parent.length);
    for (int i = 0; i < common; i++) {
      if (node[i] != parent[i]) return true;
    }
    return parent.length < node.length - 1;
  }

  List<int> connect(List<int> node, List<int> parent) {
    if (!canConnect(node, parent)) {
      throw const FormatException('Choose a different branch or the output.');
    }
    final old = node.sublist(0, node.length - 1);
    final origin = _list(old);
    final target = _list(parent);
    final next = List<int>.of(parent);
    if (next.length > old.length &&
        old.indexed.every((e) => next[e.$1] == e.$2) &&
        next[old.length] > node.last) {
      next[old.length]--;
    }
    target.add(origin[node.last]);
    origin.removeAt(node.last);
    if (origin.isEmpty) at(old).remove(old.isEmpty ? root : 'fracture');
    return [...next, target.length - 1];
  }

  List<int> move(
    List<int> indices,
    int delta, {
    bool duplicate = false,
    bool remove = false,
  }) {
    final parent = indices.sublist(0, indices.length - 1);
    final list = _list(parent);
    final at = indices.last;
    final item = list[at];
    if (!duplicate) list.removeAt(at);
    if (remove) {
      if (list.isEmpty) {
        this.at(parent).remove(parent.isEmpty ? root : 'fracture');
        return parent;
      }
      return [...parent, math.min(list.length - 1, at)];
    }
    final next = (at + delta).clamp(0, list.length);
    list.insert(next, duplicate ? Schemas.copy(item) : item);
    return [...parent, next];
  }

  void replace(String template) {
    final list = noiseTemplates[template];
    if (list == null) throw FormatException('Unknown template $template');
    doc[root] = Schemas.copy(list);
  }

  static String label(dynamic layer) {
    if (layer is! Map) return '$layer';
    final source = layer['style'];
    return source is Map
        ? '${source["expression"] ?? source["imageMap"] ?? source["style"] ?? IrisGeneratorStyle.style}'
        : '${source ?? IrisNoiseGenerator.style['style']}';
  }
}

typedef _AxisSample = double Function(double x, double z, bool second);

/// Offline approximation of the jittered cell sites. Styles use the nearest
/// Manhattan cell. Generator cracks use the two nearest natural distances.
class _NoiseCells {
  final int seed;
  _NoiseCells(this.seed);
  static final _offsets = List.generate(256, (i) => (
    .45 * math.cos(i * 2 * math.pi / 256),
    .45 * math.sin(i * 2 * math.pi / 256),
  ));
  int siteX = 0, siteZ = 0;
  double sample(double x, double z, {bool cracks = false}) {
    if (!x.isFinite || !z.isFinite) return double.nan;
    final cx = x.round(), cz = z.round();
    var first = double.infinity, second = double.infinity;
    for (int i = -1; i <= 1; i++) {
      for (int j = -1; j <= 1; j++) {
        final u = cx + i, v = cz + j;
        final key = ((u * 1619) ^ (v * 31337) ^ seed) & 0xffff;
        final h = (key * key * 60493) & 0xffffffff;
        final shift = _offsets[(h ^ (h >>> 13) ^ key) & 255];
        final dx = u - x + shift.$1, dz = v - z + shift.$2;
        final d = dx.abs() + dz.abs() + (cracks ? dx * dx + dz * dz : 0);
        if (d < first) {
          siteX = u;
          siteZ = v;
          second = first;
          first = d;
        } else if (d < second) {
          second = d;
        }
      }
    }
    return (second - first) / 2;
  }
}

class NoiseSketch {
  final Pack pack;
  final NoiseAtlas atlas;
  final int seed;
  final bool _whole;
  NoiseSketch(this.pack, this.atlas, this.seed) : _whole = false;
  NoiseSketch._choice(this.pack, this.atlas, this.seed) : _whole = true;

  /// The noise of [style] for picking an entry of a list. With [ranked], equal
  /// steps from 0 to 1 cover equal ground, as Iris spreads the biomes of a region.
  static Sample choice(Pack pack, NoiseAtlas atlas, int seed, Object? style, {bool ranked = false}) {
    final NoiseSketch sketch = NoiseSketch._choice(pack, atlas, seed);
    final _AxisSample source = sketch._source(sketch._object(style, 'snippet/style'), BigInt.from(seed), 0);
    if (!ranked) return (double x, double z) => source(x, z, false);
    final math.Random random = math.Random(1337);
    double place() => (random.nextDouble() - .5) * 65536;
    // Equal values share the middle of the ground they cover.
    const int steps = 4095, count = 4096;
    int step(double value) => (value.clamp(0, 1) * steps).round();
    final Float64List ranks = Float64List(steps + 1);
    for (int i = 0; i < count; i++) {
      final double value = source(place(), place(), false);
      if (value.isFinite) ranks[step(value)]++;
    }
    double below = 0;
    for (int i = 0; i <= steps; i++) {
      final double here = ranks[i];
      ranks[i] = (below + here / 2) / count;
      below += here;
    }
    return (double x, double z) {
      final double value = source(x, z, false);
      return value.isFinite ? ranks[step(value)] : value;
    };
  }

  /// The unbroken noise of [style], from 0 to 1.
  static Sample style(Pack pack, NoiseAtlas atlas, int seed, Object? style) {
    final NoiseSketch sketch = NoiseSketch(pack, atlas, seed);
    final _AxisSample source = sketch._source(sketch._object(style, 'snippet/style'), BigInt.from(seed), 0);
    return (double x, double z) => source(x, z, false);
  }

  Json _object(dynamic value, [String type = 'snippet/generator']) {
    if (value is Json) return value;
    if (value is String && value.startsWith('snippet/')) {
      final path = snippetFile(type, value);
      if (path != null && pack.files.containsKey(path)) return pack.read(path);
      if (pack.files.containsKey('$value.json')) return pack.read('$value.json');
    }
    throw FormatException('Unresolved noise source $value.');
  }

  double number(Json obj, String name, double fallback) {
    final value = obj[name];
    return value is num && value.isFinite ? value.toDouble() : fallback;
  }

  double _zoom(Json item, double fallback) =>
      math.max(IrisGeneratorStyle.MIN_SCALE, number(item, 'zoom', fallback));
  Sample _formula(Json doc) {
    final vars = <String, Sample>{};
    for (final item in doc['variables'] is List ? doc['variables'] : const []) {
      final v = _object(item);
      if (v['name'] is! String) continue;
      if (Formula.names.contains(v['name']) || vars.containsKey(v['name'])) {
        throw FormatException('Rename the variable ${v['name']}. Iris already has one.');
      }
      if (v.containsKey('styleValue') ||
          v.containsKey('engineValue') ||
          v.containsKey('engineStreamValue')) {
        throw const FormatException(
          'Sample this expression with Iris to include its streams.',
        );
      }
      final value = number(v, 'staticValue', IrisExpressionLoad.staticValue);
      vars[v['name']] = (_, _) => value;
    }
    return Formula('${doc["expression"] ?? ""}', vars).parse();
  }

  _AxisSample _source(Json style, BigInt roll, int depth) {
    if (depth > 18) {
      throw const FormatException(
        'Sample deep or recursive sources with Iris.',
      );
    }
    if (style['seed'] case final int fixed) {
      roll = _NoiseSeed.mix(BigInt.from(seed) ^ _NoiseSeed.mix(BigInt.from(fixed)));
    }
    final tile = roll.toSigned(31).toInt();
    final expr = style['expression'];
    final Sample base, other;
    if (expr is String) {
      if (!pack.files.containsKey('expressions/$expr.json')) {
        throw FormatException('Missing expression $expr.');
      }
      base = _formula(pack.read('expressions/$expr.json'));
      other = _NoiseSeed.secondAxis(base, roll);
    } else if (style['imageMap'] != null) {
      final image = ImageField.load(pack, '${style['imageMap']}');
      if (image.categorical || image.bounds == 'ERROR') {
        throw const FormatException(
          'Choose a scalar image map with a safe out-of-bounds mode.',
        );
      }
      base = image.sample;
      other = _NoiseSeed.secondAxis(base, roll);
    } else {
      final name = '${style["style"] ?? IrisGeneratorStyle.style}';
      // A warp has to run on without a break, so only the choice itself comes in pieces.
      final Sample Function(String, int) draw = _whole && depth == 0 ? atlas.choice : atlas.source;
      base = draw(name, tile);
      other = draw(name, tile + 71);
    }
    final zoom = _zoom(style, IrisGeneratorStyle.zoom),
        power = number(style, 'exponent', IrisGeneratorStyle.exponent);
    final warp = style['fracture'] == null ? null : _object(style['fracture'], 'snippet/style');
    final sample = warp == null ? null : _source(warp, roll + BigInt.from(2934), depth + 1);
    final multiplier = warp == null ? 0 : number(warp, 'multiplier', IrisGeneratorStyle.multiplier);
    final frequency = number(style, 'cellularFrequency', IrisGeneratorStyle.cellularFrequency) * .01;
    final cellScale = frequency / math.max(.00001, number(style, 'cellularZoom', IrisGeneratorStyle.cellularZoom));
    final cells = frequency > 0 ? _NoiseCells(tile) : null;
    double lastX = double.nan, lastZ = double.nan, dx = 0, dz = 0;
    return (x, z, second) {
      x /= zoom;
      z /= zoom;
      if (cells != null) {
        if (cells.sample(x * cellScale, z * cellScale).isNaN) return double.nan;
        x = cells.siteX.toDouble();
        z = cells.siteZ.toDouble();
      }
      if (sample != null && (x != lastX || z != lastZ)) {
        lastX = x;
        lastZ = z;
        dx = (sample(x, z, false) - .5) * multiplier;
        dz = (sample(x, z, true) - .5) * multiplier;
      }
      final value = (second ? other : base)(x + dx, z + dz);
      final result = power == 1
          ? value
          : value.sign * math.pow(value.abs(), power).toDouble();
      return cells == null ? result : .5 * result + .5;
    };
  }

  _AxisSample _layer(Json layer, BigInt salt, int depth) {
    if (depth > 18) {
      throw const FormatException('Sample deeply nested layers with Iris.');
    }
    final oy = number(layer, 'offsetY', IrisNoiseGenerator.offsetY);
    if (!flagOr(layer['enabled'], IrisNoiseGenerator.enabled)) return (_, _, _) => oy;
    final layerSeed = BigInt.from(number(layer, 'seed', IrisNoiseGenerator.seed.toDouble()).round());
    final style = _object(layer['style'] ?? IrisNoiseGenerator.style, 'snippet/style');
    final source = _source(style, salt + BigInt.from(33955677) - layerSeed, depth);
    final frequency = _zoom(layer, IrisNoiseGenerator.zoom);
    final ox = number(layer, 'offsetX', IrisNoiseGenerator.offsetX),
        oz = number(layer, 'offsetZ', IrisNoiseGenerator.offsetZ);
    final octaves = number(layer, 'octaves', IrisNoiseGenerator.octaves.toDouble())
        .clamp(IrisNoiseGenerator.octavesRange.min, IrisNoiseGenerator.octavesRange.max)
        .round();
    final opacity = number(layer, 'opacity', IrisNoiseGenerator.opacity),
        exponent = number(layer, 'exponent', IrisNoiseGenerator.exponent);
    final warps = <(_AxisSample, double)>[];
    if (layer['fracture'] case final List children) {
      for (final (i, raw) in children.indexed) {
        final child = _object(raw);
        if (!flagOr(child['enabled'], IrisNoiseGenerator.enabled)) continue;
        warps.add((_layer(child, salt + layerSeed + BigInt.from(33 + 819 * i), depth + 1),
          number(child, 'opacity', IrisNoiseGenerator.opacity) / 2));
      }
    }
    final negative = flagOr(layer['negative'], IrisNoiseGenerator.negative),
        bezier = flagOr(layer['bezier'], IrisNoiseGenerator.bezier),
        parametric = flagOr(layer['parametric'], IrisNoiseGenerator.parametric),
        sin = flagOr(layer['sinCentered'], IrisNoiseGenerator.sinCentered);
    // Both axes have the same child offsets. Reuse the displacement for
    // the second read to keep nested fractures linear in the tree size.
    double lastX = double.nan, lastZ = double.nan, dx = 0, dz = 0;
    return (x, z, second) {
      if (warps.isNotEmpty && (x != lastX || z != lastZ)) {
        lastX = x;
        lastZ = z;
        dx = dz = 0;
        for (final (warp, offset) in warps) {
          dx += warp(x, z, false) - offset;
          dz += warp(x, z, true) - offset;
        }
      }
      x = (x + dx) / frequency + ox;
      z = (z + dz) / frequency + oz;
      double y = source(x, z, second), total = 1;
      for (int i = 1; i < octaves; i++) {
        final scale = 1 << i;
        y += source(x * scale, z * scale, second) / scale;
        total += 1 / scale;
      }
      y *= opacity / total;
      if (negative) y = opacity - y;
      if (exponent != 1) y = y.sign * math.pow(y.abs(), exponent).toDouble();
      y += oy;
      if (parametric) y = y * y / (y * y + (1 - y) * (1 - y));
      if (bezier) y = y * y * (3 - 2 * y);
      if (sin) y = math.sin(y * math.pi);
      return y;
    };
  }

  Sample _generator(Json doc, List<int>? solo) {
    final generatorSeed = number(doc, 'seed', IrisGenerator.seed.toDouble()).round();
    final low = number(doc, 'cliffHeightMin', IrisGenerator.cliffHeightMin),
        high = number(doc, 'cliffHeightMax', IrisGenerator.cliffHeightMax);
    final zoom = _zoom(doc, IrisGenerator.zoom),
        ox = number(doc, 'offsetX', IrisGenerator.offsetX),
        oz = number(doc, 'offsetZ', IrisGenerator.offsetZ);
    final hc = (low * 10 + 10 + high * generatorSeed + ox + oz).truncate();
    final s = _NoiseSeed.world(seed) + BigInt.from(generatorSeed + hc);
    if (solo != null && solo.isNotEmpty) {
      final graph = NoiseGraph(doc);
      var salt = s;
      for (var i = 1; i < solo.length; i++) {
        final parent = _object(graph.at(solo.sublist(0, i)));
        salt += BigInt.from(
          number(parent, 'seed', IrisNoiseGenerator.seed.toDouble()).round() + 33 + 819 * solo[i],
        );
      }
      final selected = _layer(_object(graph.at(solo)), salt, 0);
      return (x, z) => selected((x + ox) / zoom, (z + oz) / zoom, false);
    }
    final parts = <_AxisSample>[];
    double weight = 0;
    if (doc['composite'] is List) {
      for (final item in doc['composite']) {
        final layer = _object(item);
        parts.add(_layer(layer, s, 0));
        weight += number(layer, 'opacity', IrisNoiseGenerator.opacity);
      }
    }
    final mult = flagOr(doc['multiplicitive'], IrisGenerator.multiplicitive);
    final power = number(doc, 'exponent', IrisGenerator.exponent),
        gain = number(doc, 'opacity', IrisGenerator.opacity);
    final cliff = high <= 0 || low == high ? null :
        _layer(_object(doc['cliffHeightGenerator'] ?? IrisGenerator.cliffHeightGenerator), s + BigInt.from(259739 + hc), 0);
    if (parts.isEmpty || !mult && weight == 0) return (_, _) => 0;
    final factor = number(doc, 'cellFractureHeight', IrisGenerator.cellFractureHeight);
    final scale = math.max(.00001, number(doc, 'cellFractureZoom', IrisGenerator.cellFractureZoom));
    final shuffle = number(doc, 'cellFractureShuffle', IrisGenerator.cellFractureShuffle);
    final size = number(doc, 'cellPercentSize', IrisGenerator.cellPercentSize);
    final cells = factor != 0 ? _NoiseCells(generatorSeed + 46222) : null;
    final warpX = cells != null && shuffle != 0 ? atlas.source('IRIS',generatorSeed + 313) : null;
    final warpZ = cells != null && shuffle != 0 ? atlas.source('IRIS',generatorSeed + 384) : null;
    double height(double rx, double rz) {
      final x = (rx + ox) / zoom;
      final z = (rz + oz) / zoom;
      double total = mult ? 1 : 0;
      for (final layer in parts) {
        final value = layer(x, z, false);
        total = mult ? total * value : total + value;
      }
      if (!mult) total /= weight;
      if (power != 1) {
        total = total.sign * math.pow(total.abs(), power).toDouble();
      }
      total *= gain;
      if (high > 0) {
        final step = low + (high - low) * (cliff?.call(x, z, false) ?? 0);
        total = step == 0 ? 0 : (total * 255 / step + .5).floorToDouble() * step / 255;
      }
      if (cells != null) {
        final u = rx / scale, v = rz / scale;
        final distance = cells.sample(
          (u * .73 + (warpX?.call(u, v) ?? 0) * shuffle) * .01,
          (v * .73 + (warpZ?.call(u, v) ?? 0) * shuffle) * .01,
          cracks: true,
        );
        if (distance > size) total *= factor;
      }
      return total;
    }
    final detail = number(doc, 'surfaceDetail', IrisGenerator.surfaceDetail);
    if (detail == 1) return height;
    // Iris interpolates the four surrounding six-block lattice heights.
    const int columns = 256, rows = 16;
    final Float64List known = Float64List(columns * rows), knownX = Float64List(columns * rows)..fillRange(0, columns * rows, double.nan), knownZ = Float64List(columns * rows);
    double corner(double x, double z) {
      final int at = (z.toInt() & rows - 1) * columns + (x.toInt() & columns - 1);
      if (knownX[at] == x && knownZ[at] == z) return known[at];
      knownX[at] = x;
      knownZ[at] = z;
      return known[at] = height(x * 6, z * 6);
    }
    return (x, z) {
      if (!x.isFinite || !z.isFinite) return double.nan;
      final double i = (x / 6).floorToDouble(), j = (z / 6).floorToDouble();
      final double u = (x - i * 6) / 6, v = (z - j * 6) / 6;
      final nw = corner(i,j);
      if (u == 0 && v == 0) return nw;
      final north = nw + (corner(i+1,j) - nw) * u;
      final sw = corner(i,j+1);
      final south = sw + (corner(i+1,j+1) - sw) * u;
      final smooth = north + (south - north) * v;
      return detail == 0 ? smooth : smooth + (height(x,z) - smooth) * detail;
    };
  }

  Sample sampler(String path,{List<int>? solo,Json? override}) {
    final doc=override ?? pack.read(path);
    return path.startsWith('expressions/')
        ? _formula(doc)
        : _generator(doc, solo);
  }

  NoiseGrid sample(NoiseRequest request, {List<int>? solo, Json? override}) {
    final source=sampler(request.path,solo:solo,override:override);
    final n = request.size;
    final samples = Float32List(n * n);
    for (int j = 0; j < n; j++) {
      _row(request, source, samples, j);
    }
    return NoiseGrid(samples, n);
  }

  void _row(NoiseRequest request, Sample source, Float32List samples, int j) {
    final n = request.size;
    final z = request.z + (j - n ~/ 2) * request.span / n;
    for (int i = 0; i < n; i++) {
      samples[j * n + i] = source(request.x + (i - n ~/ 2) * request.span / n, z);
    }
  }

  /// Yield between batches so the browser can process gestures and stop
  /// work on an obsolete area before computing the rest of the field.
  Future<NoiseGrid?> refine(NoiseRequest request, bool Function() active, {
    List<int>? solo, Json? override,
  }) async {
    if (!active()) return null;
    final source = sampler(request.path, solo: solo, override: override);
    final n = request.size;
    final samples = Float32List(n * n);
    final clock = Stopwatch()..start();
    for (int j = 0; j < n; j++) {
      if (clock.elapsedMilliseconds >= 6) {
        await nextTurn();
        if (!active()) return null;
        clock.reset();
      }
      _row(request, source, samples, j);
    }
    return active() ? NoiseGrid(samples, n) : null;
  }
}

/// Reuses the stops and invalid-sample colour from Iris NoisePalette.
enum NoiseColours {
  terrain(NoisePalettes.terrain),
  signed(NoisePalettes.signed),
  grayscale(NoisePalettes.grayscale);

  final NoisePalette palette;
  const NoiseColours(this.palette);
  int color(double value) => value.isFinite ? lookup[slot(value)] : palette.invalid;

  int slot(double value) {
    final double t = (value - palette.minimum) / (palette.maximum - palette.minimum);
    return (t.clamp(0, 1) * 255).round();
  }

  static final _tables = <NoiseColours, List<int>>{};
  List<int> get lookup => _tables.putIfAbsent(
    this,
    () => List.generate(256, (index) {
      final List<int> stops = palette.stops;
      final t = index * (stops.length - 1) / 255;
      final lo = t.floor(), hi = t.ceil();
      int channel(int offset) {
        final a = (stops[lo] >> offset) & 255, b = (stops[hi] >> offset) & 255;
        return (a + (b - a) * (t - lo)).round();
      }

      return (channel(16) << 16) | (channel(8) << 8) | channel(0);
    }),
  );
}

class NoiseStats {
  final MapBounds box;
  double min = double.infinity, max = double.negativeInfinity;
  double _sum = 0;
  int invalid = 0, clipped = 0;
  int get count => box.samples - invalid;
  double get mean => count == 0 ? double.nan : _sum / count;
  final histogram = List<int>.filled(64, 0);

  NoiseStats(NoiseGrid grid, this.box) {
    if (box.x0 < 0 || box.z0 < 0 || box.x1 > grid.size || box.z1 > grid.size ||
        box.x0 >= box.x1 || box.z0 >= box.z1) {
      throw const FormatException('Invalid noise selection.');
    }
    final Float32List data = grid.data;
    double low = min, high = max, sum = 0;
    for (int z = box.z0; z < box.z1; z++) {
      for (int i = z * grid.size + box.x0; i < z * grid.size + box.x1; i++) {
        final double v = data[i];
        if (!v.isFinite) {
          invalid++;
          continue;
        }
        sum += v;
        if (v < 0 || v > 1) clipped++;
        if (v < low) low = v;
        if (v > high) high = v;
        histogram[v <= 0 ? 0 : v >= 1 ? 63 : (v * 63).round()]++;
      }
    }
    min = low;
    max = high;
    _sum = sum;
  }

  Pixels distribution(NoiseColours palette) {
    final peak = math.max(1, histogram.reduce(math.max));
    final canvas = Pixels(512, 46);
    for (int x = 0; x < 512; x++) {
      final c = palette.color(x / 511);
      final height = (histogram[x ~/ 8] / peak * 33).round();
      for (int y = 0; y < 46; y++) {
        if (y >= 38 || y >= 35 - height && y < 35 && x % 8 < 7) {
          canvas.rgba[y * 512 + x] = Pixels.opaque(c);
        }
      }
    }
    return canvas;
  }

}

class NoiseGrid {
  final Float32List data;
  final int size;
  late final stats = NoiseStats(this, MapBounds(0, 0, size, size));
  int get invalid => stats.invalid;
  int get clipped => stats.clipped;
  double get min => stats.min;
  double get max => stats.max;
  List<int> get histogram => stats.histogram;
  Pixels distribution(NoiseColours palette) => stats.distribution(palette);
  NoiseGrid(this.data, this.size) {
    if (data.length != size * size || size < 1) {
      throw const FormatException('Incomplete grid');
    }
  }
  double at(int x, int y) =>
      data[y.clamp(0, size - 1) * size + x.clamp(0, size - 1)];
  NoiseGrid fitted() {
    if (min >= max) return this;
    final double low = min, range = max - min;
    final Float32List out = Float32List(data.length);
    for (int i = 0; i < out.length; i++) {
      out[i] = (data[i] - low) / range;
    }
    return NoiseGrid(out, size);
  }

  Pixels image({
    NoiseColours colours = NoiseColours.terrain,
    bool relief = false,
    int turn = 0,
    double elevation = 1,
  }) {
    if (relief) return _terrain(colours, turn, elevation);
    final canvas = Pixels(size, size);
    final Uint32List table = Uint32List.fromList(
        <int>[for (final int rgb in colours.lookup) Pixels.opaque(rgb)]);
    final int invalid = Pixels.opaque(colours.color(double.nan));
    final bool signed = colours == NoiseColours.signed;
    final Uint32List rgba = canvas.rgba;
    for (int i = 0; i < rgba.length; i++) {
      final double v = data[i], t = signed ? (v + 1) / 2 : v;
      rgba[i] = !v.isFinite ? invalid : table[t <= 0 ? 0 : t >= 1 ? 255 : (t * 255).round()];
    }
    return canvas;
  }

  // Trace each vertical screen column from the nearest edge to the back
  // of the field. A descending horizon hides slopes behind nearer ridges.
  // Lighting comes from the rotated height gradients, independent of zoom.
  Pixels _terrain(NoiseColours colours, int turn, double elevation) {
    final n=size.clamp(176,512), width=4*n;
    final span=n*.34*elevation.clamp(.01,1.08);
    final base=(span+n*.065).ceil();
    final height=base+2*n+(n*.04).ceil();
    final image=Pixels(width,height);
    final rgba=image.rgba;
    final gain=colours==NoiseColours.signed ? .5 : 1.0;
    final cells=Float32List(size*size);
    final pixels=Uint32List(size*size);
    final last=size-1;
    for(int z=0;z<size;z++) {
      for(int x=0;x<size;x++) {
        final i=z*size+x;
        final v=switch(turn%4) {
          1=>at(z,last-x),2=>at(last-x,last-z),3=>at(last-z,x),_=>data[i],
        };
        cells[i]=v.isFinite ? (gain*v+1-gain).clamp(0,1) : 0;
        pixels[i]=colours.color(v);
      }
    }
    int tint(int color,double light) {
      int channel(int shift)=>(((color>>shift)&255)*light).round().clamp(0,255);
      return 0xff000000 | channel(16) | (channel(8)<<8) | (channel(0)<<16);
    }
    final normalScale=last*span/(4*n);
    for(int z=0;z<size;z++) {
      for(int x=0;x<size;x++) {
        final i=z*size+x;
        final dx=(cells[x==last ? i : i+1]-cells[x==0 ? i : i-1])*normalScale;
        final dz=(cells[z==last ? i : i+size]-cells[z==0 ? i : i-size])*normalScale;
        final diffuse=(.82+.54*dx-.18*dz)/math.sqrt(1+dx*dx+dz*dz);
        final direct=math.max(0.0,diffuse);
        // Low-angle skylight keeps valleys readable without washing out crests.
        pixels[i]=tint(pixels[i],.43+.69*direct+.08*cells[i]);
      }
    }
    int mix(int a,int b,double t) {
      final w=(t*256).round(),v=256-w;
      return 0xff000000 |
        ((((a&0xff00ff)*v+(b&0xff00ff)*w)>>>8)&0xff00ff) |
        ((((a&0xff00)*v+(b&0xff00)*w)>>>8)&0xff00);
    }
    final step=last/n;
    for(int col=0;col<width;col++) {
      final diff=(col+.5)/2-n;
      final front=2*n-diff.abs();
      final bottom=(base+front).round();
      int horizon=bottom;
      for(int d=0;d<=n-diff.abs()+.5;d++) {
        final x=((n+math.min(0.0,diff)-d)*step).clamp(0.0,last.toDouble());
        final z=((n-math.max(0.0,diff)-d)*step).clamp(0.0,last.toDouble());
        final a=x.floor(), b=z.floor(), u=x-a,v=z-b;
        final i=b*size+a, j=a==last ? i : i+1, next=b==last ? 0 : size;
        final value=(cells[i]*(1-u)+cells[j]*u)*(1-v)+
            (cells[i+next]*(1-u)+cells[j+next]*u)*v;
        final y=(base+front-2*d-value*span-n*.035).round().clamp(0,height-1);
        if(y>=horizon) continue;
        final color=mix(mix(pixels[i],pixels[j],u),mix(pixels[i+next],pixels[j+next],u),v);
        if(d==0) {
          final wall=col<n*2 ? 0xff534537 : 0xff40352a;
          for(int k=y+1;k<horizon;k++) {
            rgba[k*width+col]=mix(wall,0xff292420,1-(horizon-k)/math.max(span,horizon-y));
          }
          rgba[y*width+col]=color;
        } else {
          for(int k=y;k<horizon;k++) {
            rgba[k*width+col]=color;
          }
        }
        horizon=y;
      }
    }
    return image;
  }
}

/// Smooth noise from -1 to 1 whose sign changes about every [spacing] blocks,
/// like the smooth fields of caves.
class SmoothNoise {
  static const int _cells = 32;
  final double spacing;
  final Float64List _values = Float64List(_cells * _cells * _cells);

  SmoothNoise(int seed, [this.spacing = 1]) {
    final math.Random random = math.Random(seed);
    for (int i = 0; i < _values.length; i++) {
      _values[i] = random.nextBool() ? 1 : -1;
    }
  }

  double at(double x, double y, double z) {
    final double u = x * 2 / spacing, v = y * 2 / spacing, w = z * 2 / spacing;
    final int a = u.floor(), b = v.floor(), c = w.floor();
    double ease(double t) => t * t * (3 - 2 * t);
    double mix(double from, double to, double share) => from + (to - from) * share;
    double value(int i, int j, int k) => _values[(((b + j) % _cells) * _cells + (c + k) % _cells) * _cells + (a + i) % _cells];
    final double s = ease(u - a), t = ease(v - b), r = ease(w - c);
    double row(int j, int k) => mix(value(0, j, k), value(1, j, k), s);
    return mix(mix(row(0, 0), row(1, 0), t), mix(row(0, 1), row(1, 1), t), r);
  }
}
