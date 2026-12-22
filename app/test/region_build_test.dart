import 'dart:async';
import 'dart:typed_data';

import 'package:iris_studio/mesh_server.dart';
import 'package:iris_studio/region.dart';
import 'package:iris_studio/region_build.dart';
import 'package:iris_studio/region_mesh.dart';
import 'package:iris_studio/sketch_codec.dart';
import 'package:iris_studio/sketch_thread.dart';
import 'package:test/test.dart';

import 'render_scene.dart';

/// A worker on this thread. It can stop after some messages, or never answer.
class _Worker implements SketchPort {
  final SketchPost _receive;
  final void Function() _broken;
  final int? dies, falls;
  int sent = 0;
  bool closed = false;
  _Worker(this._receive, this._broken, {this.dies, this.falls});

  @override
  void post(String op, int id, Parcel parcel) => scheduleMicrotask(() => serveMesh(parcel, (String op, int id, Parcel answer) {
    if (closed) return;
    if (sent == dies) {
      closed = true;
      return _broken();
    }
    if (falls != null && sent >= falls!) return;
    sent++;
    _receive(op, id, answer);
  }));

  @override
  void close() => closed = true;
}

class _Log {
  final List<MeshSection> sections = <MeshSection>[];
  final List<MeshPart> parts = <MeshPart>[];
  final Completer<void> end = Completer<void>();
  int failures = 0;
}

void main() {
  final RegionOrbit scene = RegionOrbit(sceneVolume().renderer(sceneAtlas()));
  final RegionLooks looks = RegionLooks(scene)..read();

  (RegionBuild, _Log) start(OpenPort open, {bool half = false, Future<Parcel>? request, Duration beat = const Duration(milliseconds: 20)}) {
    final _Log log = _Log();
    void end() {
      if (!log.end.isCompleted) log.end.complete();
    }

    final RegionBuild build = RegionBuild(open, request ?? Future<Parcel>.value(meshRequest(looks.columns, looks.mesh, half: half)), beat: beat,
        section: log.sections.add,
        finished: (MeshPart part) {
          log.parts.add(part);
          if (part == MeshPart.dark) end();
        },
        failed: () {
          log.failures++;
          end();
        });
    return (build, log);
  }

  test('every section arrives as the mesher builds it, lit ones first', () async {
    late _Worker worker;
    final (_, _Log log) = start((SketchPost receive, void Function() broken) async => worker = _Worker(receive, broken));
    await log.end.future;
    expect(log.failures, 0);
    expect(log.parts, MeshPart.values);
    expect(log.sections.map((MeshSection s) => s.part.index), <int>[0, 0, 0, 0, 1, 1, 1, 1]);
    final RegionMesher mesher = RegionMesher(looks.columns, looks.mesh, CoverBlends(looks.mesh.count, BlendLane.whole));
    for (final MeshSection s in log.sections) {
      final SectionMesh own = mesher.build(s.x, s.z, s.part);
      expect(s.mesh.quads, own.quads);
      expect(s.mesh.ranges, own.ranges);
      expect(s.blends, mesher.blends.take());
    }
    expect(worker.closed, isTrue);
    expect(looks.columns.runs, isNotEmpty);
  });

  test('the half mesh is its own request', () async {
    final (_, _Log log) = start((SketchPost receive, void Function() broken) async => _Worker(receive, broken), half: true);
    await log.end.future;
    expect(log.sections, hasLength(2));
    final SectionMesh own = RegionMesher(looks.columns, looks.mesh, CoverBlends(looks.mesh.count, BlendLane.half)).halved().build(0, 0, MeshPart.lit);
    expect(log.sections.first.mesh.quads, own.quads);
  });

  test('a worker that dies between two parts reports one failure', () async {
    final (_, _Log log) = start((SketchPost receive, void Function() broken) async => _Worker(receive, broken, dies: 6));
    await log.end.future;
    expect(log.parts, <MeshPart>[MeshPart.lit]);
    expect(log.failures, 1);
  });

  test('a worker that falls silent is given up', () async {
    late _Worker worker;
    final (_, _Log log) = start((SketchPost receive, void Function() broken) async => worker = _Worker(receive, broken, falls: 2));
    await log.end.future;
    expect(log.failures, 1);
    expect(worker.closed, isTrue);
  });

  test('the worker starts before the volume is described', () async {
    final Completer<void> opened = Completer<void>();
    final Completer<Parcel> request = Completer<Parcel>();
    final (_, _Log log) = start((SketchPost receive, void Function() broken) async {
      opened.complete();
      return _Worker(receive, broken);
    }, request: request.future);
    await opened.future;
    await Future<void>.delayed(const Duration(milliseconds: 80));
    expect(log.failures, 0);
    request.complete(meshRequest(looks.columns, looks.mesh, half: false));
    await log.end.future;
    expect(log.parts, MeshPart.values);
  });

  test('a host without workers fails at once', () async {
    final (_, _Log log) = start((SketchPost receive, void Function() broken) async => null);
    await log.end.future;
    expect(log.failures, 1);
  });

  test('a closed view hears nothing more', () async {
    late _Worker worker;
    final Completer<void> opened = Completer<void>();
    final (RegionBuild build, _Log log) = start((SketchPost receive, void Function() broken) async {
      worker = _Worker(receive, broken);
      opened.complete();
      return worker;
    });
    await opened.future;
    build.stop();
    await Future<void>.delayed(const Duration(milliseconds: 80));
    expect(log.sections, isEmpty);
    expect(log.failures, 0);
    expect(worker.closed, isTrue);
  });

  test('objects keep their sparse columns', () async {
    final RegionLooks object = RegionLooks(RegionOrbit(RegionVolume.model(sceneModel()).renderer(sceneAtlas())))..read();
    final Completer<void> end = Completer<void>();
    final List<Uint32List> quads = <Uint32List>[];
    RegionBuild((SketchPost receive, void Function() broken) async => _Worker(receive, broken),
        Future<Parcel>.value(meshRequest(object.columns, object.mesh, half: false)),
        section: (MeshSection s) => quads.add(s.mesh.quads),
        finished: (MeshPart part) {
          if (part == MeshPart.dark) end.complete();
        },
        failed: () => fail('No mesh'));
    await end.future;
    final RegionMesher mesher = RegionMesher(object.columns, object.mesh, CoverBlends(object.mesh.count, BlendLane.whole));
    expect(quads.first, mesher.build(0, 0, MeshPart.lit).quads);
  });
}
