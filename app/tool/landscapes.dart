import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:iris_studio/bundle_io.dart';
import 'package:iris_studio/atlas.dart';
import 'package:iris_studio/pack_files.dart';
import 'package:iris_studio/iob.dart';
import 'package:iris_studio/object_doors.dart';
import 'package:iris_studio/resources.dart';
import 'package:iris_studio/schema.dart';
import 'package:iris_studio/setting_options.dart';
import 'package:iris_studio/structure_placement.dart';

import 'bundle.dart';

// Each row selects a climate, land pool, sea, shore and underground pool.
// Keep the source file names so that all subresources remain editable.
const regions = {
  'orchards': (
    'Golden orchards',
    'temperate',
    'temperate/golden-poplar-grove temperate/meadows temperate/flower-forest temperate/cherry-blossom-forest',
    'ocean/deep',
    'temperate/shore/oak-beach',
    'chalk-gardens travertine-gardens',
  ),
  'redwoods': (
    'Redwood foothills',
    'tundra',
    'tundra/redwood-forest tundra/amber-poplar-forest tundra/autumn tundra/taiga',
    'tundra/sea/lake',
    'tundra/shore/beach-stone',
    'moss drip',
  ),
  'summits': (
    'Alpine divide',
    'terralost',
    'terralost/alpine-grove terralost/alpine-highlands mountain/mountain mountain/calcite-base',
    'ocean/dark-depth-ocean',
    'tundra/shore/beach',
    'mountain-caves calcite',
  ),
  'marsh': (
    'Willow floodplain',
    'swamp',
    'swamp/marsh swamp/willow-forest swamp/swamp-mangrove-lake estranged/stiltroot-shallows',
    'swamp/sea/lake',
    'swamp/shore/beach',
    'swamp moss',
  ),
  'dunes': (
    'Oasis country',
    'hot',
    'hot/desert-dunes hot/desert-dunes-red hot/oasis hot/small-valley',
    'hot/sea/ocean',
    'hot/shore/beach',
    'sandstone sand-hollows',
  ),
  'mesas': (
    'Painted mesas',
    'hot',
    'mesa/red mesa/plateau mesa/valleys mesa/yellow',
    'hot/sea/ocean-cliffs',
    'hot/shore/beach-grass',
    'red-sandstone mixed-sandstone',
  ),
  'rime': (
    'Blue ice fields',
    'frozen',
    'frozen/ice-spikes frozen/hills frozen/pale-pines frozen/tundra-winter',
    'frozen/sea/ocean',
    'frozen/shore/beach',
    'ice',
  ),
  'taiga': (
    'Winter pines',
    'frozen',
    'frozen/pines frozen/pine-hills frozen/spruce-plains tundra/frosted-peaks',
    'frozen/sea/ocean',
    'frozen/shore/beach',
    'ice drip-lite',
  ),
  'caldera': (
    'Cinder highlands',
    'tropical',
    'tropical/volcanoes tropical/volcanic-plains tropical/beach-charred tropical/mountain-middle',
    'tropical/submerged-volcanic',
    'tropical/beach-charred',
    'sulfur sulfur/chimney-field',
  ),
  'reefs': (
    'Coral keys',
    'tropical',
    'tropical/rainforest-island tropical/island-beach tropical/plains tropical/rainforest-hills',
    'ocean/warm',
    'tropical/beach',
    'travertine-gardens moss',
  ),
  'rainforest': (
    'Bamboo headwaters',
    'tropical',
    'tropical/rainforest tropical/bamboo-forest tropical/wilds tropical/rainforest-hills',
    'tropical/sea/coral-ocean',
    'tropical/beach-bamboo',
    'jungle moss',
  ),
  'orchid': (
    'Bloomspire groves',
    'estranged',
    'estranged/bloomspire-orchard estranged/birchglass-heath estranged/bonsai estranged/candlewood-grove',
    'ocean/rich-oceans',
    'temperate/shore/beach',
    'amethyst crystalized-overgrown',
  ),
  'needles': (
    'Windcut spires',
    'estranged',
    'estranged/skyreach-pines estranged/slinky-spires estranged/spindlewood estranged/baobab-grove',
    'ocean/deep',
    'temperate/shore/beach',
    'flux-crystal-caverns magnetic-hollows',
  ),
  'glass': (
    'Magnetic badlands',
    'magnetics',
    'magnetics/glass magnetics/dunes magnetics/plains magnetics/mycelium',
    'ocean/deep',
    'ocean/shore/beach',
    'polarity-grotto magnetic-hollows',
  ),
  'fungi': (
    'Giant mushroom beds',
    'mushroom',
    'mushroom/forest mushroom/crimson-forest mushroom/warped-forest mushroom/plains',
    'mushroom/sea/lake',
    'mushroom/shore/beach',
    'mushroom moss',
  ),
  'geodes': (
    'Amethyst terraces',
    'terralost',
    'terralost/amethyst-rainforest terralost/amethyst-canyon estranged/weeping-mire estranged/mistveil-swamp',
    'ocean/deep',
    'tundra/shore/beach',
    'amethyst travertine-gardens',
  ),
  'fallen': (
    'The Fallen Lands',
    'fallen-lands',
    'fallen/clutching-ridge fallen/finger-karst fallen/unmet-hills fallen/rib-glades',
    'fallen/sea/sunken-hands',
    'fallen/shore/fingertip-beach',
    'fallen/carving/ossuary fallen/carving/reaching-dark',
  ),
  'embers': (
    'Emberbark wastes',
    'estranged',
    'estranged/emberbark-woods estranged/emberbark-poplar-grove hot/desert-dunes tropical/volcanic-plains',
    'hot/sea/ocean',
    'hot/shore/beach',
    'sand-hollows red-sandstone',
  ),
  'souls': (
    'Soul glass barrens',
    'frozen',
    'frozen/ice-spikes frozen/plains frozen/pines frozen/pale-pines',
    'frozen/sea/ocean',
    'frozen/shore/beach',
    'ice/frozen-falls ice/rime-garden',
  ),
  'warped': (
    'Warped canopy',
    'mushroom',
    'mushroom/warped-forest estranged/candlewood-grove estranged/baobab-grove mushroom/crimson-forest',
    'mushroom/sea/lake',
    'mushroom/shore/beach',
    'mushroom dark-depths',
  ),
  'basalt': (
    'Basalt rift',
    'hot',
    'mesa/red mesa/dark hot/mountain-plains tropical/beach-charred',
    'hot/sea/ocean-cliffs',
    'hot/shore/beach',
    'deepslate sulfur/chimney-field',
  ),
};
const nether = {'embers', 'souls', 'warped', 'basalt'};

/// The regions of the End pack, which come as they are. The main islands differ
/// only in where their towers stand, so one of each is enough.
const Map<String, String> endRegions = <String, String>{
  'galaxy': 'end-a1',
  'maelstrom': 'end-b1',
  'last-hour': 'end-c1',
  'starfall': 'shore',
  'helix': 'helix',
  'groves': 'groves',
  'hours': 'hours',
  'sails': 'sails',
  'rift': 'rift',
  'falls': 'falls',
  'dimming': 'dimming',
  'orrery': 'orrery',
  'organ': 'organ',
  'unmaking': 'unmaking',
};

/// The structures of the End pack that the library has room for.
const Set<String> endStructures = <String>{
  'end/city/burst-1',
  'end/city/echoes-1',
  'end/city/ribbon-2',
  'end/city/slices-2',
  'end/site/corners-1',
  'end/site/field-1',
  'end/site/frames-1',
  'end/site/loaf-1',
  'end/wonder/sky-stack-1',
  'end/wonder/sky-stair-1',
  'end/wonder/stack-2',
  'end/wonder/stair-2',
};

/// What the End pack ties to a place of a main island.
const List<String> _fixtures = <String>['staticObjects', 'dragonCrystals', 'dragonGateways'];

/// The formula that gives each island of the End its region, in the parts that a new list of regions needs.
/// The islands lie around the [corners] of a grid.
Json endCells(Json pick, List<Json> corners) {
  final RegExpMatch? parts = RegExp(
    r'^\(if\(r<(\d+),floor\(8\.9999\*(.+?\))\),if\(r<(\d+),9,10\+floor\((.+)\*10\)\)\)\+\.5\)/20$',
  ).firstMatch(pick['expression'] as String);
  if (parts == null) throw StateError('The End pack picks its regions in another way.');
  return <String, dynamic>{
    'middle': int.parse(parts[1]!),
    'seed': parts[2],
    'edge': int.parse(parts[3]!),
    'cell': parts[4],
    'variables': pick['variables'],
    'functions': pick['functions'],
    'ring': 'starfall',
    'corners': <String>[
      for (final Json corner in corners)
        // The regions are flat. Terrain calls the same direction z.
        (corner['expression'] as String).replaceAll('(y)', '(z)'),
    ],
  };
}

// Group the original IrisDimensions builds by silhouette. Each group becomes
// a structure that places one of its models.
const landmarks = {
  'overworld': {
    'watchtowers': ('Watchtowers', 'tower tower-twin'),
    'broken-mill': ('Broken mill', 'brokmill1'),
    'woodland-homes': ('Woodland homes', 'hut rustic4'),
    'temple': ('Temple ruins', 'ruins-greek-temple'),
    'sandstone-ruins': ('Sandstone ruins', 'ruins-desert-1 ruins-desert-2'),
    'lost-outposts': ('Lost outposts', 'ruin2 ruin3 ruin4'),
    'fallen-swords': (
      'Fallen swords',
      'swordnp1 swordnp2 swordnpstr1 swordnpstr2',
    ),
    'stone-gates': ('Stone gates', 'giantportal1 giantportal2 giantportal3'),
    'oak-spindles': ('Oak spindles', 'oakspindle1 oakspindle3 oakspindle5'),
    'amethyst': ('Amethyst geodes', 'amethyst1 amethyst3 amethyst5'),
    'marsh-giants': (
      'Marsh giants',
      'swampforearm1 swampforearm3 swampforearm5',
    ),
    'buried-hands': ('Buried hands', 'bonehand1 bonehand2 bonehand3'),
  },
  'underworld': {
    'titan-skull': ('Titan skull', 'basalt/clutter/skull1'),
    'magma-spires': (
      'Magma spires',
      'soul/clutter/magmaspire1 soul/clutter/magmaspire2 soul/clutter/magmaspire3',
    ),
    'soul-crystals': (
      'Soul crystals',
      'soul/structures/crystal1 soul/structures/crystal5 soul/structures/crystal7',
    ),
    'bone-spires': (
      'Bone spires',
      'basalt/clutter/bonespire1 basalt/clutter/bonespire6 basalt/clutter/bonespire14',
    ),
    'crimson-spires': (
      'Crimson spires',
      'crimson/trees/jungle/spire1 crimson/trees/jungle/spire3 crimson/trees/jungle/spire6',
    ),
  },
  // These are the objects of its small places.
  'end': {
    'end-corners': ('Corners of a cube', 'end/site/corners-1'),
    'end-cubes': ('Hovering cubes', 'end/site/field-1'),
    'end-frames': ('Turned frames', 'end/site/frames-1'),
    'end-slices': ('Sliced block', 'end/site/loaf-1'),
  },
};

// Several older .iob headers understate the occupied bounds by one block.
// Widen just those axes in the catalog copy. Keep all coordinates, block
// states and block entity payloads intact.
void fitLandmark(Uint8List bytes) {
  final object = FixedObject.read(bytes);
  if (object.model.voxels.isEmpty) throw StateError('Empty landmark');
  final header = ByteData.sublistView(bytes);
  int fit(int size, int pos) {
    final needed = pos < 0 ? -2 * pos : 2 * pos + 1;
    return size < needed ? needed : size;
  }

  int x = object.width, y = object.height, z = object.depth;
  for (final v in object.model.voxels) {
    x = fit(x, v.x);
    y = fit(y, v.y);
    z = fit(z, v.z);
  }
  header
    ..setInt32(0, x)
    ..setInt32(4, y)
    ..setInt32(8, z);
}

/// Writes a source document with the keys that Iris lists. Iris skips every other key.
class _Listed {
  final Schemas schemas;
  final Map<String, int> dropped = <String, int>{};
  _Listed(this.schemas);

  Json file(String path, Json document) => write(document, schemas.root(Schemas.forPath(path), document))! as Json;

  Object? write(Object? value, Json node) {
    final Setting form = schemas.resolve(node, value);
    if (value is List<dynamic>) {
      return <dynamic>[for (final Object? item in value) write(item, schemas.property(form, 0))];
    }
    if (value is! Json) return value;
    final Json result = <String, dynamic>{};
    for (final MapEntry<String, dynamic> entry in value.entries) {
      final Json child = schemas.property(form, entry.key);
      if (child.isEmpty && form['properties'] != null) {
        dropped.update(entry.key, (int count) => count + 1, ifAbsent: () => 1);
      } else {
        result[entry.key] = write(entry.value, child);
      }
    }
    if (result case {'block': final String block, 'data': final Json data}) {
      final Map<String, List<String>>? states = schemas.values.registries.states(block);
      result['data'] = <String, dynamic>{
        for (final MapEntry<String, dynamic> state in data.entries)
          (states?.containsKey(state.key.toLowerCase()) ?? false) ? state.key.toLowerCase() : state.key: state.value,
      };
    }
    return result;
  }
}

void main(List<String> args) {
  final root = args.firstOrNull ?? '../../../IrisDimensions';
  final inspector = PackInspector(
    Schemas(repositoryBundle('..', 'iris/editor')),
  );
  final _Listed listed = _Listed(inspector.schemas);
  final bundle = <String, Uint8List>{};
  void add(String path, Uint8List bytes) {
    checkPath(path);
    bundle[path] = bytes;
  }

  for (final source in ['overworld', 'underworld', 'end']) {
    final bool end = source == 'end';
    final dir = '$root/$source';
    final files = <String, Uint8List>{};
    final graph = <String, Json>{};
    final names = <String, String>{};
    Json read(String file) =>
        listed.file(file, jsonDecode(File('$dir/$file.json').readAsStringSync()) as Json);
    // Limit each habitat to its characteristic models. Retain the original
    // placement, rotation, scale and replacement rules for the selected models.
    List<Json> objects(List entries) {
      final candidates = <Json>[];
      for (final raw in entries) {
        final obj = raw is String && raw.startsWith('snippet/')
            ? read(raw)
            : raw;
        if (obj is! Json || obj['place'] is! List) continue;
        final models = (obj['place'] as List)
            .whereType<String>()
            .where((key) {
              final f = File('$dir/objects/$key.iob');
              return f.existsSync() && f.lengthSync() < 65536;
            })
            .take(2)
            .toList();
        if (models.isNotEmpty) candidates.add({...obj, 'place': models});
      }
      int score(Json m) =>
          RegExp(
            'tree|palm|willow|redwood|coral|mushroom|sphinx|cactus|crystal',
          ).hasMatch(m['place'].first)
          ? 0
          : 1;
      candidates.sort((a, b) => score(a).compareTo(score(b)));
      return candidates.take(2).toList();
    }

    void collect(String path, [Json? initial]) {
      if (files.containsKey(path)) return;
      checkPath(path);
      if (path.endsWith('.iob')) {
        files[path] = File('$dir/$path').readAsBytesSync();
        final String doors = partnerOf(path)!;
        if (File('$dir/$doors').existsSync()) {
          graph[path] = <String, dynamic>{doorType: <String>[doors]};
          collect(doors);
        }
        return;
      }
      final doc = initial ?? read(path.substring(0, path.length - 5));
      if (end && path.startsWith('biomes/')) {
        names[loadKey(path)] = doc['name'];
      } else if (path.startsWith('biomes/')) {
        // Keep an independent, finite pool. The source packs' child links
        // otherwise pull in whole continents, towns and their loot tables.
        for (final key in [
          'children',
          'floatingChildBiomes',
          'childStyle',
          'childShrinkFactor',
          'structures',
          'loot',
        ]) {
          doc.remove(key);
        }
        if (!path.startsWith('biomes/carving/')) doc.remove('caves');
        final placements = doc.remove('objects');
        if (placements is List) {
          final keep = objects(placements);
          if (keep.isNotEmpty) doc['objects'] = keep;
        }
        if (path == 'biomes/terralost/amethyst-canyon.json') {
          doc['name'] = 'Amethyst Canyon';
        }
        names[loadKey(path)] = doc['name'] ?? loadKey(path);
      }
      final bytes = files[path] = utf8.encode(jsonEncode(doc));
      final facts = inspector.inspect(path, bytes);
      if (facts.issues.isNotEmpty) throw StateError(facts.issues.join('\n'));
      final outgoing = graph[path] = <String, dynamic>{};
      for (final link in facts.links) {
        if (link.type == 'blocks' && !File('$dir/${link.to}').existsSync()) {
          continue;
        }
        final targets = outgoing.putIfAbsent(
          link.trail.first,
          () => <String>[],
        ) as List<String>;
        if (!targets.contains(link.to)) targets.add(link.to);
        collect(link.to);
      }
    }

    final dimension = read('dimensions/$source');
    final Map<String, Json> places = <String, Json>{};
    if (end) {
      for (final MapEntry<String, String> region in endRegions.entries) {
        final String key = 'wild/${region.key}';
        final Json data = read('regions/end/${region.value}');
        final Json land = read('biomes/${(data['landBiomes'] as List<dynamic>).single}');
        final List<Json> placed = <Json>[
          for (final Json row in (data.remove('structures') as List<dynamic>? ?? const <dynamic>[]).cast<Json>())
            if ((row['structures'] as List<dynamic>).where(endStructures.contains).toList() case final List<dynamic> kept
                when kept.isNotEmpty)
              <String, dynamic>{...row, 'structures': kept},
        ];
        collect('regions/$key.json', <String, dynamic>{
          ...data,
          'color': land['color'],
          if (placed.isNotEmpty) 'structures': placed,
        });
        final Json fixed = <String, dynamic>{
          for (final String list in _fixtures)
            if (<Json>[
                  for (final Json entry in (dimension[list] as List<dynamic>).cast<Json>())
                    if ((entry['regions'] as List<dynamic>).contains('end/${region.value}'))
                      <String, dynamic>{...entry, 'regions': <String>[key]},
                ]
                case final List<Json> entries when entries.isNotEmpty)
              list: entries,
        };
        if (fixed.isEmpty) continue;
        places[region.key] = fixed;
        final Set<String> objects = <String>{
          for (final Json entry in (fixed['staticObjects'] as List<dynamic>).cast<Json>()) 'objects/${entry['object']}.iob',
        };
        (graph['regions/$key.json'] as Json)['staticObjects'] = objects.toList();
        objects.forEach(collect);
      }
      for (final Object? variable in read('expressions/end/pick/d/v')['variables'] as List<dynamic>) {
        collect('expressions/${((variable! as Json)['styleValue'] as Json)['expression']}.json');
      }
    }
    for (final e in regions.entries) {
      if (end || nether.contains(e.key) != (source == 'underworld')) continue;
      final (title, climate, land, sea, shore, caves) = e.value;
      final reference = read('regions/$climate');
      final data = <String, dynamic>{
        for (final k in [
          'hydrologyPolicy',
          'landBiomeZoom',
          'shoreBiomeZoom',
          'seaBiomeZoom',
          'shoreHeightMin',
          'shoreHeightMax',
          'shoreHeightZoom',
          'caveBiomeZoom',
          'caves',
        ])
          if (reference.containsKey(k)) k: reference[k],
        // Give regions from the same climate distinct colors on the map.
        'color':
            const {
              'mesas': '#CE7141',
              'taiga': '#6EA78F',
              'caldera': '#D85836',
              'reefs': '#3AC8CB',
              'needles': '#8873C7',
              'geodes': '#BD83DE',
              'embers': '#D35A47',
            }[e.key] ??
            reference['color'],
        'name': title,
        if (reference['structures'] case final List<dynamic> placed)
          'structures': <dynamic>[
            for (final dynamic row in placed)
              if ((row['structures'] as List).every((dynamic key) => '$key'.startsWith('generated/'))) row,
          ],
        'landBiomes': land.split(' '),
        'seaBiomes': [sea],
        'shoreBiomes': [shore],
        'caveBiomes': [for (final id in caves.split(' ')) id.contains('carving/') ? id : 'carving/$id'],
      };
      collect('regions/wild/${e.key}.json', data);
    }
    if (!end) collect('loot/global-clutter.json');
    final features = <Json>[];
    for (final feature
        in (dimension['subterrainFeatures'] as List? ?? const []).cast<Json>()) {
      if (!names.containsKey(feature['biome'])) continue;
      final child = feature['childBiome'];
      if (child is String && child.isNotEmpty) collect('biomes/$child.json');
      features.add(feature);
    }
    // These bands have no dependencies on the full source packs' biome pools.
    final deposits = <String, Json>{};
    for (final key in (dimension['deposits'] as List? ?? const []).cast<String>()) {
      final band = read(key);
      if (band.containsKey('includedBiomes') ||
          band.containsKey('excludedBiomes')) {
        continue;
      }
      deposits[key.split('/').last] = band;
    }
    final builds = <String, Json>{};
    for (final entry in landmarks[source]!.entries) {
      final id = 'wild/${entry.key}';
      final (name, variants) = entry.value;
      final Map<String, Uint8List> objects = <String, Uint8List>{};
      if (end) {
        for (final String variant in variants.split(' ')) {
          collect('objects/$variant.iob');
          objects[variant] = files['objects/$variant.iob']!;
        }
        collect('structures/$id.json', standingStructure(objects));
        builds[id] = {'name': name, 'models': <String>[for (final String key in objects.keys) 'objects/$key.iob']};
        continue;
      }
      final prefix = source == 'overworld' ? 'structures' : 'underworld';
      // The packs themselves no longer have these models.
      final from = '$root/landmarks/$source';
      for (final variant in variants.split(' ')) {
        final Uint8List model = File('$from/objects/$prefix/$variant.iob').readAsBytesSync();
        fitLandmark(model);
        objects['$id/${variant.split('/').last}'] = model;
      }
      final Map<String, Uint8List> models = <String, Uint8List>{
        for (final MapEntry<String, Uint8List> object in objects.entries) 'objects/${object.key}.iob': object.value,
      };
      files.addAll(models);
      collect('structures/$id.json', standingStructure(objects));
      builds[id] = {'name': name, 'models': models.keys.toList()};
    }
    final metadata = {
      'landmarks': builds,
      'graph': graph,
      'names': names,
      'features': features,
      'deposits': deposits,
      'height': dimension['dimensionHeight'],
      'fallbacks': dimension['blockFallbacks'],
      'loot': dimension['loot'],
      if (end) ...<String, dynamic>{
        'places': places,
        'cells': endCells(read('expressions/end/pick/d/v'), <Json>[
          for (int corner = 0; corner < 4; corner++) read('expressions/end/pick/d/wd$corner'),
        ]),
      },
    };
    add('$source/catalog.json', utf8.encode(jsonEncode(metadata)));
    for (final e in files.entries) {
      add('$source/${e.key}', e.value);
    }
    stdout.writeln(
      '$source: ${files.length} resources, ${names.length} biomes',
    );
  }
  stdout.writeln('Without ${listed.dropped}');
  saveBundle('landscapes', bundle);
}
