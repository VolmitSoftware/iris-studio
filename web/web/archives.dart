import 'dart:typed_data';

import 'package:iris_studio/noise.dart' show NoiseAtlas;
import 'package:iris_studio/sketch_codec.dart';
import 'package:iris_studio/sketch_thread.dart';
import 'package:iris_studio/sketches.dart';

import 'app_data.dart' show WorkerScript;
import 'archive_streams.dart' as streams;
import 'worker_sketches.dart';

Future<Map<String, Uint8List>> readArchive(Uint8List archive) async =>
    (await _run(
      'unzip',
      // The worker takes the buffer it is sent.
      () => Parcel(<String, dynamic>{}, <TypedData>[Uint8List.fromList(archive)]),
      () => streams.readArchive(archive),
    )).toFiles();

Future<Uint8List> writeArchive(Map<String, Uint8List> files) async =>
    (await _run(
          'zip',
          () => Parcel.files(files, <String, dynamic>{}),
          () async => Parcel(const <String, dynamic>{}, <TypedData>[
            await streams.writeArchive(files),
          ]),
        )).arrays.single
        as Uint8List;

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
