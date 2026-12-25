import 'dart:math' as math;
import 'dart:typed_data';

import 'package:iris_studio/pixels.dart';
import 'package:iris_studio/region.dart';
import 'package:iris_studio/region_mesh.dart';
import 'package:iris_studio/sight.dart';

/// Draws a mesh with its look tables the way the shaders do, so the data can be
/// compared with the software camera where no GPU exists.
class MeshCanvas {
  final RegionLooks looks;
  final RegionMesher mesher;
  final int width, height;
  late final Pixels frame = Pixels(width, height);
  late final Float64List _depth = Float64List(width * height)..fillRange(0, width * height, 2);
  late Float32List _view;
  late Point? _eye;
  late SliceBox _box;
  bool _textured = false;

  /// Where the water in front of the last texel starts.
  List<double>? _surface;
  MeshCanvas(this.looks, this.width, this.height)
    : mesher = RegionMesher(looks.columns, looks.mesh, looks.blends);

  static const List<int> _light = <int>[255, 130, 170, 215, 198, 182];

  Pixels draw(RegionOrbit scene, RegionCrop crop) {
    final OrbitLens lens = scene.lens();
    final double scale = crop.scale.toDouble();
    _box = lens.box;
    final OrbitView view = lens.view(scale, -crop.left * scale, -crop.top * scale, width, height);
    _view = view.matrix;
    _eye = view.eye;
    _textured = lens.unit * scale >= 3 && !looks.flat;
    for (int x = 0; x < mesher.across; x++) {
      for (int z = 0; z < mesher.across; z++) {
        for (final MeshPart part in MeshPart.values) {
          final SectionMesh mesh = mesher.build(x, z, part);
          looks.blend(mesher.blends.take());
          for (int side = 0; side < 6; side++) {
            final int low = side < 2 ? 0 : (side < 4 ? x : z) * RegionMesher.size;
            if (!lens.faces(side, low, low + (side < 2 ? looks.area.height : RegionMesher.size))) continue;
            final int from = SectionMesh.range(side, _textured ? FaceBucket.opaque : FaceBucket.plantCube);
            final int to = SectionMesh.range(side, _textured ? FaceBucket.inner : FaceBucket.cutout) + 1;
            for (int i = mesh.ranges[from]; i < mesh.ranges[to]; i++) {
              _face(mesh.quads[i * 2], mesh.quads[i * 2 + 1], x * RegionMesher.size, z * RegionMesher.size);
            }
          }
          if (!_textured) continue;
          for (int i = mesh.ranges[SectionMesh.shapes]; i < mesh.length; i++) {
            final bool wet = i >= mesh.ranges[SectionMesh.wetShapes] && i < mesh.ranges[SectionMesh.buried] ||
                i >= mesh.ranges[SectionMesh.wetBuried];
            _sheet(mesh.quads[i * 2], mesh.quads[i * 2 + 1], x * RegionMesher.size, z * RegionMesher.size, lens, wet);
          }
        }
      }
    }
    for (int side = 0; side < 6; side++) {
      final int at = <int>[_box.y.$2 + 1, _box.y.$1, _box.x.$2 + 1, _box.x.$1, _box.z.$2 + 1, _box.z.$1][side];
      if (lens.faces(side, at, at)) _cut(side);
    }
    return frame;
  }

  void _face(int first, int second, int x0, int z0) {
    final List<int> cell = <int>[(first & 63) + x0, first >>> 12, ((first >>> 6) & 63) + z0];
    final int side = second >>> 27, axis = side < 2 ? 1 : side < 4 ? 0 : 2;
    final List<int> min = <int>[_box.x.$1, _box.y.$1, _box.z.$1], max = <int>[_box.x.$2, _box.y.$2, _box.z.$2];
    if (cell[axis] < min[axis] || cell[axis] > max[axis]) return;
    final int wide = ((second >>> 16) & 31) + 1, tall = ((second >>> 21) & 63) + 1;
    final List<int> size = side < 2 ? <int>[tall, 1, wide] : side < 4 ? <int>[1, tall, wide] : <int>[wide, tall, 1];
    final List<double> lo = <double>[for (int i = 0; i < 3; i++) math.max(cell[i], min[i]).toDouble()];
    final List<double> hi = <double>[for (int i = 0; i < 3; i++) math.min(cell[i] + size[i], max[i] + 1).toDouble()];
    if (<int>[0, 1, 2].any((int i) => hi[i] <= lo[i])) return;
    final double edge = side.isEven ? hi[axis] : lo[axis];
    lo[axis] = hi[axis] = edge;
    final List<double> right = <double>[0, 0, 0], down = <double>[0, 0, 0];
    final int a = side < 2 || side > 3 ? 0 : 2, b = side < 2 ? 2 : 1;
    right[a] = hi[a] - lo[a];
    down[b] = hi[b] - lo[b];
    _quad(lo, right, down, (List<double> at) => _look(second & 0xffff, side, at));
  }

  void _cut(int side) {
    final CutImage? image = mesher.cut(side, switch (side) {
      0 => _box.y.$2, 1 => _box.y.$1, 2 => _box.x.$2, 3 => _box.x.$1, 4 => _box.z.$2, _ => _box.z.$1,
    });
    if (image == null) return;
    looks.blend(looks.blends.take());
    final List<double> lo = <double>[_box.x.$1 + 0.0, _box.y.$1 + 0.0, _box.z.$1 + 0.0];
    final List<double> hi = <double>[_box.x.$2 + 1.0, _box.y.$2 + 1.0, _box.z.$2 + 1.0];
    final int axis = side < 2 ? 1 : side < 4 ? 0 : 2;
    lo[axis] = side.isEven ? hi[axis] : lo[axis];
    final int a = side < 2 || side > 3 ? 0 : 2, b = side < 2 ? 2 : 1;
    final List<double> right = <double>[0, 0, 0], down = <double>[0, 0, 0];
    right[a] = hi[a] - lo[a];
    down[b] = hi[b] - lo[b];
    _quad(lo, right, down, (List<double> at) {
      final int across = at[a].floor().clamp(0, image.width - 1), row = at[b].floor().clamp(0, image.height - 1);
      return _look(image.looks[row * image.width + across], side, at);
    });
  }

  int _look(int look, int side, List<double> at) {
    if (look == 0) return 0;
    final int cx = at[0].floor() - (side == 2 ? 1 : 0), cz = at[2].floor() - (side == 4 ? 1 : 0);
    if (!_textured) return _shade(looks.table[look * 4 + 3], side, cx, cz);
    final int pair = looks.table[look * 4 + side ~/ 2];
    final int layer = side.isEven ? pair & 0xffff : pair >>> 16;
    if (layer == RegionLooks.none) return 0;
    final double u = side == 2 || side == 3 ? at[2] : at[0], v = side < 2 ? at[2] : -at[1];
    return _shade(_texel(layer, u, v), side, cx, cz);
  }

  int _texel(int layer, double u, double v) =>
      looks.tiles[layer][((v * 16).floor() & 15) * 16 + ((u * 16).floor() & 15)];

  int _shade(int texel, int side, int x, int z) {
    if (_textured && texel == 0) return 0;
    final int light = looks.flat ? _light[side] : _light[side] - ((x * 13 ^ z * 37) & 7);
    int channel(int shift) => (((texel >> shift) & 255) * light >> 8) << shift;
    return 0xff000000 | channel(0) | channel(8) | channel(16);
  }

  void _sheet(int first, int plane, int x0, int z0, OrbitLens lens, bool wet) {
    final List<int> cell = <int>[(first & 63) + x0, first >>> 12, ((first >>> 6) & 63) + z0];
    if (!_box.x.contains(cell[0]) || !_box.y.contains(cell[1]) || !_box.z.contains(cell[2])) return;
    final List<double> p = looks.planes.sublist(plane * 16, plane * 16 + 16);
    final int meta = p[3].toInt(), front = (meta >> 12) & 7, back = (meta >> 15) & 7;
    final List<double> right = <double>[p[4], p[5], p[6]], down = <double>[p[8], p[9], p[10]];
    final double nx = down[1] * right[2] - down[2] * right[1];
    final double ny = down[2] * right[0] - down[0] * right[2];
    final double nz = down[0] * right[1] - down[1] * right[0];
    final (double tx, double ty, double tz) = switch (_eye) {
      null => (lens.sx * lens.up, lens.tilt, lens.sz * lens.up),
      final Point eye => (eye.x - cell[0] - p[0], eye.y - cell[1] - p[1], eye.z - cell[2] - p[2]),
    };
    final bool facing = nx * tx + ny * ty + nz * tz > 0;
    if (!facing && back == 7) return;
    _quad(<double>[p[0] + cell[0], p[1] + cell[1], p[2] + cell[2]], right, down, (List<double> at) {
      final double u = facing ? at[3] : 1 - at[3], v = at[4];
      int texel = _texel(meta & 0xfff, p[7] + p[12] * u + p[14] * v, p[11] + p[13] * u + p[15] * v);
      if (texel == 0) return 0;
      if (wet) {
        final Point? eye = _eye;
        final List<double> ray = eye == null
            ? <double>[-tx, -ty, -tz]
            : <double>[at[0] - eye.x, at[1] - eye.y, at[2] - eye.z];
        final double long = math.sqrt(ray[0] * ray[0] + ray[1] * ray[1] + ray[2] * ray[2]);
        texel = _sunk(texel, at, cell, <double>[for (final double way in ray) way / long]);
      }
      // A part over a neighboring column takes the shade of that column.
      int column(int axis) => at[axis] < cell[axis] - 1e-4 || at[axis] > cell[axis] + 1.0001 ? at[axis].floor() : cell[axis];
      return _shade(texel, facing ? front : back, column(0), column(2));
    });
  }

  /// Water between the entry of the cell and the sheet tints the texel.
  int _sunk(int texel, List<double> at, List<int> cell, List<double> ray) {
    double depth = 9;
    int axis = 0;
    for (int i = 0; i < 3; i++) {
      if (ray[i].abs() < 1e-6) continue;
      final double t = (at[i] - cell[i] - (ray[i] < 0 ? 1 : 0)) / ray[i];
      if (t < depth) (depth, axis) = (t, i);
    }
    _surface = <double>[for (int i = 0; i < 3; i++) at[i] - ray[i] * depth];
    if (depth <= 1e-4) return texel;
    final List<double> entry = <double>[for (int i = 0; i < 3; i++) _surface![i] - cell[i]];
    final int fluid = _texel(looks.fluidLayer, axis == 0 ? entry[2] : entry[0], axis == 1 ? entry[2] : -entry[1]);
    final int alpha = ((fluid >>> 24) * math.min(1, depth)).round();
    int mix(int shift) =>
        (((fluid >> shift) & 255) * alpha + ((texel >> shift) & 255) * (255 - alpha)) ~/ 255 << shift;
    return 0xff000000 | mix(0) | mix(8) | mix(16);
  }

  /// [color] gets the block position, then the place on the face.
  void _quad(List<double> origin, List<double> right, List<double> down, int Function(List<double>) color) {
    // Pixels and depth, times the last of the four.
    List<double> project(List<double> at, double one) {
      double row(int r) => _view[r] * at[0] + _view[r + 4] * at[1] + _view[r + 8] * at[2] + _view[r + 12] * one;
      final double w = row(3);
      return <double>[(row(0) + w) * width / 2, (w - row(1)) * height / 2, row(2), w];
    }

    final List<double> o = project(origin, 1), r = project(right, 0), d = project(down, 0);
    double x0 = double.infinity, x1 = -x0, y0 = x0, y1 = -x0;
    for (final (int a, int b) in const <(int, int)>[(0, 0), (0, 1), (1, 0), (1, 1)]) {
      final double w = o[3] + a * r[3] + b * d[3];
      final double x = (o[0] + a * r[0] + b * d[0]) / w, y = (o[1] + a * r[1] + b * d[1]) / w;
      (x0, x1) = (math.min(x0, x), math.max(x1, x));
      (y0, y1) = (math.min(y0, y), math.max(y1, y));
    }
    for (int y = math.max(0, y0.floor()); y < math.min(height, y1.ceil()); y++) {
      for (int x = math.max(0, x0.floor()); x < math.min(width, x1.ceil()); x++) {
        final double ax = r[0] - (x + .5) * r[3], ay = r[1] - (y + .5) * r[3];
        final double bx = d[0] - (x + .5) * d[3], by = d[1] - (y + .5) * d[3];
        final double det = ax * by - ay * bx;
        if (det.abs() < 1e-9) continue;
        final double px = (x + .5) * o[3] - o[0], py = (y + .5) * o[3] - o[1];
        final double u = (px * by - py * bx) / det, v = (py * ax - px * ay) / det;
        if (u < 0 || u >= 1 || v < 0 || v >= 1) continue;
        double depth = (o[2] + u * r[2] + v * d[2]) / (o[3] + u * r[3] + v * d[3]);
        final int i = y * width + x;
        _surface = null;
        final int pixel = color(<double>[
          for (int k = 0; k < 3; k++) origin[k] + right[k] * u + down[k] * v, u, v,
        ]);
        if (pixel == 0) continue;
        if (_surface case final List<double> at?) {
          final List<double> entry = project(at, 1);
          depth = entry[2] / entry[3] - 4e-6;
        }
        if (depth > _depth[i] + 1e-7) continue;
        _depth[i] = depth;
        frame.rgba[i] = pixel;
      }
    }
  }
}

/// The share of drawn pixels that are equal in both frames.
double agreement(Pixels a, Pixels b) {
  int drawn = 0, same = 0;
  for (int i = 0; i < a.rgba.length; i++) {
    if (a.rgba[i] == 0 && b.rgba[i] == 0) continue;
    drawn++;
    if (a.rgba[i] == b.rgba[i]) same++;
  }
  return drawn == 0 ? 0 : same / drawn;
}
