import 'dart:typed_data';

import 'region_mesh.dart';
import 'sketch_codec.dart';
import 'sketch_thread.dart' show SketchPost;

typedef MeshSection = ({int x, int z, MeshPart part, SectionMesh mesh, Uint32List blends});

/// A volume as plain numbers, so the worker needs no atlas or region code. The
/// page keeps its arrays and sends copies away.
Parcel meshRequest(MeshColumns area, MeshTables t, {required bool half}) {
  final Uint32List? chunks = area.chunkColumns;
  final Map<int, int>? sparse = area.sparse;
  return Parcel(
    <String, dynamic>{
      'width': area.width, 'height': area.height, 'chunks': area.chunks, 'half': half,
      'count': t.count, 'wet': t.wetShapes, 'grouped': chunks != null, 'sparse': sparse != null,
    },
    <TypedData>[
      Uint32List.fromList(area.runs), Uint32List.fromList(area.offsets),
      Uint8List.fromList(t.kinds), Uint16List.fromList(t.looks), Uint8List.fromList(t.thin),
      Int32List.fromList(t.shapeStart), Uint8List.fromList(t.planeSides),
      if (chunks != null) Uint32List.fromList(chunks),
      if (sparse != null)
        Int32List.fromList(<int>[for (final MapEntry<int, int> e in sparse.entries) ...<int>[e.key, e.value]]),
    ],
  );
}

MeshSection readSection(Parcel p) => (
  x: p.meta['x'], z: p.meta['z'], part: MeshPart.values[p.meta['part']],
  mesh: SectionMesh(p.arrays[0] as Uint32List, p.arrays[1] as Int32List), blends: p.arrays[2] as Uint32List,
);

/// The worker's end: every lit section, then the dark ones.
void serveMesh(Parcel p, SketchPost send) {
  final List<TypedData> a = p.arrays;
  final Int32List? pairs = p.meta['sparse'] == true ? a.last as Int32List : null;
  final MeshColumns area = MeshColumns(
    p.meta['width'], p.meta['height'], p.meta['chunks'], a[0] as Uint32List, a[1] as Uint32List,
    chunkColumns: p.meta['grouped'] == true ? a[7] as Uint32List : null,
    sparse: pairs == null ? null : <int, int>{for (int i = 0; i < pairs.length; i += 2) pairs[i]: pairs[i + 1]},
  );
  final MeshTables tables = MeshTables(a[2] as Uint8List, a[3] as Uint16List, a[4] as Uint8List,
      a[5] as Int32List, a[6] as Uint8List, p.meta['count'], p.meta['wet']);
  final bool half = p.meta['half'];
  final CoverBlends blends = CoverBlends(tables.count, half ? BlendLane.half : BlendLane.whole);
  final RegionMesher whole = RegionMesher(area, tables, blends);
  final RegionMesher mesher = half ? whole.halved() : whole;
  for (final MeshPart part in MeshPart.values) {
    for (int x = 0; x < mesher.across; x++) {
      for (int z = 0; z < mesher.across; z++) {
        final SectionMesh mesh = mesher.build(x, z, part);
        send('section', 0, Parcel(<String, dynamic>{'x': x, 'z': z, 'part': part.index},
            <TypedData>[mesh.quads, mesh.ranges, blends.take()]));
      }
    }
    send('part', 0, Parcel(<String, dynamic>{'part': part.index}));
  }
}
