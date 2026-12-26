/// The land of a running server: its dimensions as the game holds them, with everything that mods add in their code.
library;

import 'dart:typed_data';

import 'atlas.dart' show Json;
import 'land_files.dart';
import 'mod_climate.dart';
import 'mod_climate_share.dart' as share;
import 'mod_json.dart';
import 'pack_files.dart' show checkPath;
import 'vanilla_land.dart';
import 'zip.dart';

/// Something of a dimension that the server cannot write into a file.
class LandLoss {
  /// The entry it belongs to, such as `worldgen/noise_settings/minecraft:overworld`.
  final String part;

  /// The class, and the mod it is from where that is known.
  final String type, mod;

  /// Whether Iris refuses the land without this part.
  final bool ground;
  const LandLoss(this.part, this.type, this.mod, {required this.ground});

  factory LandLoss.read(Object? loss) => switch (loss) {
    {'part': final String part, 'class': final String type, 'mod': final String mod, 'ground': final bool ground} =>
      LandLoss(part, type, mod, ground: ground),
    _ => throw CapturedLand._damaged,
  };

  static final RegExp _rules = RegExp('^worldgen/(?:noise_settings|material_rule|material_condition)(?:/|\$)');

  /// Whether the blocks of the ground can miss something by it.
  bool get ofRules => _rules.hasMatch(part);

  /// The mod that keeps it in its code, or the class when nobody claims it.
  String get owner => mod.isEmpty ? type.split('.').last : mod;
}

typedef _Dimension = ({Set<String> biomes, List<LandLoss> missing});

class CapturedLand {
  static const int _mostDimensions = 256, _mostBytes = 256 << 20;
  static const FormatException _damaged = FormatException('Iris returned unreadable land.');
  static final RegExp _id = RegExp(r'^[a-z0-9_.-]+:[a-z0-9_.-]+(?:/[a-z0-9_.-]+)*$');

  /// The answer that names the dimensions.
  final Json list;

  /// A ZIP for each dimension, by its id.
  final Map<String, Uint8List> archives;
  CapturedLand(this.list, this.archives);

  late final Map<String, _Dimension> _dimensions = _dimensionsIn(list);
  late final Map<String, Map<String, Uint8List>> _files = _unpack();
  ({Map<String, Uint8List> data, VanillaLand? vanilla, LandFiles files})? _last;

  /// The dimensions that the server hands over, out of its [list].
  static List<String> dimensionsIn(Json list) => <String>[
    for (final MapEntry<String, _Dimension> each in _dimensionsIn(list).entries)
      if (!each.value.missing.any((LandLoss loss) => loss.part == 'archive')) each.key,
  ];

  static Map<String, _Dimension> _dimensionsIn(Json list) {
    final Object? dimensions = list['dimensions'];
    if (dimensions is! List || dimensions.length > _mostDimensions) throw _damaged;
    final Map<String, _Dimension> found = <String, _Dimension>{};
    for (final Object? dimension in dimensions) {
      if (dimension case {'id': final String id, 'biomes': final List<dynamic> biomes, 'missing': final List<dynamic> missing}
          when _id.hasMatch(id) && !id.contains('..')) {
        found[id] = (biomes: biomes.whereType<String>().toSet(), missing: missing.map(LandLoss.read).toList());
      } else {
        throw _damaged;
      }
    }
    return found;
  }

  Map<String, Map<String, Uint8List>> _unpack() {
    int left = _mostBytes;
    Map<String, Uint8List> read(Uint8List archive) {
      final Map<String, Uint8List> files = <String, Uint8List>{};
      for (final ZipEntry entry in zipDirectory(archive)) {
        if (entry.folder || entry.link || !entry.name.endsWith('.json')) continue;
        checkPath(entry.name);
        if ((left -= entry.size) < 0) throw _damaged;
        files[entry.name] = entry.inflate();
      }
      return files;
    }

    return <String, Map<String, Uint8List>>{for (final MapEntry<String, Uint8List> each in archives.entries) each.key: read(each.value)};
  }

  /// Whether the server makes land with a biome out of the files of a mod. Biomes of Minecraft say nothing, every server
  /// has them.
  bool runs(Map<String, Uint8List> data) => LandFiles(<Map<String, Uint8List>>[data]).keys('biome').any(
    (String biome) => namespaceOf(biome) != 'minecraft' && dimensionOf(biome) != null,
  );

  /// The files of the server on top of those of a mod, which has some that only its own code reads.
  LandFiles over(Map<String, Uint8List> data, VanillaLand? vanilla) {
    if (_last case final last? when identical(last.data, data) && identical(last.vanilla, vanilla)) return last.files;
    final LandFiles files = LandFiles(<Map<String, Uint8List>>[?vanilla?.files, data, ..._files.values]);
    _last = (data: data, vanilla: vanilla, files: files);
    return files;
  }

  /// Whether the server gave the generator of [dimension], and with it all of its rules.
  bool holds(String dimension) {
    final int split = dimension.indexOf(':');
    return _files[dimension]?.containsKey('data/${dimension.substring(0, split)}/dimension/${dimension.substring(split + 1)}.json') ?? false;
  }

  /// The first dimension that can have [biome]. A file of a biome says nothing, because rules name those of others too.
  String? dimensionOf(String biome) =>
      _dimensions.keys.where((String each) => _dimensions[each]!.biomes.contains(biome)).firstOrNull;

  List<LandLoss> _missingOf(String dimension) => _dimensions[dimension]?.missing ?? const <LandLoss>[];

  /// Who keeps rules for the ground of a dimension in code.
  List<String> gapsOf(String dimension) =>
      _missingOf(dimension).where((LandLoss loss) => loss.ofRules).map((LandLoss loss) => loss.owner).toSet().toList();

  /// Who keeps a part in code without which Iris refuses the land of a dimension.
  List<String> obstaclesOf(String dimension) =>
      _missingOf(dimension).where((LandLoss loss) => loss.ground).map((LandLoss loss) => loss.owner).toSet().toList();

  /// The climate of every biome whose place is known. The [tags] of its biomes tell shores and rivers from the land,
  /// and the archives only have those that a rule names. It takes a while.
  Map<String, ModClimate> climates({VanillaLand? vanilla, Map<String, Iterable<String>> tags = const <String, Iterable<String>>{}}) =>
      share.climatesOf(LandFiles(<Map<String, Uint8List>>[?vanilla?.files, ..._files.values]), tags: tags);
}
