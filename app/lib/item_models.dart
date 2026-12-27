part of 'atlas.dart';

/// An item, and what its entry in a loot table says about its look: the colour of leather, the
/// base colour of a shield and the number of a custom model.
typedef ItemFace = ({String name, int? dye, String? base, num? model});

/// [id] as loot names it, where DIAMOND_SWORD is minecraft:diamond_sword.
ItemFace itemFace(String id) => (name: _plain(id.trim().toLowerCase().replaceAll(' ', '_')), dye: null, base: null, model: null);

typedef _Move = _Point Function(_Point p);

/// One model of a definition. [move] is in sixteenths of a block from its lowest corner.
typedef _ItemPart = ({Json node, _Move move});

/// Reads the definitions in `items/`, as they are for an item that lies in a slot and is not in use.
class _ItemModels {
  final _BlockModels files;
  const _ItemModels(this.files);

  static _Point _still(_Point p) => p;

  List<_ItemPart> parts(ItemFace item) {
    final List<_ItemPart> found = <_ItemPart>[];
    final Json definition = files._file('items', item.name);
    if (definition.isNotEmpty) {
      _collect(definition['model'], item, _still, found, 0);
    } else {
      // As it was before 1.21.4.
      final int name = item.name.indexOf(':') + 1;
      final String older = '${item.name.substring(0, name)}item/${item.name.substring(name)}';
      if (files._file('models', older).isNotEmpty) found.add((node: <String, dynamic>{'model': older}, move: _still));
    }
    return found;
  }

  void _collect(Object? node, ItemFace item, _Move outer, List<_ItemPart> found, int depth) {
    if (node is! Json || depth > 12) return;
    final _Move? own = _transformation(node['transformation']);
    final _Move move = own == null ? outer : (_Point p) => outer(own(p));
    void next(Object? child) => _collect(child, item, move, found, depth + 1);
    switch (_plain('${node['type']}')) {
      case 'model' || 'special':
        found.add((node: node, move: move));
      case 'composite':
        (node['models'] as List<dynamic>).forEach(next);
      case 'condition':
        final bool dyed = _plain('${node['property']}') == 'has_component' && _plain('${node['component']}') == 'dyed_color';
        next(node[dyed && item.dye != null ? 'on_true' : 'on_false']);
      case 'select':
        next(_selected(node));
      case 'range_dispatch':
        next(_ranged(node, item));
      case 'empty' || 'bundle/selected_item':
        break;
      case _:
        if (_named(node, 0) case final String model) found.add((node: <String, dynamic>{'model': model}, move: move));
    }
  }

  static Object? _selected(Json node) {
    final String? value = switch (_plain('${node['property']}')) {
      'display_context' => 'gui',
      'context_dimension' => 'overworld',
      'main_hand' => 'right',
      _ => null,
    };
    final List<Json> cases = (node['cases'] as List<dynamic>).cast<Json>();
    for (final Json one in cases) {
      final Object? when = one['when'];
      if (value != null && (when is List<dynamic> ? when : <Object?>[when]).any((Object? each) => _plain('$each') == value)) {
        return one['model'];
      }
    }
    return node['fallback'] ?? cases.firstOrNull?['model'];
  }

  static Object? _ranged(Json node, ItemFace item) {
    final num value = switch (_plain('${node['property']}')) {
      'custom_model_data' when (node['index'] ?? 0) == 0 => item.model ?? 0,
      'count' => 1,
      _ => 0,
    };
    final num scaled = value * (node['scale'] as num? ?? 1);
    final List<Json> entries = (node['entries'] as List<dynamic>).cast<Json>();
    Json? best;
    for (final Json entry in entries) {
      final num from = entry['threshold'] as num;
      if (from <= scaled && (best == null || from >= (best['threshold'] as num))) best = entry;
    }
    return best?['model'] ?? node['fallback'] ?? entries.firstOrNull?['model'];
  }

  /// The first model that a definition of a mod names, whatever it depends on.
  static String? _named(Object? node, int depth) {
    if (depth > 12) return null;
    if (node case {'model': final String name}) return name;
    final Iterable<Object?> children = switch (node) {
      final Json map => map.values,
      final List<dynamic> list => list,
      _ => const <Object?>[],
    };
    for (final Object? child in children) {
      if (_named(child, depth + 1) case final String name) return name;
    }
    return null;
  }

  static _Move? _transformation(Object? json) {
    if (json is! Json) return null;
    List<double> read(String name, List<double> usual) =>
        <double>[for (final num n in (json[name] as List<dynamic>? ?? usual).cast<num>()) n.toDouble()];
    final List<double> at = read('translation', const <double>[0, 0, 0]), by = read('scale', const <double>[1, 1, 1]);
    final _Move left = _turned(read('left_rotation', const <double>[0, 0, 0, 1]));
    final _Move right = _turned(read('right_rotation', const <double>[0, 0, 0, 1]));
    final _Point shift = _Point(at[0], at[1], at[2]) * 16;
    return (_Point p) {
      final _Point turned = right(p);
      return left(_Point(turned.x * by[0], turned.y * by[1], turned.z * by[2])) + shift;
    };
  }

  static _Move _turned(List<double> quaternion) {
    final _Point axis = _Point(quaternion[0], quaternion[1], quaternion[2]);
    final double w = quaternion[3];
    return (_Point p) {
      final _Point side = axis.cross(p);
      return p + side * (2 * w) + axis.cross(side) * 2;
    };
  }

  /// The inherited value of [read] for the model [name].
  T? _inherited<T extends Object>(String name, T? Function(Json model) read) {
    String? id = _plain(name);
    for (int depth = 0; id != null && depth < 32; depth++) {
      final Json model = files._file('models', id);
      if (read(model) case final T value) return value;
      final Object? parent = model['parent'];
      id = parent is String ? _plain(parent) : null;
    }
    return null;
  }

  /// How the slot shows [name]: turned, resized and moved, with x to the right, y up and z to the
  /// viewer. Without the files of the game nothing says how a model of a mod lies there.
  ({_Move move, bool front}) slot(String name, {bool statue = false}) {
    final Json gui = _inherited(name, (Json model) => switch (model['display']) {
      {'gui': final Json gui} => gui,
      _ => null,
    }) ?? (files._file('models', 'block/block').isEmpty ? _block : const <String, dynamic>{});
    List<double> read(String key, double usual) =>
        <double>[for (final num n in (gui[key] as List<dynamic>? ?? <double>[usual, usual, usual]).cast<num>()) n.toDouble()];
    final List<double> turn = read('rotation', 0), at = read('translation', 0), by = read('scale', 1);
    // The code that draws a statue turns it upside down, and its slot turns it back.
    final _Point middle = _Point(8, statue ? 16 : 8, 8);
    return (
      move: (_Point p) {
        final _Point c = p - middle;
        return _Point(c.x * by[0], c.y * by[1], c.z * by[2])
                .rotate('z', statue ? 0 : turn[2])
                .rotate('y', turn[1])
                .rotate('x', turn[0]) +
            _Point(at[0], at[1], at[2]);
      },
      front: _inherited(name, (Json model) => model['gui_light']) == 'front',
    );
  }

  static const Json _block = <String, dynamic>{
    'rotation': <num>[30, 225, 0],
    'scale': <num>[.625, .625, .625],
  };

  /// The texture that [key] stands for in [model].
  static String? texture(Json model, Object? key) {
    final Json textures = model['textures'] as Json? ?? const <String, dynamic>{};
    for (int depth = 0; depth < 16; depth++) {
      if (key case {'sprite': final Object sprite}) key = sprite;
      if (key is! String) return null;
      if (!key.startsWith('#')) return _plain(key);
      key = textures[key.substring(1)];
    }
    return null;
  }
}

/// The picture of a 3D item is as large as that of a block, and that of a flat one has no margin.
const int _solidItem = 68, _flatItem = 64;

extension ItemPictures on Atlas {
  /// The picture of an item in a slot. Null when nobody knows what it looks like.
  Pixels? item(ItemFace item) {
    if (_items.containsKey(item)) return _items[item];
    // 18 KB each.
    if (_items.length >= 512) _items.remove(_items.keys.first);
    return _items[item] = _drawItem(item);
  }

  /// The picture of [item] when nothing is left to draw for it.
  Pixels? drawnItem(ItemFace item) => _items[item];

  Pixels? _drawItem(ItemFace item) {
    Pixels? picture;
    try {
      picture = _defined(item);
    } on FormatException {
      picture = null;
    } on TypeError {
      picture = null;
    } on RangeError {
      picture = null;
    }
    if (picture != null && !picture.blank) return picture;
    final int name = item.name.indexOf(':') + 1;
    final String sprite = '${item.name.substring(0, name)}item/${item.name.substring(name)}';
    if (_hasImage(sprite)) return _flat(<Pixels>[_square(sprite)]);
    return knows(item.name) ? icon(item.name) : null;
  }

  Pixels? _defined(ItemFace item) {
    final _ItemModels models = _ItemModels(_modded.models);
    final List<Pixels> layers = <Pixels>[];
    final List<_Surface> faces = <_Surface>[];
    for (final _ItemPart(:Json node, :_Move move) in models.parts(item)) {
      if (node case {'type': final String type, 'base': final String base, 'model': final Json special}) {
        if (_plain(type) == 'special') {
          final bool statue = _plain('${special['type']}') == 'copper_golem_statue';
          faces.addAll(_inSlot(item, _specialItem(item), models.slot(base, statue: statue), _ItemModels._still));
          continue;
        }
      }
      final String name = _plain(node['model'] as String);
      final Json model = models.files._model(name, <String>{});
      final List<dynamic>? tints = node['tints'] as List<dynamic>?;
      int? tint(int index) => tints == null || index < 0 || index >= tints.length ? null : _itemTint(tints[index], item);
      if (model['elements'] is List<dynamic>) {
        faces.addAll(_inSlot(item, _itemElements(item, name, model, tint), models.slot(name), move));
        continue;
      }
      for (int i = 0; _ItemModels.texture(model, '#layer$i') != null; i++) {
        final String layer = _ItemModels.texture(model, '#layer$i')!;
        if (!_hasImage(layer)) continue;
        final Pixels sprite = _square(layer);
        layers.add(switch (tint(i)) {
          final int colour when colour != 0xffffff => Pixels.view(sprite.width, sprite.height, _Rays._tinted(sprite, colour)),
          _ => sprite,
        });
      }
    }
    if (faces.isEmpty) return layers.isEmpty ? null : _flat(layers);
    final Pixels picture = _solid(faces);
    if (layers.isNotEmpty) {
      const int margin = (_solidItem - _flatItem) ~/ 2;
      picture.draw(_flat(layers).scaled(_flatItem, _flatItem), margin, margin);
    }
    return picture;
  }

  /// The first frame of a texture.
  Pixels _square(String id) {
    final Pixels whole = texture(id);
    return whole.height > whole.width
        ? Pixels.view(whole.width, whole.width, Uint32List.sublistView(whole.rgba, 0, whole.width * whole.width))
        : whole;
  }

  static Pixels _flat(List<Pixels> layers) {
    final int edge = layers.map((Pixels layer) => layer.width).reduce(math.max);
    final int size = edge * math.max(1, _flatItem ~/ edge);
    final Pixels picture = Pixels(size, size);
    for (final Pixels layer in layers) {
      picture.draw(layer.scaled(size, size), 0, 0);
    }
    return picture;
  }

  int _itemTint(Object? json, ItemFace item) {
    if (json is! Json) return 0xffffff;
    final String type = _plain('${json['type']}');
    if (type == 'dye' && item.dye != null) return item.dye!;
    if (type == 'grass') return _iris.tint('grass_block', const <String, String>{}, 0);
    return switch (json['value'] ?? json['default']) {
      final int colour => colour & 0xffffff,
      [final num red, final num green, final num blue] =>
        (red * 255).round() << 16 | (green * 255).round() << 8 | (blue * 255).round(),
      _ => 0xffffff,
    };
  }

  /// The boxes of a model with the textures and colours that the definition gives them. A mod that
  /// gives no colour may have it in its code.
  Iterable<_Element> _itemElements(ItemFace item, String name, Json model, int? Function(int index) tint) sync* {
    final bool modded = item.name.contains(':');
    for (final Json element in (model['elements'] as List<dynamic>).cast<Json>()) {
      final Json faces = <String, dynamic>{};
      for (final MapEntry<String, dynamic>(key: String side, value: Object? value) in (element['faces'] as Json).entries) {
        final Json face = value as Json;
        final String? texture = _ItemModels.texture(model, face['texture']);
        final int index = face['tintindex'] as int? ?? -1;
        final int? colour = index < 0 ? 0xffffff : tint(index);
        if (texture == null) continue;
        faces[side] = <String, dynamic>{
          ...face,
          'texture': texture,
          if (colour != null || !modded) 'color': colour ?? 0xffffff,
        };
      }
      yield (<String, dynamic>{'model': name}, <String, dynamic>{...element, 'faces': faces});
    }
  }

  /// What the code of the game draws, facing south.
  Iterable<_Element> _specialItem(ItemFace item) => item.name == 'shield'
      ? _shield(item.base)
      : _entityElements(item.name, const <String, String>{'facing': 'south'});

  static Iterable<_Element> _shield(String? base) sync* {
    const List<num> low = <num>[-6, -11, 1], high = <num>[6, 11, 2];
    final String sheet = base == null ? 'shield/shield_base_nopattern' : 'shield/shield_base';
    yield _sheetBox(sheet, low, high);
    yield _sheetBox(sheet, const <num>[-1, -3, -5], const <num>[1, 3, 1], u: 26);
    if (base != null) yield _sheetBox('shield/base', low, high, tint: dyeColors[base]!);
  }

  /// The faces of [elements] where [move] and the slot put them.
  List<_Surface> _inSlot(ItemFace item, Iterable<_Element> elements, ({_Move move, bool front}) slot, _Move move) {
    const _Point corner = _Point(8, 8, 8);
    _Point placed(_Point p) => slot.move(move(p + corner));
    final List<_Surface> result = <_Surface>[];
    for (final _Surface face in _assemble(item.name, const <String, String>{}, elements).planes) {
      final _Point a = placed(face.a), b = placed(face.b), c = placed(face.c);
      result.add(_Surface(
        _view(a), _view(b), _view(c), face.texture, face.tint, _itemLight((c - a).cross(b - a), slot.front), face.uv, face.turns, //
      ));
    }
    return result;
  }

  /// The point that a block picture draws where a slot has [p], four pixels to a unit.
  static _Point _view(_Point p) {
    final double y = (p.z + p.y) * 4 / 3, sum = p.z * 4 - y;
    return _Point(sum / 2 + p.x, y, sum / 2 - p.x);
  }

  /// The side of a block that has the light of a face with this normal.
  static int _itemLight(_Point normal, bool front) {
    if (normal.y.abs() >= math.max(normal.x.abs(), normal.z.abs())) return normal.y > 0 ? 0 : 1;
    if (front && normal.z >= normal.x.abs()) return 0;
    return normal.x <= 0 ? 4 : 2;
  }

  static Pixels _solid(List<_Surface> faces) {
    final List<_Surface> seen = faces.where((_Surface face) => face.det > .00001).toList()
      ..sort((_Surface a, _Surface b) => a.depth.compareTo(b.depth));
    double left = _solidItem.toDouble(), top = left, right = 0, bottom = 0;
    for (final _Surface face in seen) {
      for (final _Point p in <_Point>[face.a, face.b, face.c, face.b + face.c - face.a]) {
        left = math.min(left, p.u);
        right = math.max(right, p.u);
        top = math.min(top, p.v);
        bottom = math.max(bottom, p.v);
      }
    }
    // The game lets a few reach out of their slot.
    final _IconFrame? frame = left >= 1 && top >= 1 && right <= _solidItem - 1 && bottom <= _solidItem - 1
        ? null
        : (u: (left + right) / 2, v: (top + bottom) / 2, scale: math.min(1.0, _flatItem / math.max(right - left, bottom - top)));
    final Pixels picture = Pixels(_solidItem, _solidItem);
    final Float32List depths = Float32List(picture.rgba.length);
    for (final _Surface face in seen) {
      face.draw(picture, null, 1, depths, frame);
    }
    return picture;
  }
}
