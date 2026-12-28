import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/cave_water.dart';
import 'package:iris_studio/caves.dart' show caveHeights, caveNumber;
import 'package:iris_studio/host.dart';
import 'package:iris_studio/iris_noise.dart';
import 'package:iris_studio/iris_options.dart';
import 'package:iris_studio/iris_values.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/pack_noise.dart';
import 'package:iris_studio/sketches.dart';
import 'package:iris_studio/smooth_noise.dart';

import 'formula_sample.dart';

PackNoise smoothNoise() => PackNoise(SmoothIris());
LocalSketches smoothSketches({ModelSource? models}) => LocalSketches(() async => SmoothIris())..models = models;
Future<WorldMap> mapOf(Pack pack, int seed, MapRequest request, {CaveWater? pools}) =>
    smoothSketches().map(pack, seed, request, pools: pools).result;

/// Land with these [biomes], as Studio writes it for Iris.
Uint8List landFile(List<String> biomes) => utf8.encode(jsonEncode(<String, dynamic>{
  'packs': <Json>[
    <String, dynamic>{
      'name': 'Land',
      'files': <String, String>{for (final String key in biomes) 'data/${key.replaceFirst(':', '/worldgen/biome/')}.json': '{}'},
    },
  ],
}));

/// Stands in for the noise of Iris. Its land follows the lists and heights of a pack and has no steps, but it is not the
/// land of Iris.
class SmoothIris implements IrisNoise {
  /// What was asked of it.
  int packs = 0, opened = 0, worlds = 0, caves = 0, cells = 0, chests = 0, solids = 0;

  /// The paths it was given.
  final List<String> put = <String>[];

  /// The columns whose ground it was asked for.
  final List<(int, int)> grounds = <(int, int)>[];

  @override
  int get rows => 1;

  @override
  IrisPack pack() {
    packs++;
    return _SmoothPack(this);
  }
}

int _hash(String text) => text.codeUnits.fold(7, (int hash, int unit) => (hash * 31 + unit) & 0x3fffffff);

class _SmoothPack implements IrisPack {
  final SmoothIris _iris;
  final Map<String, Uint8List> _files = <String, Uint8List>{};
  final Map<String, List<String>> _revisions = <String, List<String>>{};
  _SmoothPack(this._iris);

  @override
  void put(String path, Uint8List text) {
    _iris.put.add(path);
    _files[path] = text;
  }

  @override
  void remove(String path) => _files.remove(path);

  Json read(String path) {
    final Uint8List text = _files[path] ?? (throw NoiseProblem(path, '', 'File $path is missing'));
    try {
      return jsonDecode(utf8.decode(text)) as Json;
    } on FormatException {
      throw NoiseProblem(path, '', 'File $path is not JSON');
    }
  }

  @override
  IrisField open(NoiseKind kind, Object source, int seed) {
    _iris.opened++;
    final Json doc = switch (source) {
      final String name when kind == NoiseKind.style => <String, dynamic>{'style': name},
      final String key => read('${kind.name}s/$key.json'),
      _ => source as Json,
    };
    final String file = source is String && kind != NoiseKind.style ? '${kind.name}s/$source.json' : '';
    _check(doc, file, r'$');
    Json formula = doc;
    if (kind == NoiseKind.style && doc['expression'] is String) formula = read('expressions/${doc['expression']}.json');
    final double zoom = kind == NoiseKind.style ? (doc['zoom'] as num? ?? 1).toDouble() : 1;
    return _SmoothField(_iris, _hash('$seed ${jsonEncode(formula)}'), math.max(.01, zoom), kind != NoiseKind.generator, formula['expression'] as String?);
  }

  static void _check(Object? value, String file, String at) {
    switch (value) {
      case final List<dynamic> list:
        for (final (int i, dynamic entry) in list.indexed) {
          _check(entry, file, '$at[$i]');
        }
      case final Map<String, dynamic> doc:
        if (doc['style'] case final String name when !IrisEnums.NoiseStyle.contains(name)) {
          throw NoiseProblem(file, '$at.style', 'Style $name is unknown');
        }
        if (doc.containsKey('imageMap')) throw NoiseProblem(file, '$at.imageMap', 'Image maps need a world', limit: true);
        doc.forEach((String key, dynamic entry) => _check(entry, file, '$at.$key'));
    }
  }

  @override
  IrisWorld world(String dimension, int seed) {
    _iris.worlds++;
    final _SmoothWorld world = _SmoothWorld(_iris, this, dimension, read('dimensions/$dimension.json'), seed);
    final List<String> known = _revisions[dimension] ??= <String>[];
    final String now = '$seed ${world.signature}';
    if (known.lastOrNull != now) known.add(now);
    return world..revision = known.length;
  }

  List<Json> _entries(Object? value) => switch (value) {
    final List<dynamic> list => list.expand(_entries).toList(),
    final String name => _entries(jsonDecode(utf8.decode(_files['$name.json']!))),
    _ => <Json>[?value as Json?],
  };

  /// Of an entry with rarity 3 there is one in every third chest.
  @override
  Int32List chests(String table, int from, int to, List<int> sizes) {
    _iris.chests += to - from;
    final List<Json> entries = _entries(read('loot/$table.json')['loot']);
    final Int32List filled = Int32List(27 * 2 + entries.length);
    for (int slot = 0; slot < 27; slot++) {
      filled[slot * 2] = -1;
    }
    for (final (int i, Json entry) in entries.indexed) {
      final int rarity = entry['rarity'] ?? 1;
      if (rarity < 1) throw NoiseProblem('loot/$table.json', '\$.loot[$i].rarity', 'Expected at least 1');
      for (int chest = from; chest < to; chest++) {
        if ((chest + i) % rarity != 0) continue;
        filled[54 + i]++;
        if (chest != from) continue;
        final int slot = (chest + i * 4) % 27;
        filled[slot * 2] = i;
        filled[slot * 2 + 1] = math.min(entry['maxAmount'] ?? 1, i < sizes.length ? sizes[i] : 64);
      }
    }
    return filled;
  }

  @override
  IrisCarving cave(Json document, {required String key, required String dimension, required int seed, int offset = 0, required int ground}) {
    _iris.caves++;
    final Json? noise = document['noise'] as Json?;
    if (noise != null && noise['enabled'] != true) throw const NoiseProblem('', '', 'This profile is disabled');
    if (noise == null && document['cavern'] == null && document['tunnel'] == null) throw const NoiseProblem('', '', 'Cave design is unavailable');
    final int bottom = ((read('dimensions/$dimension.json')['dimensionHeight'] as Json?)?['min'] as num? ?? IrisDimension.dimensionHeight['min'] as num).toInt();
    final int own = (document['seed'] as num? ?? _hash(key)).toInt();
    final _SmoothCave cave = _SmoothCave(document, noise == null ? seed + offset + own : seed, bottom, ground);
    return CutCave(cave.cell, seed: '${cave._seed}', biomes: cave._biomes, density: noise == null ? null : cave.density);
  }

  @override
  IrisOres ores(List<dynamic> ores, int seed) => _SmoothOres(<({int min, int max, double share})>[
        for (final (int i, Json ore) in ores.cast<Json>().indexed)
          () {
            _check(ore['chanceStyle'], '', '\$[$i].chanceStyle');
            final Json range = ore['range'] as Json? ?? IrisOreGenerator.range;
            return (min: range['min'] as int, max: range['max'] as int, share: (ore['threshold'] as num? ?? IrisOreGenerator.threshold).toDouble());
          }(),
      ], seed);
}

/// Every block of a range rolls for itself.
class _SmoothOres implements IrisOres {
  final List<({int min, int max, double share})> _ores;
  final int _seed;
  _SmoothOres(this._ores, this._seed);

  @override
  Int32List read(Int32List places) => Int32List.fromList(<int>[
        for (int i = 0; i < places.length; i += 3)
          _ores.indexWhere((({int min, int max, double share}) ore) =>
              ore.share > 0 && places[i + 2] >= ore.min && places[i + 2] <= ore.max &&
              math.Random(_seed ^ places[i] * 73856093 ^ places[i + 1] * 19349663 ^ places[i + 2] * 83492791).nextDouble() <= ore.share),
      ]);
}

/// Oval rooms, straight tunnels and round pillars in a grid, or noise. It opens what the settings of a cave name, but it
/// is not the cave of Iris.
class _SmoothCave {
  static const int _rock = 0, _open = 1, _pillar = 2, _water = 3, _lava = 4;
  final Json _doc;
  final int _seed;
  final (double, double) _span;
  final int _ground;
  late final Json? _noise = _doc['noise'] as Json?, _room = _doc['cavern'] as Json?, _tunnel = _doc['tunnel'] as Json?;
  late final Json? _pillars = _room?['pillars'] as Json?;
  late final SmoothNoise _field = SmoothNoise(_seed, 24);
  _SmoothCave(this._doc, this._seed, int bottom, this._ground) : _span = caveHeights(_doc['depth'], _doc['noise'], bottom, _ground);

  late final List<String> _biomes = <String>{'${_doc['biome'] ?? ''}', '${_pillars?['biome'] ?? ''}'}.difference(<String>{''}).toList();

  static double _off(double at, double spacing) => (at + spacing / 2) % spacing - spacing / 2;

  double density(int x, int y, int z) => _field.at(x.toDouble(), y.toDouble(), z.toDouble());

  int cell(int x, int y, int z) {
    final int cover = _doc['opensToSurface'] == true ? 0 : caveNumber(_doc['surfaceClearance'], 4).round();
    if (y < _span.$1 || y > _span.$2 || y >= _ground - cover) return _rock;
    final int own = (_biomes.indexOf('${_doc['biome'] ?? ''}') + 1) << 4, skin = (_biomes.indexOf('${_pillars?['biome'] ?? ''}') + 1) << 4;
    if (_noise case final Json noise?) {
      return density(x, y, z) > caveNumber(noise['thresholdBias'], IrisCaveProfile.thresholdBias) ? own | _open : _rock;
    }
    final double middle = (_span.$1 + _span.$2) / 2, east = x + _seed % 97, south = z + _seed % 89.0;
    final int fluid = _doc['allowLava'] == true && y <= caveNumber(_doc['lavaLevel'], -999)
        ? _lava
        : _doc['allowFluid'] == true && y <= caveNumber(_doc['fluidLevel'], _ground)
            ? _water
            : _open;
    if (_tunnel case final Json tunnel?) {
      final double width = caveNumber(tunnel['width'], CaveTunnel.width), spacing = caveNumber((tunnel['spacing'] as Json?)?['horizontal'], CaveTunnelSpacing.horizontal);
      if (math.min(_off(east, spacing).abs(), _off(south, spacing).abs()) < width / 2 && (y - middle).abs() < width / 2) return own | fluid;
    }
    if (_room case final Json room?) {
      final double size = caveNumber(room['size'], CaveCavern.size), coverage = caveNumber(room['coverage'], CaveCavern.coverage);
      final double a = _off(east, size * 1.36), b = _off(south, size * 1.36);
      final double extent = math.sqrt(math.max(0, 1 - 4 * (a * a + b * b) / (size * size * (.74 + coverage)))) * caveNumber(room['height'], CaveCavern.height) / 2;
      if (coverage == 0 || (y - middle).abs() >= extent) return _rock;
      if (_pillars case final Json pillars?) {
        final double spacing = caveNumber(pillars['spacing'], CavePillars.spacing), thickness = caveNumber(pillars['thickness'], CavePillars.thickness);
        final double c = _off(east, spacing), d = _off(south, spacing), away = math.sqrt(c * c + d * d) - thickness / 2;
        if (away < 0) return skin | _pillar;
        if (away < 1 + caveNumber(pillars['ring'], 0) && skin != 0) return skin | fluid;
      }
      return own | fluid;
    }
    return _rock;
  }
}

/// A cave whose blocks are what a test says.
class CutCave implements IrisCarving {
  final int Function(int x, int y, int z) _cell;
  final double Function(int x, int y, int z)? _density;
  @override
  final String seed;
  @override
  final List<String> biomes;

  /// What was asked of it.
  final List<BlockBox> boxes = <BlockBox>[];
  CutCave(this._cell, {this.seed = '1', this.biomes = const <String>[], this._density});

  @override
  bool get dense => _density != null;

  @override
  Future<CaveBlocks?> blocks(BlockBox box, bool Function() active, {bool density = false}) async =>
      active() ? cut(box, density: density) : null;

  CaveBlocks cut(BlockBox box, {required bool density}) {
    boxes.add(box);
    final Uint8List cells = Uint8List(box.blocks);
    final Float32List? values = density ? Float32List(box.blocks) : null;
    for (int i = 0; i < cells.length; i++) {
      final int x = box.x + i % box.width * box.step, z = box.z + i ~/ box.width % box.depth * box.step, y = box.y + i ~/ (box.width * box.depth);
      cells[i] = _cell(x, y, z);
      values?[i] = _density!(x, y, z);
    }
    return (cells: cells, density: values);
  }
}

class _SmoothField implements IrisField {
  final SmoothIris _iris;
  final SmoothNoise _noise;
  @override
  final bool volume;
  Sample? _formula;
  double _depth = -1;
  _SmoothField(this._iris, int seed, double zoom, this.volume, String? formula) : _noise = SmoothNoise(seed, 48 * zoom) {
    if (formula == null) return;
    try {
      _formula = FormulaSample(formula, const <String, Sample>{}, (_, _) => _depth).parse();
    } on FormatException {
      // It names variables, so it looks like any other noise.
    }
  }

  /// A formula has x and z in a plane, and x, the height and z in space.
  double _at(double x, double z, double? y) {
    final Sample? formula = _formula;
    if (formula == null) return .5 + .3 * _noise.at(x, volume ? y ?? 0 : 0, z);
    _depth = y == null ? -1 : z;
    return formula(x, y ?? z);
  }

  @override
  void fill(Float32List target, NoiseArea area, int from, int to, [double? y]) {
    int i = 0;
    for (int row = from; row < to; row++) {
      for (int column = 0; column < area.width; column++) {
        target[i++] = _at(area.eastOf(column), area.southOf(row), y);
      }
    }
    _iris.cells += i;
  }

  @override
  void read(Float32List target, Float64List places) {
    for (int i = 0; i < places.length ~/ 3; i++) {
      target[i] = _at(places[i * 3], places[i * 3 + 1], places[i * 3 + 2]);
    }
    _iris.cells += places.length ~/ 3;
  }
}

class _SmoothWorld implements IrisWorld {
  static const int _side = 16;
  final SmoothIris _iris;
  final String _name;
  final Json _dimension;
  final int _seed;
  final List<Json> _regions = <Json>[], _biomes = <Json>[];
  final Map<String, Json> _generators = <String, Json>{};

  /// The dimensions that its land comes from, null for its own.
  final Set<Object?> _grounds = <Object?>{};
  @override
  final List<String> regions = <String>[], biomes = <String>[];
  @override
  int revision = 0;
  _SmoothWorld(this._iris, _SmoothPack pack, this._name, this._dimension, this._seed) {
    Json read(String path) {
      final Json doc = pack.read(path);
      return <String, dynamic>{
        for (final String key in worldReads[path.split('/').first]!)
          if (doc.containsKey(key)) key: doc[key],
      };
    }
    void biome(String key) {
      if (biomes.contains(key)) return;
      final Json doc = read('biomes/$key.json');
      biomes.add(key);
      _biomes.add(doc);
      _names(doc, 'children').forEach(biome);
      for (final Json row in _rows(doc)) {
        final String name = '${row['generator']}';
        if (pack._files.containsKey('generators/$name.json')) _generators[name] = read('generators/$name.json');
      }
    }

    if (_names(_dimension, 'landmarks').isNotEmpty) {
      throw NoiseProblem('dimensions/$_name.json', r'$.landmarks', 'The preview does not show a dimension with landmarks', limit: true);
    }
    for (final String key in <String>{..._names(_dimension, 'regions'), ?_dimension['focusRegion'] as String?}) {
      Json doc = read('regions/$key.json');
      final Object? land = pack.read('regions/$key.json')['land'];
      if (land is Json) doc = <String, dynamic>{...doc, ..._borrowed(pack, key, land)};
      _grounds.add(land is Json ? land['dimension'] : null);
      regions.add(key);
      _regions.add(doc);
      for (final Ground kind in _lists.keys) {
        _names(doc, _lists[kind]!).forEach(biome);
      }
    }
    if (_dimension['focus'] case final String key) biome(key);
  }

  /// Land has the biomes that its files hold, each on hills of its own. An ocean lies below the sea, a void has no ground.
  Json _borrowed(_SmoothPack pack, String region, Json land) {
    final String dimension = '${land['dimension']}';
    final Uint8List? text = pack._files['land/${dimension.replaceFirst(':', '/')}.land'];
    if (text == null) throw NoiseProblem('regions/$region.json', r'$.land.dimension', 'The dimension $_name has no land of $dimension');
    final RegExp biome = RegExp(r'^data/([^/]+)/worldgen/biome/(.+)\.json$');
    final Set<String> found = <String>{
      for (final Json layer in ((jsonDecode(utf8.decode(text)) as Json)['packs'] as List<dynamic>).cast<Json>())
        for (final String path in (layer['files'] as Json).keys)
          if (biome.firstMatch(path) case final RegExpMatch each) '${each[1]}:${each[2]}',
    };
    for (final String key in found) {
      if (biomes.contains(key)) continue;
      biomes.add(key);
      _biomes.add(<String, dynamic>{
        'generators': <Json>[
          key.contains('void')
              ? <String, dynamic>{'min': -4096, 'max': -4096}
              : key.contains('ocean')
                  ? <String, dynamic>{'min': -30, 'max': -30}
                  : <String, dynamic>{'min': 5 + _hash(key) % 20, 'max': 40},
        ],
      });
    }
    return <String, dynamic>{
      for (final String list in _lists.values) list: found.toList(),
    };
  }

  @override
  List<String> get colors => <String>[
        for (final String key in biomes) key.contains(':') ? '#${_hash(key).toRadixString(16).padLeft(6, '0').substring(0, 6)}' : '',
      ];

  static const Map<Ground, String> _lists = <Ground, String>{
    Ground.land: 'landBiomes',
    Ground.sea: 'seaBiomes',
    Ground.shore: 'shoreBiomes',
    Ground.cave: 'caveBiomes',
  };
  static List<String> _names(Json doc, String key) => <String>[
        for (final dynamic entry in doc[key] as List<dynamic>? ?? const <dynamic>[]) '${entry is Json ? entry['region'] ?? entry['biome'] : entry}',
      ];
  static List<Json> _rows(Json biome) => (biome['generators'] as List<dynamic>? ?? const <dynamic>[]).cast<Json>();

  /// Everything that the land depends on.
  String get signature => jsonEncode(<Object?>[
        fluid,
        _land,
        _dimension['focus'],
        _dimension['focusRegion'],
        <Object?>[for (final Json region in _regions) <Object?>[region['shoreHeightMax'], region['shoreMinimumWidth'], for (final String list in _lists.values) region[list]]],
        <Object?>[for (final Json biome in _biomes) <Object?>[biome['children'], biome['generators'], biome['terrain3D']]],
        _generators,
      ]);

  /// Sand over sandstone, under lava in the sea.
  @override
  List<String> ground(int x, int z) {
    _iris.grounds.add((x, z));
    final Uint16List biome = Uint16List(1);
    final Float32List height = Float32List(1);
    fill(<Ground, TypedData>{Ground.biome: biome, Ground.height: height}, NoiseArea(x: x.toDouble(), z: z.toDouble(), width: 1, height: 1), 0, 1);
    if (!biomes[biome[0]].contains(':')) return const <String>[];
    return <String>[height[0] < fluid ? 'minecraft:lava' : '', 'minecraft:sand', 'minecraft:sand', 'minecraft:sandstone'];
  }

  @override
  late final int fluid = (_dimension['fluidHeight'] as num? ?? IrisDimension.fluidHeight).toInt();
  @override
  late final int bottom = _edge('min', IrisDimension.dimensionHeight['min'] as num);
  @override
  late final int top = _edge('max', IrisDimension.dimensionHeight['max'] as num);
  int _edge(String key, num fallback) => ((_dimension['dimensionHeight'] as Json?)?[key] as num? ?? fallback).toInt();
  late final double _land = (_dimension['landChance'] as num? ?? IrisDimension.landChance).toDouble();

  @override
  List<String> get missing => <String>[
        if ((_dimension['hydrology'] as Json?)?['enabled'] == true) 'rivers',
        if (_biomes.any((Json biome) => _amplitude(biome) > 0)) 'terrain3D',
      ];

  static int _amplitude(Json biome) => switch (biome['terrain3D']) {
        final Json shape when shape['enabled'] != false => (shape['amplitude'] as num? ?? IrisTerrain3D.amplitude).toInt(),
        _ => 0,
      };

  /// 3D terrain takes the ground down by its amplitude. Every other 32 blocks a ledge a quarter as thick stays at the old height.
  @override
  Int32List solids(int x, int z, int width, int depth) {
    _iris.solids += width * depth;
    final Uint16List surface = Uint16List(width * depth);
    final Float32List height = Float32List(width * depth);
    fill(<Ground, TypedData>{Ground.surface: surface, Ground.height: height},
        NoiseArea(x: x.toDouble(), z: z.toDouble(), width: width, height: depth), 0, depth);
    return Int32List.fromList(<int>[
      for (int i = 0; i < surface.length; i++)
        ...() {
          final int base = height[i].round() - bottom, amplitude = _amplitude(_biomes[surface[i]]);
          if (amplitude == 0) return <int>[1, 0, base];
          final int ground = math.max(3, base - amplitude);
          return (x + i % width) % 64 < 32 && base > ground + 1 ? <int>[2, 0, ground, base, base + amplitude ~/ 4] : <int>[1, 0, ground];
        }(),
    ]);
  }

  @override
  int get bendStep => _grounds.length > 1 ? 4 : 0;

  late final SmoothNoise _regionNoise = SmoothNoise(_seed ^ 17, 900);
  late final SmoothNoise _continent = SmoothNoise(_seed ^ 29, 500);
  late final SmoothNoise _biomeNoise = SmoothNoise(_seed ^ 43, 300);
  late final SmoothNoise _childNoise = SmoothNoise(_seed ^ 71, 120);
  late final Map<String, SmoothNoise> _hills = <String, SmoothNoise>{
    for (final MapEntry<String, Json> entry in _generators.entries) entry.key: SmoothNoise(_hash('$_seed ${jsonEncode(entry.value)}'), 96),
  };
  static double _share(SmoothNoise noise, double x, double z) => (noise.at(x, 0, z) + 1) / 2;
  static int _pick(double share, int count) => math.min(count - 1, (share * count).floor());

  /// The only biome and the only region, or -1.
  late final int _focus = biomes.indexOf('${_dimension['focus']}');
  late final int _alone = regions.length == 1
      ? 0
      : _focus < 0
          ? regions.indexOf('${_dimension['focusRegion']}')
          : math.max(0, _regions.indexWhere((Json region) => _lists.values.any((String list) => _ids(region, list).contains(_focus))));

  int _region(double x, double z) => _alone >= 0 ? _alone : _pick(_share(_regionNoise, x, z), regions.length);

  List<int> _ids(Json doc, String key) => <int>[for (final String name in _names(doc, key)) biomes.indexOf(name)];
  late final Map<Ground, List<List<int>>> _listedIds = <Ground, List<List<int>>>{
    for (final MapEntry<Ground, String>(key: Ground kind, value: String list) in _lists.entries)
      kind: <List<int>>[for (final Json region in _regions) _ids(region, list)],
  };
  late final List<List<int>> _children = <List<int>>[for (final Json biome in _biomes) _ids(biome, 'children')];

  int _listed(Ground kind, int region, double x, double z) {
    final List<int> ids = _listedIds[kind]![region];
    return ids.isEmpty ? Ground.none : ids.length == 1 ? ids[0] : ids[_pick(_share(_biomeNoise, x, z), ids.length)];
  }

  int _child(int biome, double x, double z, [int hops = 0]) {
    if (biome == Ground.none || hops == IrisBiome.CHILD_HOPS) return biome;
    final List<int> ids = _children[biome];
    if (ids.isEmpty) return biome;
    final int pick = _pick(_share(_childNoise, x, z), ids.length + 1);
    return pick == 0 ? biome : _child(ids[pick - 1], x + 1000, z, hops + 1);
  }

  int _biome(double x, double z) {
    if (_focus >= 0) return _focus;
    final int region = _region(x, z);
    final bool land = _share(_continent, x, z) <= _land;
    int found = _listed(land ? Ground.land : Ground.sea, region, x, z);
    if (found == Ground.none) found = _listed(land ? Ground.sea : Ground.land, region, x, z);
    return _child(found == Ground.none ? 0 : found, x, z);
  }

  final Map<(int, int), double> _corners = <(int, int), double>{};
  double _corner(int u, int v) => _corners[(u, v)] ??= () {
        final double x = (u * _side).toDouble(), z = (v * _side).toDouble();
        double height = fluid.toDouble();
        for (final Json row in _rows(_biomes[_biome(x, z)])) {
          final double low = (row['min'] as num? ?? 0).toDouble(), high = (row['max'] as num? ?? 0).toDouble();
          final SmoothNoise? hills = _hills['${row['generator']}'];
          height += low + (high - low) * (hills == null ? .5 : _share(hills, x, z));
        }
        return height;
      }();

  double _height(double x, double z) {
    final int u = (x / _side).floor(), v = (z / _side).floor();
    final double s = x / _side - u, t = z / _side - v;
    return (_corner(u, v) * (1 - s) + _corner(u + 1, v) * s) * (1 - t) + (_corner(u, v + 1) * (1 - s) + _corner(u + 1, v + 1) * s) * t;
  }

  int _surface(double x, double z) {
    final int biome = _biome(x, z), region = _region(x, z);
    if (_focus >= 0) return biome;
    final int shore = _listed(Ground.shore, region, x, z);
    final Json coast = _regions[region];
    final num reach = (coast['shoreHeightMax'] as num? ?? IrisRegion.shoreHeightMax) +
        (coast['shoreMinimumWidth'] as num? ?? IrisRegion.shoreMinimumWidth) / 4;
    return shore != Ground.none && (_height(x, z) - fluid).abs() < reach ? _child(shore, x, z) : biome;
  }

  @override
  void fill(Map<Ground, TypedData> targets, NoiseArea area, int from, int to) {
    int i = 0;
    for (int row = from; row < to; row++) {
      for (int column = 0; column < area.width; column++, i++) {
        final double x = area.eastOf(column).floorToDouble(), z = area.southOf(row).floorToDouble();
        for (final MapEntry<Ground, TypedData>(key: Ground ground, value: TypedData target) in targets.entries) {
          if (ground == Ground.height) {
            (target as Float32List)[i] = _height(x, z);
            continue;
          }
          (target as Uint16List)[i] = switch (ground) {
            Ground.region => _region(x, z),
            Ground.biome => _biome(x, z),
            Ground.surface => _surface(x, z),
            Ground.cave => _child(_listed(ground, _region(x, z), x, z), x, z),
            _ => _listed(ground, _region(x, z), x, z),
          };
        }
      }
    }
    _iris.cells += i;
  }
}
