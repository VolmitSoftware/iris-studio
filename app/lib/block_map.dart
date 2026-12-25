import 'atlas.dart' show Json;
import 'image_map.dart';
import 'pack.dart';

/// The blocks that an image map of a dimension lays on the ground.
class BlockMap {
  final ImageField _map;
  final MaskLayers _masks;
  BlockMap._(this._map, this._masks);

  /// Null for a dimension without a readable one.
  static BlockMap? of(Pack pack, Json dimension) {
    if (dimension['imageMaps'] is! List<dynamic>) return null;
    final MapBindings bindings = MapBindings(dimension);
    final Json? binding = bindings.items.where((Json item) => item['application'] == 'SURFACE_BLOCK').firstOrNull;
    if (binding == null) return null;
    try {
      final ImageField map = ImageField.load(pack, '${binding['map']}');
      return map.categorical ? BlockMap._(map, MaskLayers(pack, bindings, binding)) : null;
    } on FormatException {
      return null;
    }
  }

  String? at(double x, double z) {
    if (_masks.weight(x, z) < .5) return null;
    final String? target = _map.target(x, z);
    return target == null || target.isEmpty || target == ImageField.ambiguous ? null : target;
  }
}
