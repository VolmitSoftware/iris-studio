import 'dart:typed_data';

import 'package:iris_studio/block_cut.dart' show BlockFormat;
import 'package:iris_studio/noise.dart' show NoiseAtlas;
import 'package:iris_studio/region.dart' show RegionVolume, SliceBox;
import 'package:iris_studio/sketch_codec.dart';
import 'package:iris_studio/sketch_thread.dart';
import 'package:iris_studio/sketches.dart';

import 'app_data.dart' show WorkerScript;
import 'archive_streams.dart' as streams;
import 'block_streams.dart' deferred as blocks;
import 'worker_sketches.dart';

// Two workers have to copy the archive twice.
const int _large = 6 << 20;

/// [early] gets the documents of a large archive, which the result holds too,
/// while a second worker still inflates the objects.
Future<Map<String, Uint8List>> readArchive(
  Uint8List archive, [
  void Function(Map<String, Uint8List> documents)? early,
]) async {
  Future<Map<String, Uint8List>> read([bool? documents]) async => (await _run(
    'unzip',
    // The worker takes the buffer it is sent.
    () => Parcel.archive(Uint8List.fromList(archive), documents),
    () => streams.readArchive(archive, documents),
  )).toFiles();
  Future<Map<String, Uint8List>> first() async {
    final Map<String, Uint8List> files = await read(true);
    early?.call(files);
    return files;
  }

  if (archive.length < _large) return read();
  final List<Map<String, Uint8List>> parts = await Future.wait(
    <Future<Map<String, Uint8List>>>[first(), read(false)],
    eagerError: true,
  );
  return <String, Uint8List>{...parts.first, ...parts.last};
}

Future<Uint8List> writeArchive(Map<String, Uint8List> files) async =>
    (await _run(
          'zip',
          () => Parcel.files(files, <String, dynamic>{}),
          () async => Parcel(const <String, dynamic>{}, <TypedData>[
            await streams.writeArchive(files),
          ]),
        )).arrays.single
        as Uint8List;

Future<Uint8List> writeBlocks(RegionVolume area, SliceBox box, BlockFormat format) async {
  await blocks.loadLibrary();
  Parcel parcel() => blocks.blockParcel(area, box, format);
  return (await _run('blocks', parcel, () => blocks.runBlocks(parcel()))).arrays.single as Uint8List;
}

/// Archives are rare and large, so each has a worker that ends with the job.
/// The page repeats what a worker could not finish.
Future<Parcel> _run(
  String op,
  Parcel Function() parcel,
  Future<Parcel> Function() page,
) async {
  final SketchThread thread = SketchThread(workerPort(WorkerScript.worker), NoiseAtlas());
  try {
    return await thread
        .run<Parcel>(
          op,
          null,
          parcel,
          (Parcel result) => result,
          () => SketchJob<Parcel>(page(), () {}),
        )
        .result;
  } on SketchStopped {
    return page();
  } on StateError {
    return page();
  } finally {
    thread.stop();
  }
}
