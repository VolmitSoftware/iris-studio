import 'dart:math' as math;

import 'atlas.dart' show Json;
import 'iris_values.dart';
import 'pixels.dart';
import 'water_config.dart' show flagOr;

/// The rows of one layer, with the lowest block they are on.
typedef DrawnLayer = ({int up, int height, int right, int out, List<String> rows});

/// A symbol of the legend and how often one of its characters turns it by a quarter.
typedef DrawnInk = ({Json symbol, int quarters});

/// Whether a [symbol] leaves the block of its material as it is, so that logs stand.
bool isUpright(Json symbol) =>
    symbol['fixture'] == null &&
    symbol['turn'] == null &&
    (symbol['form'] ?? DrawingSymbol.form) == DrawingSymbol.form &&
    Drawing.characters(symbol).length == 1;

/// The part shape that is written as rows of characters.
class Drawing {
  static const String blank = ' ';
  final Json data;
  Drawing(this.data);

  static List<dynamic> _items(Object? list) => list is List<dynamic> ? list : const <dynamic>[];
  static Iterable<Json> _list(Object? list) => _items(list).whereType<Json>();
  static int _blocks(Json layer, String name, int usual) => (layer[name] as num? ?? usual).round();
  static List<String> _rowsOf(Json layer) => <String>[for (final Object? row in _items(layer['rows'])) '${row ?? ''}'];
  static String characters(Json symbol) => '${symbol['symbol'] ?? DrawingSymbol.symbol}';

  List<Json> get legend => _list(data['legend']).toList();

  late final Map<String, DrawnInk> inks = <String, DrawnInk>{
    for (final Json symbol in legend)
      for (final (int turn, String character) in characters(symbol).split('').indexed)
        character: (symbol: symbol, quarters: switch (symbol['turn']) { final num degrees => degrees ~/ 90 + turn, _ => turn }),
  };

  late final List<DrawnLayer> layers = () {
    final List<DrawnLayer> drawn = <DrawnLayer>[];
    int up = 0;
    for (final Json layer in _list(data['layers'])) {
      final int height = _blocks(layer, 'height', DrawingLayer.height);
      drawn.add((
        up: up,
        height: height,
        right: _blocks(layer, 'right', DrawingLayer.right),
        out: _blocks(layer, 'out', DrawingLayer.out),
        rows: _rowsOf(layer),
      ));
      up += height;
    }
    return drawn;
  }();

  late final int width = <int>[
    for (final DrawnLayer layer in layers)
      for (final String row in layer.rows) layer.right + row.length,
  ].fold(0, math.max);
  late final int depth = <int>[for (final DrawnLayer layer in layers) layer.out + layer.rows.length].fold(0, math.max);
  late final int height = layers.fold(0, (int sum, DrawnLayer layer) => sum + layer.height);

  /// The characters in the rows that the legend does not have.
  Set<String> get strangers => <String>{
    for (final DrawnLayer layer in layers)
      for (final String row in layer.rows) ...row.split('').where((String character) => character != blank && !inks.containsKey(character)),
  };

  String at(int layer, int x, int z) {
    final DrawnLayer drawn = layers[layer];
    final int column = x - drawn.right, line = z - drawn.out;
    if (column < 0 || line < 0 || line >= drawn.rows.length) return blank;
    final String row = drawn.rows[line];
    return column < row.length ? row[column] : blank;
  }

  /// Whether a character fits there. The drawing grows by the row or column next to it.
  bool takes(int x, int z) =>
      x >= -1 && z >= -1 && x <= width && z <= depth &&
      (x >= 0 && x < width || width < PackLimits.MAX_DRAWING_SIZE) &&
      (z >= 0 && z < depth || depth < PackLimits.MAX_DRAWING_SIZE);

  /// Writes [character] into a layer of [data]. Rows never get shorter, so the drawing stays on its place.
  void write(int layer, Iterable<(int, int)> spots, String character) {
    final Iterable<(int, int)> changed = <(int, int)>[
      for (final (int x, int z) in spots)
        if (takes(x, z) && at(layer, x, z) != character) (x, z),
    ];
    final int left = changed.any(((int, int) spot) => spot.$1 < 0) ? 1 : 0;
    final int back = changed.any(((int, int) spot) => spot.$2 < 0) ? 1 : 0;
    final List<Json> all = _list(data['layers']).toList();
    for (final Json other in all) {
      if (_rowsOf(other).isEmpty) continue;
      _put(other, 'right', _blocks(other, 'right', DrawingLayer.right) + left, DrawingLayer.right);
      _put(other, 'out', _blocks(other, 'out', DrawingLayer.out) + back, DrawingLayer.out);
    }
    for (final (int x, int z) in changed) {
      _write(all[layer], x + left, z + back, character);
    }
  }

  static void _put(Json layer, String name, int value, int usual) =>
      value == usual ? layer.remove(name) : layer[name] = value;

  static void _write(Json layer, int x, int z, String character) {
    List<String> rows = _rowsOf(layer);
    int right = rows.isEmpty ? x : _blocks(layer, 'right', DrawingLayer.right);
    int out = rows.isEmpty ? z : _blocks(layer, 'out', DrawingLayer.out);
    if (x < right) {
      rows = <String>[for (final String row in rows) row.isEmpty ? row : blank * (right - x) + row];
      right = x;
    }
    if (z < out) {
      rows = <String>[...List<String>.filled(out - z, ''), ...rows];
      out = z;
    }
    while (rows.length <= z - out) {
      rows.add('');
    }
    final String row = rows[z - out].padRight(x - right + 1);
    rows[z - out] = row.replaceRange(x - right, x - right + 1, character);
    layer['rows'] = rows;
    _put(layer, 'right', right, DrawingLayer.right);
    _put(layer, 'out', out, DrawingLayer.out);
  }

  /// A character that stands for nothing yet.
  String get unused {
    final Iterable<int> codes = <int>[for (int code = 0x21; code < 0x7f; code++) code, for (int code = 0xc0; code < 0x180; code++) code];
    return codes.map(String.fromCharCode).firstWhere((String character) => !inks.containsKey(character));
  }

  /// Gives a symbol another character in the legend and in every row, or none with null, which takes it out.
  void rename(int symbol, String? to) {
    final Json renamed = legend[symbol];
    final String from = characters(renamed);
    if (to != null) {
      final Set<String> others = <String>{...inks.keys}..removeAll(from.split(''));
      if (to.length != 1 && to.length != 4 || to.contains(blank) || to.split('').toSet().length != to.length) {
        throw StateError('Use one or four different characters.');
      }
      if (to.split('').any(others.contains)) throw StateError('Use characters that no other symbol has.');
    }
    final Map<String, String> next = <String, String>{
      for (final (int turn, String character) in from.split('').indexed)
        character: to == null ? blank : to[turn < to.length ? turn : 0],
    };
    for (final Json layer in _list(data['layers'])) {
      final List<String> rows = _rowsOf(layer);
      if (rows.isEmpty) continue;
      layer['rows'] = <String>[
        for (final String row in rows) row.split('').map((String character) => next[character] ?? character).join(),
      ];
    }
    to == null ? (data['legend'] as List<dynamic>).remove(renamed) : renamed['symbol'] = to;
  }

  void addLayer(int at) =>
      data['layers'] = <dynamic>[..._items(data['layers'])]..insert(at, <String, dynamic>{'rows': <String>[]});
  void addSymbol(String character) =>
      data['legend'] = <dynamic>[..._items(data['legend']), <String, dynamic>{'symbol': character}];

  /// How far apart the characters are in [swatches].
  static const int swatch = 3;

  /// A recipe that has every character of the legend alone, side by side.
  Json swatches(Json recipe, Json part) => <String, dynamic>{
    ...recipe,
    'parts': <Json>[
      for (final (int i, String character) in inks.keys.indexed)
        <String, dynamic>{
          'role': ?part['role'],
          'offset': <String, dynamic>{'x': i * swatch},
          'drawing': <String, dynamic>{
            'legend': legend,
            'layers': <Json>[
              <String, dynamic>{'rows': <String>[character]},
            ],
          },
        },
    ],
  }..remove('wear')..remove('decorations');
}

/// How a layer is shown from above, with an empty row and column on every side that it can grow into.
class DrawingPicture {
  final Drawing drawing;
  final int layer, cell;
  const DrawingPicture(this.drawing, this.layer, this.cell);

  int get width => (drawing.width + 2) * cell + 1;
  int get height => (drawing.depth + 2) * cell + 1;

  (int, int) spot(double x, double y) => ((x / cell).floor() - 1, (y / cell).floor() - 1);

  /// [over] holds the characters of a stroke that is not written yet, and [marked] is the chosen one.
  Pixels draw(Map<String, int> colors, {required bool dark, String? marked, Map<(int, int), String> over = const <(int, int), String>{}}) {
    final Pixels image = Pixels(width, height);
    final int paper = dark ? 0xff221f1e : 0xfffaf8f7, line = dark ? 0xff3a3533 : 0xffe2dcd9;
    void fill(int x0, int y0, int x1, int y1, int color) {
      for (int y = math.max(0, y0); y < math.min(height, y1); y++) {
        image.rgba.fillRange(y * width + math.max(0, x0), y * width + math.min(width, x1), color);
      }
    }

    image.rgba.fillRange(0, image.rgba.length, paper);
    for (int x = 1; x <= drawing.width + 1; x++) {
      fill(x * cell, cell, x * cell + 1, height - cell, line);
    }
    for (int z = 1; z <= drawing.depth + 1; z++) {
      fill(cell, z * cell, width - cell, z * cell + 1, line);
    }
    for (int z = -1; z <= drawing.depth; z++) {
      for (int x = -1; x <= drawing.width; x++) {
        final String character = over[(x, z)] ?? drawing.at(layer, x, z);
        final DrawnInk? drawn = drawing.inks[character];
        if (drawn == null) continue;
        final int left = (x + 1) * cell + 1, top = (z + 1) * cell + 1, side = cell - 1;
        final int color = colors[character] ?? line;
        final String form = _form(drawn.symbol);
        if (flagOr(drawn.symbol['clear'], DrawingSymbol.clear)) {
          for (int i = 0; i < side; i++) {
            fill(left + i, top + i, left + i + 1, top + i + 1, 0xff808080);
          }
        } else if (form == 'STAIRS') {
          final int half = side ~/ 2, low = _darker(color);
          fill(left, top, left + side, top + side, color);
          switch (drawn.quarters % 4) {
            case 0: fill(left, top + side - half, left + side, top + side, low);
            case 1: fill(left, top, left + half, top + side, low);
            case 2: fill(left, top, left + side, top + half, low);
            case _: fill(left + side - half, top, left + side, top + side, low);
          }
        } else {
          final int gap = form == DrawingSymbol.form ? 0 : math.max(1, side ~/ 5);
          fill(left + gap, top + gap, left + side - gap, top + side - gap, color);
        }
        if (character == marked && cell > 4) {
          final int dot = math.max(1, side ~/ 3), gap = (side - dot) ~/ 2;
          fill(left + gap, top + gap, left + gap + dot, top + gap + dot, _isLight(colors[character] ?? paper) ? 0xff000000 : 0xffffffff);
        }
      }
    }
    return image;
  }

  static bool _isLight(int color) => (color & 255) * 3 + (color >> 8 & 255) * 6 + (color >> 16 & 255) > 1280;
  static int _darker(int color) =>
      Pixels.channels((color & 255) * 5 ~/ 9, (color >> 8 & 255) * 5 ~/ 9, (color >> 16 & 255) * 5 ~/ 9);

  /// What a symbol is cut to, also where its fixture says so.
  static String _form(Json symbol) {
    final Object? fixture = symbol['fixture'];
    if (fixture == null) return '${symbol['form'] ?? DrawingSymbol.form}';
    return fixture is Json && '${fixture['block']}'.split('[').first.endsWith('_stairs') ? 'STAIRS' : '';
  }
}
