import 'atlas.dart' show Json;
import 'image_map.dart';
import 'iris_values.dart' show IrisImageMap;
import 'pack.dart';

typedef _Bound = ({ImageField map, MaskLayers masks});

/// What the image maps of a dimension decide about its land.
class BoundMaps {
  final _Bound? _height, _region, _biome, _block;
  BoundMaps._(this._height, this._region, this._biome, this._block);

  /// Null for a dimension without a readable map that shapes land.
  static BoundMaps? of(Pack pack, Json dimension) {
    if (dimension['imageMaps'] case final List<dynamic> list when list.isNotEmpty) {
      final MapBindings bindings = MapBindings(dimension);
      _Bound? bound(String application, bool Function(ImageField map) fits) {
        final Json? binding = bindings.items.where((Json item) => item['application'] == application).firstOrNull;
        if (binding == null) return null;
        try {
          final ImageField map = ImageField.load(pack, '${binding['map']}');
          return fits(map) ? (map: map, masks: MaskLayers(pack, bindings, binding)) : null;
        } on FormatException {
          return null;
        }
      }

      final BoundMaps maps = BoundMaps._(
        bound('TERRAIN_HEIGHT', (ImageField map) => map.heights),
        bound('REGION', (ImageField map) => map.categorical),
        bound('BIOME', (ImageField map) => map.categorical),
        bound('SURFACE_BLOCK', (ImageField map) => map.categorical),
      );
      if (maps._height != null || maps._region != null || maps._biome != null || maps._block != null) return maps;
    }
    return null;
  }

  static String? _target(_Bound? bound, double x, double z) {
    if (bound == null || bound.masks.weight(x, z) < .5) return null;
    final String? target = bound.map.target(x, z);
    return target == null || target.isEmpty || target == ImageField.ambiguous ? null : target;
  }

  static String _key(String target) => target.startsWith('iris:') ? target.substring(5) : target;

  static Iterable<String> _keys(_Bound? bound) => <String>{
        if (bound != null)
          for (final String target in <String>[...bound.map.legend.values, '${bound.map.doc['fallbackTarget'] ?? IrisImageMap.fallbackTarget}'])
            if (target.isNotEmpty) _key(target),
      };

  /// Every region and every biome that the maps can place.
  late final Iterable<String> regions = _keys(_region), biomes = _keys(_biome);

  bool get shapesGround => _height != null;
  bool get paintsBlocks => _block != null;

  /// The height of the ground in the world where the land alone would have [natural].
  double height(double x, double z, double natural) {
    if (_height case final _Bound bound?) return natural + (bound.map.height(x, z) - natural) * bound.masks.weight(x, z);
    return natural;
  }

  String? region(double x, double z) => switch (_target(_region, x, z)) { final String target => _key(target), null => null };
  String? biome(double x, double z) => switch (_target(_biome, x, z)) { final String target => _key(target), null => null };
  String? block(double x, double z) => _target(_block, x, z);
}
