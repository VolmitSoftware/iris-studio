/// Turns the features of a mod that build a body, such as boulders, geodes and templates, into objects of Iris.
library;

import 'atlas.dart' show Json;
import 'mod_build.dart';
import 'mod_content.dart';
import 'mod_jar.dart';
import 'mod_shape_bake.dart';
import 'mod_shape_parts.dart';
import 'mod_values.dart';
import 'pack.dart';

export 'mod_shape_parts.dart' show shapeTakes;

const String _unread = 'Its description cannot be read';

/// Builds [feature] out of objects. It changes nothing, and the same input gives the same bytes.
/// [share] is the chance that a feature around it picks it.
ModBuild modShape(ModFeature feature, ModLand land, {required Pack pack, required ModJar jar, double share = 1}) {
  try {
    final HeightLimits limits = HeightLimits.of(pack);
    final List<ShapePart> parts = partsOf(feature, land, limits, share: share);
    final ShapeBaker baker = ShapeBaker(feature, land, limits, jar);
    final String path = feature.key.replaceFirst(':', '/');
    final List<Json> entries = <Json>[];
    Refusal? first;
    for (final (int i, ShapePart part) in parts.indexed) {
      try {
        entries.addAll(baker.bake(part, parts.length == 1 ? path : '${path}_${String.fromCharCode(97 + i % 26)}${i < 26 ? '' : i ~/ 26}'));
      } on Refusal catch (refusal) {
        first ??= refusal;
      }
    }
    if (entries.isEmpty) return ModBuild(refusal: first!.reason);
    return ModBuild(files: baker.files, entries: entries, list: 'objects', notes: baker.notes.toList()..sort());
  } on Refusal catch (refusal) {
    return ModBuild(refusal: refusal.reason);
  } catch (_) {
    // The files of a mod can hold anything.
    return const ModBuild(refusal: _unread);
  }
}

/// Why [modShape] would refuse [feature], as far as its description tells. Builds nothing.
String? shapeRefusal(ModFeature feature, ModLand land) {
  try {
    partsOf(feature, land, const HeightLimits(-64, 384, 63));
    return null;
  } on Refusal catch (refusal) {
    return refusal.reason;
  } catch (_) {
    return _unread;
  }
}
