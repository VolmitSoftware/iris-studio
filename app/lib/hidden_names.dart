import 'dart:math' as math;
import 'dart:typed_data';

import 'atlas.dart' show Json;
import 'object_doors.dart';
import 'pack.dart';
import 'resources.dart';
import 'turn.dart';

// Iris takes the objects in this folder for trees, so they stay in it.
const String _trees = 'objects/trees/';

/// [pack] with a random name for every object, in its doors and in every setting too. It has
/// the files of [index], or some of them. Works in turns short enough for the UI.
Future<Pack> hideObjectNames(ResourceIndex index, Pack pack, {math.Random? random}) async {
  final math.Random source = random ?? math.Random.secure();
  final Map<String, String> moves = <String, String>{};
  final Map<String, List<Link>> links = <String, List<Link>>{};
  for (final String path in index.byType['objects'] ?? const <String>[]) {
    if (!pack.files.containsKey(path)) continue;
    final String name = <String>[
      for (int i = 0; i < 16; i++) source.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ].join();
    final String hidden = '${path.startsWith(_trees) ? _trees : 'objects/'}$name.iob';
    moves[path] = hidden;
    if (partnerOf(path) case final String doors when pack.files.containsKey(doors)) moves[doors] = partnerOf(hidden)!;
    for (final Link link in index.usedBy[path] ?? const <Link>[]) {
      if (pack.files.containsKey(link.from)) (links[link.from] ??= <Link>[]).add(link);
    }
  }
  final Map<String, Uint8List?> changes = <String, Uint8List?>{};
  final Stopwatch turn = Stopwatch()..start();
  for (final MapEntry<String, List<Link>>(key: String file, value: List<Link> named) in links.entries) {
    final Json document = pack.read(file);
    for (final Link link in named) {
      link.retarget(document, moves[link.to]!);
    }
    changes[file] = encodeDocument(document);
    if (turn.elapsedMilliseconds < 8) continue;
    await nextTurn();
    turn.reset();
  }
  moves.forEach((String path, String hidden) {
    changes[path] = null;
    changes[hidden] = pack.files[path];
  });
  return pack.edit(changes);
}
