import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:iris_studio/bundle_io.dart';
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/landscapes.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/preview.dart';
import 'package:iris_studio/revisions.dart';
import 'package:iris_studio/samples.dart';

import 'bundle.dart';

/// Pack the chunk samples made by desktop/check_foundations.dart --samples.
void main() {
  const path = '../build/foundations';
  final catalog = LandscapeCatalog(
    repositoryBundle('..', 'landscapes'),
  );
  for (final type in Foundation.values) {
    final key = type.name;
    final draft = Creation(type, catalog: catalog)
      ..key = key
      ..name = type.title;
    final source = Pack.unzip(File('$path/$key.zip').readAsBytesSync());
    if (RevisionJournal().changed(source, draft.build()).isNotEmpty) {
      throw StateError('Regenerate the $key samples first.');
    }
    final Map<String, Uint8List> files = <String, Uint8List>{
      'source': utf8.encode(TerrainSamples.fingerprint(source)),
    };
    // Highlight representative locations instead of a clipped tree canopy or open ocean.
    final featured = switch (type) {
      Foundation.overworld => (12, -10),
      Foundation.standard => (0, 0),
      Foundation.desert => (0, 0),
      Foundation.volcanic => (0, 64),
      Foundation.islands => (0, 0),
      Foundation.continental => (0, 0),
      Foundation.tropical => (0, 64),
      Foundation.fantasy => (72, 9),
      _ => null,
    };
    final scenes = <({Chunk chunk, double score})>[];
    for (var i = 0; i < (type.habitats.isEmpty ? 2 : 9); i++) {
      final raw = File('$path/samples/$key/$i.bin').readAsBytesSync();
      final chunk = Chunk.read(raw);
      final cut = type.roof ? draft.sea + 49 : null;
      final heights = List.generate(256, (c) => chunk.surface(c, cut));
      final cover = <String, int>{};
      for (final (column, y) in heights.indexed) {
        final material = chunk.block(column, y).split('[').first;
        cover[material] = (cover[material] ?? 0) + 1;
      }
      final relief = heights.reduce(math.max) - heights.reduce(math.min);
      final score =
          cover.values.fold<double>(0, (n, v) => n + math.sqrt(v)) +
          math.min(20, relief) +
          (type == Foundation.skylands && i == 0 ||
                  featured == (chunk.x, chunk.z)
              ? 1000
              : 0);
      scenes.add((chunk: chunk, score: score));
    }
    scenes.sort((a, b) => b.score.compareTo(a.score));
    for (final (i, scene) in scenes.indexed) {
      final chunk = scene.chunk;
      final end =
          chunk.start +
          chunk.height * 256 * (chunk.palette.length > 256 ? 2 : 1);
      files['$i.bin'] = chunk.data.buffer.asUint8List(chunk.data.offsetInBytes, end);
    }
    saveBundle('samples/$key', files);
  }
}
