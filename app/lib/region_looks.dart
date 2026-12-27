part of 'region.dart';

/// Everything a GPU view needs to know about a palette. Entries that look
/// identical share a number, so faces merge across block states such as leaf
/// distances.
class RegionLooks {
  final RegionOrbit scene;
  RegionVolume get area => scene.area;

  /// True for the color-coded cave volumes, which never sample a texture.
  bool get flat => area.diagnosticColors != null;

  static const int none = 0xffff;

  /// 16 x 16 RGBA faces, in texture array order.
  final List<Uint32List> tiles = <Uint32List>[];

  /// Four words per look: up/down, east/west and south/north layers, then
  /// the averaged color.
  final List<int> table = <int>[];

  /// Changes with every row, since all number lanes fill the same table.
  int revision = 0;

  /// Sixteen floats per sheet: origin xyz, meta | right xyz, texture x |
  /// down xyz, texture y | texture step per right (2), per down (2).
  final List<double> planes = <double>[];

  /// The texture array layer of still water, for submerged shapes.
  int fluidLayer = 0;

  /// Set by the last [read], together with the page's share of [CoverBlends].
  late final MeshTables mesh;
  late final CoverBlends blends;
  MeshColumns get columns => MeshColumns(area.width, area.height, area.chunks, area._runs, area._offsets,
      sparse: area._modelColumns);

  final List<int> _cover = <int>[];
  final List<bool> _holes = <bool>[];
  final Map<String, int> _tileIds = <String, int>{}, _shared = <String, int>{};
  final List<int> _planeSides = <int>[], _kinds = <int>[], _thin = <int>[], _looks = <int>[], _shapeStart = <int>[];
  final Uint8List? _only;
  bool _wetShapes = false;

  /// [only] leaves a single material, for the highlighted layer of a view.
  RegionLooks(this.scene, {String? only}) : _only = only == null ? null : scene.area._marks(only) ?? Uint8List(scene.area.palette.length) {
    _add(_bare, 0, 256);
  }

  static const List<int> _bare = <int>[none, none, none, none, none, none];

  /// Each palette entry decodes models and textures, so this returns false
  /// when [budget] milliseconds ran out and goes on with the next call.
  bool read({int? budget}) {
    final Stopwatch time = Stopwatch()..start();
    while (_kinds.length < area.palette.length) {
      _entry(_kinds.length);
      if (budget != null && time.elapsedMilliseconds >= budget && _kinds.length < area.palette.length) return false;
    }
    final int count = _kinds.length, next = table.length ~/ 4;
    // The extra entry is air, for cells the mesher empties itself.
    final Int32List shapeStart = Int32List(count + 2)..setAll(0, _shapeStart);
    shapeStart[count] = shapeStart[count + 1] = _planeSides.length;
    blends = CoverBlends(next, BlendLane.page);
    mesh = MeshTables(Uint8List(count + 1)..setAll(0, _kinds), Uint16List(count + 1)..setAll(0, _looks),
        Uint8List(count + 1)..setAll(0, _thin), shapeStart, Uint8List.fromList(_planeSides), next, _wetShapes);
    return true;
  }

  void _entry(int id) {
    _shapeStart.add(_planeSides.length);
    final bool skip = area._air[id] != 0 || _only != null && !_has(_only, id);
    // _color also fills in the coverage.
    final int color = skip ? 0 : scene.region._color(id) & 0xffffff;
    final int cover = scene.region._coverage[id];
    _thin.add(!skip && cover < 256 ? 1 : 0);
    if (skip) {
      _kinds.add(CellKind.air);
      _looks.add(0);
      return;
    }
    final VoxelShape? shape = flat ? null : scene._shapes[id];
    List<int> layers = _bare;
    int kind = CellKind.solid;
    if (shape == null) {
      if (!flat) {
        layers = <int>[for (int side = 0; side < 6; side++) _layer(scene._tile(id, side))];
        if (layers.any((int i) => _holes[i])) kind = CellKind.cutout;
      }
    } else if (shape.wet) {
      fluidLayer = _layer(scene._fluid);
      layers = List<int>.filled(6, fluidLayer);
      _wetShapes = true;
    } else {
      kind = CellKind.plant;
    }
    _kinds.add(kind);
    if (shape != null) _sheets(shape, id);
    _looks.add(_shared.putIfAbsent('$color/$cover/$layers', () => _add(layers, color, cover)));
  }

  int _add(List<int> layers, int color, int cover) {
    final int number = _cover.length;
    _row(number, layers[0] | layers[1] << 16, layers[2] | layers[3] << 16, layers[4] | layers[5] << 16, color, cover);
    return number;
  }

  void _row(int number, int a, int b, int c, int d, int cover) {
    if (number > 0xffff) throw const FormatException('Too many block looks');
    while (_cover.length <= number) {
      table.addAll(const <int>[0, 0, 0, 0]);
      _cover.add(256);
    }
    table.setAll(number * 4, <int>[a, b, c, d]);
    revision++;
    _cover[number] = cover;
  }

  /// Adds the pairs of [CoverBlends.take].
  void blend(Uint32List pairs) {
    for (int i = 0; i < pairs.length; i += 2) {
      final int over = pairs[i + 1] >>> 16, from = over * 4, cover = _cover[over];
      final int color = RegionRenderer._shade(table[from + 3], cover) +
          (RegionRenderer._shade(table[(pairs[i + 1] & 0xffff) * 4 + 3], 256 - cover) & 0xffffff);
      _row(pairs[i], table[from], table[from + 1], table[from + 2], color & 0xffffff, cover);
    }
  }

  /// The pixels of each tile as text. Volumes share their tiles, and the text takes most of a [read].
  static final Expando<String> _texts = Expando<String>();

  int _layer(Uint32List pixels) => _tileIds.putIfAbsent(
    _texts[pixels] ??= String.fromCharCodes(Uint16List.sublistView(pixels)), () {
      tiles.add(pixels);
      _holes.add(pixels.contains(0));
      return tiles.length - 1;
    });

  void _sheets(VoxelShape shape, int id) {
    final List<ShapePlane> faces = shape.hasPlanes ? shape.planes.toList() : _bundled(shape, id);
    final Set<int> paired = <int>{};
    for (int i = 0; i < faces.length; i++) {
      if (paired.contains(i)) continue;
      final ShapePlane face = faces[i];
      int back = 7;
      // Flowers and grass author both sides of a sheet. Draw it once and
      // mirror the image on the far side.
      for (int j = i + 1; j < faces.length; j++) {
        if (paired.contains(j) || !face.mirrors(faces[j])) continue;
        paired.add(j);
        back = faces[j].light;
        break;
      }
      final int layer = _layer(face.pixels);
      planes
        ..addAll(<double>[face.ox, face.oy, face.oz, (layer | face.light << 12 | back << 15).toDouble()])
        ..addAll(<double>[face.ux, face.uy, face.uz, face.s0])
        ..addAll(<double>[face.vx, face.vy, face.vz, face.t0])
        ..addAll(<double>[face.su, face.tu, face.sv, face.tv]);
      _planeSides.add(back == 7 ? face.flush : 6);
    }
  }

  /// The bundled shapes only list boxes and a crossed flag. They texture by
  /// position inside the block, as the ray caster does.
  List<ShapePlane> _bundled(VoxelShape shape, int id) {
    final List<ShapePlane> out = <ShapePlane>[];
    void sheet(List<double> o, List<double> u, List<double> v, int side, int light, int flush) {
      final double s = side == 2 || side == 3 ? o[2] : o[0], ds = side == 2 || side == 3 ? u[2] : u[0];
      final double t = side < 2 ? o[2] : -o[1], dt = side < 2 ? v[2] : -v[1];
      out.add(ShapePlane(o[0], o[1], o[2], u[0], u[1], u[2], v[0], v[1], v[2], light, flush, scene._tile(id, side))
        ..s0 = s ..t0 = t - t.floor() ..su = ds ..tu = 0 ..sv = 0 ..tv = dt);
    }

    if (shape.crossed) {
      for (final (List<double> o, List<double> u) in <(List<double>, List<double>)>[
        (<double>[0, 1, 0], <double>[1, 0, 1]), (<double>[1, 1, 1], <double>[-1, 0, -1]),
        (<double>[0, 1, 1], <double>[1, 0, -1]), (<double>[1, 1, 0], <double>[-1, 0, 1]),
      ]) {
        sheet(o, u, const <double>[0, -1, 0], 5, 4, 6);
      }
    }
    for (final VoxelBox b in shape.boxes) {
      final double w = b.x1 - b.x0, h = b.y1 - b.y0, d = b.z1 - b.z0;
      sheet(<double>[b.x0, b.y1, b.z0], <double>[w, 0, 0], <double>[0, 0, d], 0, 0, b.y1 == 1 ? 0 : 6);
      sheet(<double>[b.x0, b.y0, b.z1], <double>[w, 0, 0], <double>[0, 0, -d], 1, 1, b.y0 == 0 ? 1 : 6);
      sheet(<double>[b.x1, b.y1, b.z1], <double>[0, 0, -d], <double>[0, -h, 0], 2, 2, b.x1 == 1 ? 2 : 6);
      sheet(<double>[b.x0, b.y1, b.z0], <double>[0, 0, d], <double>[0, -h, 0], 3, 3, b.x0 == 0 ? 3 : 6);
      sheet(<double>[b.x0, b.y1, b.z1], <double>[w, 0, 0], <double>[0, -h, 0], 4, 4, b.z1 == 1 ? 4 : 6);
      sheet(<double>[b.x1, b.y1, b.z0], <double>[-w, 0, 0], <double>[0, -h, 0], 5, 5, b.z0 == 0 ? 5 : 6);
    }
    return out;
  }
}
