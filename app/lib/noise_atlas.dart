import 'dart:async';
import 'dart:collection';
import 'dart:math' as math;
import 'dart:typed_data';

import 'atlas.dart' show Json;
import 'choices.dart';
import 'iris_data.dart' show NoiseStyle;
import 'iris_values.dart';
import 'noise.dart';
import 'noise_graph.dart';
import 'noise_grid.dart';
import 'pack.dart';
import 'pack_kinds.dart' show PackKind;
import 'pixels.dart';
import 'resources.dart' show PackNames;
import 'sketches.dart';

/// One picture on the wall: a style of Iris, or a pack [file] that makes noise.
class WallPicture extends Choice {
  /// The family that Iris gives a style, or what the file is in the pack.
  final String family;
  const WallPicture(super.key, this.family, [super.detail, super.file, super.name]);
}

/// Everything the wall can show: the files of a pack, then the styles by family.
class NoiseWall {
  static const List<PackKind> _kinds = <PackKind>[PackKind.terrain, PackKind.noise];
  final List<WallPicture> pictures;

  /// How many pictures each family has, in the order of the wall.
  final Map<String, int> families;

  NoiseWall._(this.pictures) : families = <String, int>{} {
    for (final WallPicture picture in pictures) {
      families[picture.family] = (families[picture.family] ?? 0) + 1;
    }
  }

  factory NoiseWall(List<NoiseStyle> styles, PackNames names) {
    final Map<String, List<WallPicture>> families = <String, List<WallPicture>>{};
    for (final NoiseStyle style in styles) {
      (families[style.family] ??= <WallPicture>[]).add(WallPicture(style.id, style.family, style.description));
    }
    return NoiseWall._(<WallPicture>[
      for (final PackKind kind in _kinds)
        for (final String file in names.sorted(kind)) WallPicture(file, kind.title, '', file, names.of(file).full),
      for (final List<WallPicture> family in families.values) ...family,
    ]);
  }

  late final Choices _all = Choices.of(pictures);

  WallPicture? operator [](String key) => _all.find(key) as WallPicture?;

  /// The pictures of [family] that match [term], the best match first.
  List<WallPicture> find(String term, {String? family}) => <WallPicture>[
    for (final Choice picture in _all.match(term))
      if (picture case final WallPicture found when found.family == family || !families.containsKey(family)) found,
  ];
}

/// The widths a picture can have. Pictures grow until their row is full.
const List<double> wallSizes = <double>[104, 144, 192, 264, 360];

/// Where the pictures of the wall go.
class WallGrid {
  static const double gap = 8, inset = 3, caption = 22;

  /// The height of a relief by its width.
  static const double reliefShape = 432 / 704;
  final int columns;
  final double card, height;

  WallGrid._(this.columns, this.card, bool relief) : height = (card - 2 * inset) * (relief ? reliefShape : 1);
  factory WallGrid(double width, double size, {required bool relief}) {
    final int columns = math.max(1, ((width + gap) / (size + gap)).floor());
    return WallGrid._(columns, (width - (columns - 1) * gap) / columns, relief);
  }

  double get picture => card - 2 * inset;
  double get row => height + 2 * inset + caption + gap;
  int rows(int pictures) => (pictures / columns).ceil();

  double _at(int picture) => picture ~/ columns * row;

  /// The first picture that is not cut off when the wall is scrolled to [top].
  int first(double top) => (top / row).ceil() * columns;

  /// Where to scroll so that [picture] stays where it was in the grid [before].
  double follow(WallGrid before, double top, int picture) => math.max(0, _at(picture) - before._at(picture) + top);

  /// Where to scroll so that [picture] is inside [height].
  double reveal(int picture, double top, double height) {
    final double at = _at(picture);
    return top.clamp((at + row - height).clamp(0, at), at);
  }
}

/// The samples that Iris took of a style.
NoiseGrid styleGrid(Uint8List tile) =>
    NoiseGrid(Float32List.fromList(<double>[for (final int v in tile) v / 255]), math.sqrt(tile.length).round());

Pixels stylePicture(Uint8List tile, NoiseColours colours) {
  final Uint8List every = Uint8List.fromList(List<int>.generate(256, (int v) => v));
  final Uint32List table = styleGrid(every).image(colours: colours).rgba;
  final int size = math.sqrt(tile.length).round();
  final Pixels picture = Pixels(size, size);
  for (int i = 0; i < tile.length; i++) {
    picture.rgba[i] = table[tile[i]];
  }
  return picture;
}

/// Mixes each four pixels into one. An empty one counts for the opacity only.
Pixels halfSize(Pixels image) {
  final Pixels half = Pixels(image.width ~/ 2, image.height ~/ 2);
  final Uint32List from = image.rgba, to = half.rgba;
  final int width = image.width;
  for (int y = 0, at = 0; y < half.height; y++) {
    for (int x = 0, i = y * 2 * width; x < half.width; x++, i += 2, at++) {
      final int a = from[i], b = from[i + 1], c = from[i + width], d = from[i + width + 1];
      if (a | b | c | d == 0) continue;
      to[at] = (a & b & c & d) >>> 24 == 255 ? _mix(a, b, c, d) : _blend(<int>[a, b, c, d]);
    }
  }
  return half;
}

/// Red and blue share one number, with room above each for the sum of four.
int _mix(int a, int b, int c, int d) {
  final int rest = (a & 0xff00ff) + (b & 0xff00ff) + (c & 0xff00ff) + (d & 0xff00ff) + 0x20002;
  final int green = (a >>> 8 & 255) + (b >>> 8 & 255) + (c >>> 8 & 255) + (d >>> 8 & 255) + 2;
  return 0xff000000 | rest >>> 2 & 0xff00ff | (green >>> 2) << 8;
}

int _blend(List<int> pixels) {
  int red = 0, green = 0, blue = 0, opacity = 0;
  for (final int pixel in pixels) {
    final int alpha = pixel >>> 24;
    opacity += alpha;
    red += (pixel & 255) * alpha;
    green += (pixel >>> 8 & 255) * alpha;
    blue += (pixel >>> 16 & 255) * alpha;
  }
  if (opacity == 0) return 0;
  return Pixels.channels((red / opacity).round(), (green / opacity).round(), (blue / opacity).round(), (opacity / 4).round());
}

/// Finished pictures by what they show. Past [limit] bytes the one used
/// longest ago goes first.
class PictureShelf {
  final int limit;
  final LinkedHashMap<Object, Pixels> _pictures = LinkedHashMap<Object, Pixels>();
  int get bytes => _bytes;
  int _bytes = 0;
  PictureShelf(this.limit);

  Pixels? take(Object key) {
    final Pixels? picture = _pictures.remove(key);
    if (picture != null) _pictures[key] = picture;
    return picture;
  }

  void put(Object key, Pixels picture) {
    _drop(key);
    _pictures[key] = picture;
    _bytes += picture.rgba.lengthInBytes;
    while (_bytes > limit && _pictures.length > 1) {
      _drop(_pictures.keys.first);
    }
  }

  void _drop(Object key) => _bytes -= _pictures.remove(key)?.rgba.lengthInBytes ?? 0;

  void clear() {
    _pictures.clear();
    _bytes = 0;
  }
}

class _Order {
  final Object key;
  final SketchJob<Pixels> Function() draw;
  final void Function(Pixels? picture) done;
  SketchJob<Pixels>? job;
  _Order(this.key, this.draw, this.done);
}

/// Draws what is asked for in its order, a few pictures at a time.
class PictureQueue {
  final PictureShelf shelf;
  final int lanes;
  final LinkedHashMap<Object, _Order> _orders = LinkedHashMap<Object, _Order>();
  int _running = 0;
  bool _woken = false;
  PictureQueue(this.shelf, {this.lanes = 4});

  bool get idle => _orders.isEmpty;

  /// [done] gets null when the picture cannot be drawn. Each [owner] waits for one picture.
  void ask(Object owner, Object key, SketchJob<Pixels> Function() draw, void Function(Pixels? picture) done) {
    drop(owner);
    _orders[owner] = _Order(key, draw, done);
    _next();
  }

  /// [owner] left the screen.
  void drop(Object owner) {
    final SketchJob<Pixels>? job = _orders.remove(owner)?.job;
    if (job == null) return;
    job.cancel();
    _running--;
    if (_woken) return;
    // A scroll drops a whole row. The rows behind it start afterwards.
    _woken = true;
    scheduleMicrotask(() {
      _woken = false;
      _next();
    });
  }

  void _next() {
    for (final MapEntry<Object, _Order> order in _orders.entries.toList()) {
      if (_running >= lanes) return;
      if (order.value.job == null) unawaited(_draw(order.key, order.value));
    }
  }

  Future<void> _draw(Object owner, _Order order) async {
    _running++;
    final SketchJob<Pixels> job = order.job = order.draw();
    Pixels? picture;
    try {
      picture = await job.result;
    } catch (_) {
      picture = null;
    }
    if (!identical(_orders[owner], order)) return;
    _orders.remove(owner);
    _running--;
    if (picture != null) shelf.put(order.key, picture);
    order.done(picture);
    _next();
  }
}

/// A style with the settings it is looked at with. The pack does not know them.
class StyleTrial {
  static const String path = 'generators/trial.json';
  final String style;
  double zoom = IrisGeneratorStyle.zoom, exponent = IrisGeneratorStyle.exponent;
  int octaves = IrisGeneratorStyle.octaves, seed = IrisNoiseGenerator.seed;
  (Object, Pack)? _made;
  StyleTrial(this.style);

  Json get settings => <String, dynamic>{
    'style': style,
    if (zoom != IrisGeneratorStyle.zoom) 'zoom': zoom,
    if (octaves != IrisGeneratorStyle.octaves) 'octaves': octaves,
    if (exponent != IrisGeneratorStyle.exponent) 'exponent': exponent,
  };

  Json get layer => <String, dynamic>{
    'style': settings,
    if (seed != IrisNoiseGenerator.seed) 'seed': seed,
  };

  Json get generator => <String, dynamic>{NoiseGraph.root: <dynamic>[layer]};

  /// Holds only this generator, at [path].
  Pack pack(String project) {
    final Object now = (project, zoom, exponent, octaves, seed);
    if (_made case (final Object before, final Pack known) when before == now) return known;
    final Pack made = Pack(project, <String, Uint8List>{path: encodeDocument(generator)});
    _made = (now, made);
    return made;
  }

  static final Map<int, int> _middles = <int, int>{};

  /// The preview seed at which a sketch reads tiles of [length] samples from
  /// their middle, so a style starts as the picture on the wall.
  static int middle(int length) => _middles.putIfAbsent(length, () {
    const int tries = 1000;
    const String mark = 'A';
    final int size = math.sqrt(length).round(), half = size ~/ 2;
    final NoiseAtlas atlas = NoiseAtlas(<String, Uint8List>{mark: Uint8List(length)..[half * size + half] = 255});
    final StyleTrial trial = StyleTrial(mark);
    final Pack alone = trial.pack('trial');
    for (int seed = 0; seed < tries; seed++) {
      if (NoiseSketch(alone, atlas, seed).sampler(path, override: trial.generator)(0, 0) == 1) return seed;
    }
    return 0;
  });
}
