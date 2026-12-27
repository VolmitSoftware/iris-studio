/// Makes a structure of the pack out of one of a mod or datapack.
library;

import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'atlas.dart' show Json;
import 'iris_values.dart' show IrisAssemblyLayout, IrisDimension, IrisLayoutPiece, IrisSiteLayout, IrisStructure;
import 'materials.dart' show turnedBlock;
import 'mod_build.dart';
import 'mod_content.dart';
import 'mod_draft.dart' show documentIn;
import 'mod_home.dart';
import 'mod_jar.dart';
import 'mod_json.dart';
import 'mod_structure_bake.dart';
import 'mod_structure_doors.dart';
import 'mod_structure_growth.dart';
import 'mod_structure_pools.dart';
import 'mod_structure_rules.dart';
import 'mod_structure_spot.dart';
import 'mod_structure_template.dart';
import 'mod_values.dart';
import 'pack.dart';
import 'vanilla_land.dart';

const String _missing = 'The mod does not have it';
String _byCode(String type) => 'Built by code: $type';

/// Why [structure] cannot become a part of the pack, as far as its description alone says it.
/// What only its templates show comes with [modStructure].
String? structureRefusal(ModStructure structure, ModLand land) =>
    structure.definition['start_pool'] is String || templateNames(structure.definition).isNotEmpty ? null : _byCode(structure.type);

/// The structure [key] of [jar] with its objects, its doors and its places. The same files give the same bytes.
ModBuild modStructure(String key, ModJar jar, {required Pack pack, VanillaLand? vanilla}) {
  try {
    final StructureFiles files = StructureFiles(jar, vanilla: vanilla?.files ?? const <String, Uint8List>{});
    final Json? json = files.land.entry('structure', key);
    if (json == null) throw const Refusal(_missing);
    final JigsawStructure structure = JigsawStructure.read(key, files) ?? (throw Refusal(_byCode(fullId('${json['type']}'))));
    final bool nether = (pack.read(pack.dimension)['environment'] ?? IrisDimension.environment) == 'NETHER';
    return _StructureBuild(structure, packSea: HeightLimits.of(pack, vanilla: vanilla).sea, packNether: nether, packLand: _landFor(json, files, pack)).run();
  } on Refusal catch (refusal) {
    return ModBuild(refusal: refusal.reason);
  }
}

/// What the biomes that the pack uses for [structure] have. An island is no place of its own, it lies above one of them.
PackLand _landFor(Json structure, StructureFiles files, Pack pack) {
  final Set<String> biomes = files.land.holders('biome', structure['biomes']);
  final PackHome home = PackHome(pack);
  final Map<String, List<String>> islands = <String, List<String>>{
    if (biomes.isNotEmpty)
      for (final String biome in home.standing(biomes, (_) => true))
        if (home.roles[biome]!.isNotEmpty) biome: referencesIn(asJson(documentIn(pack, PackHome.biomeFile(biome)))?['floatingChildBiomes'], 'biome'),
  };
  for (final String island in islands.values.expand((List<String> above) => above).toList()) {
    islands.remove(island);
  }
  final bool wet = islands.keys.every((String biome) => home.roles[biome]!.every((BiomeRole role) => role == BiomeRole.sea));
  if (islands.isEmpty || !wet) return PackLand.ground;
  return islands.values.every((List<String> above) => above.isNotEmpty) ? PackLand.islands : PackLand.sea;
}

/// How the pack builds a structure: from one saved object each time, or from pieces that Iris joins.
enum _Way { finished, joined }

class _StructureBuild {
  static const int _samples = 96, _mostVariants = 8, _mostCells = 400000;
  final JigsawStructure structure;
  final StructureFiles files;
  final int packSea, seed;
  final bool packNether;
  final PackLand packLand;
  final Map<String, Object> written = <String, Object>{};
  final Set<String> notes = <String>{};
  late final Map<String, String> aliases = structure.hasDraws ? const <String, String>{} : structure.aliases(math.Random(0));
  late final StructureDoors doors = StructureDoors(structure, aliases: aliases);
  late final StructureSpot spot = StructureSpot.of(structure.key, files, notes.add, packSea: packSea, packNether: packNether, packLand: packLand);
  late final List<StructureGrowth> samples = <StructureGrowth>[
    for (int i = 0; i < _samples; i++)
      if (_grow(i) case final StructureGrowth growth when growth.pieces.isNotEmpty) growth,
  ];

  /// Every element that can stand somewhere in it.
  late final Map<String, PoolElement> elements = <String, PoolElement>{
    for (final StructureGrowth growth in samples)
      for (final GrownPiece piece in growth.pieces) piece.element.id: piece.element,
    for (final StructurePool pool in structure.pools(aliases))
      for (final PoolElement element in pool.elements)
        if (element.template != null) element.id: element,
  };
  late final StructureBake bake;
  late final List<Json> edits;
  _StructureBuild(this.structure, {required this.packSea, required this.packNether, required this.packLand}) : files = structure.files, seed = seedOf(structure.key);

  String get _name => packKey(structure.key);

  /// Whether the game shapes the land around it, so that nothing of it stands in its rooms.
  bool get _shapes => const <String>{'beard_thin', 'beard_box'}.contains(typeOf(structure.json, 'terrain_adaptation'));

  /// Whether it starts at a height of its own, so that steep land never keeps it away.
  bool get _fixed => structure.json.containsKey('start_height') && structure.json['project_start_to_heightmap'] is! String;

  math.Random _random(Object of, int number) => math.Random(seedOf('${structure.key} $of $number'));

  StructureGrowth _grow(int number, {int? turn}) {
    final math.Random random = _random('grow', number);
    return growStructure(structure, random, aliases: structure.aliases(random), turn: turn);
  }

  ModBuild run() {
    _refuseBorrowed();
    if (samples.isEmpty) throw const Refusal('Its files have no piece to start with');
    _decideEdits();
    _refuseCode();
    final _Way way = _way();
    final List<Json> entries = switch (way) { _Way.finished => _finished(), _Way.joined => _joined() };
    _noteWhatIsMissing();
    return ModBuild(files: written, entries: entries, list: 'structures', notes: notes.toList());
  }

  /// The one place that decides how the pack builds it.
  _Way _way() {
    if (samples.every((StructureGrowth growth) => _outer(growth).length == 1)) return _Way.finished;
    if (structure.hasDraws) {
      _finishedBecause = 'the mod draws anew which pools it uses';
      return _Way.finished;
    }
    if (doors.clash) {
      _finishedBecause = 'its pieces join in directions that doors cannot say';
      return _Way.finished;
    }
    final Set<String> made = <String>{
      for (final StructureGrowth growth in samples) (<String>[for (final GrownPiece piece in _outer(growth)) piece.element.id]..sort()).join('\n'),
    };
    return made.length == 1 ? _Way.finished : _Way.joined;
  }

  String? _finishedBecause;

  static List<GrownPiece> _outer(StructureGrowth growth) => <GrownPiece>[for (final GrownPiece piece in growth.pieces) if (!piece.furniture) piece];

  void _refuseBorrowed() {
    final StructurePool? start = files.pool(aliases[structure.startPool] ?? structure.startPool);
    if (start == null) throw const Refusal('Its files have no piece to start with');
    String? first(Iterable<StructurePool> pools) => <String>[
      for (final StructurePool pool in pools)
        for (final PoolElement element in pool.elements)
          for (final ElementPart part in element.parts) if (part.borrowed) part.key,
    ].firstOrNull;
    final List<StructurePool> next = <StructurePool>[
      for (final PoolElement element in start.elements)
        for (final TemplateJigsaw jigsaw in element.jigsaws)
          if (!leadsInside(element.template!, jigsaw) && jigsaw.pool != noPool) ?files.pool(aliases[jigsaw.pool] ?? jigsaw.pool),
    ];
    final double share = next.isEmpty ? 0 : next.fold<double>(0, (double sum, StructurePool pool) => sum + pool.borrowed) / next.length;
    if (start.borrowed >= .5) throw Refusal("Built from Minecraft's own pieces: ${first(<StructurePool>[start])}");
    if (share >= .5) throw Refusal("Built from Minecraft's own pieces: ${first(next)}");
  }

  void _refuseCode() {
    int all = 0, coded = 0;
    final Set<String> code = <String>{};
    for (final PoolElement piece in <PoolElement>{...doors.starts, ...doors.goingOn}) {
      all += piece.weight;
      final Set<String> own = <String>{
        for (final ElementPart part in piece.parts) ...bake.rules(part).code.where((String type) => namespaceOf(type) != 'minecraft'),
      };
      if (own.isNotEmpty) coded += piece.weight;
      code.addAll(own);
    }
    if (coded * 2 >= all && coded > 0) throw Refusal('Code finishes its blocks: ${_some(code)}');
  }

  /// Which processors Iris can run itself each time. An edit works on every object of the structure, so
  /// nothing else in it may have the same blocks.
  void _decideEdits() {
    final StructureBake reader = StructureBake(files);
    final List<(ElementPart, TemplateRules, Set<String>)> parts = <(ElementPart, TemplateRules, Set<String>)>[
      for (final PoolElement element in elements.values)
        for (final ElementPart part in element.parts)
          if (part.template case final StructureTemplate template)
            (part, reader.rules(part), <String>{for (final List<String> palette in template.palettes) for (final String state in palette) state.split('[').first}),
    ];
    bool isPlain(Json block) {
      final String state = stateOf(<String, dynamic>{'Name': block['block'], 'Properties': block['data']});
      return turnedBlock(state, 1) == state;
    }

    bool fits(TemplateRules rules) {
      final Set<String> found = rules.found;
      for (final (ElementPart part, TemplateRules own, Set<String> blocks) in parts) {
        if (!identical(own, rules) && (blocks.any(found.contains) || own.made.any(found.contains))) return false;
        if (identical(own, rules) && part.template!.blocks.any((TemplateBlock block) =>
            block.tile != null && found.contains(part.template!.palettes.first[block.state].split('[').first))) {
          return false;
        }
      }
      return rules.edits!.every((Json edit) =>
          (edit['find'] as List<Json>).every(isPlain) && ((edit['replace'] as Json)['palette'] as List<Json>).every(isPlain));
    }

    final Set<TemplateRules> edited = <TemplateRules>{
      for (final (_, TemplateRules rules, _) in parts)
        if ((rules.edits?.isNotEmpty ?? false) && fits(rules)) rules,
    };
    edits = <Json>[for (final TemplateRules rules in edited) ...rules.edits!];
    bake = StructureBake(files, edited: edited, like: reader);
  }

  /// Different results for what [grow] draws, as many as are worth their room.
  List<BakedObject> _variants(Object of, int most, List<GrownPiece> Function(math.Random random) grow, {required bool Function(int y) air, bool whole = false}) {
    final List<BakedObject> found = <BakedObject>[];
    final Set<String> settled = <String>{};
    int limit = most, same = 0;
    for (int i = 0; found.length < limit && same < 4; i++) {
      final math.Random random = _random(of, i);
      final int seed = random.nextInt(1 << 30);
      final List<GrownPiece> pieces = grow(random);
      if (!pieces.any(bake.draws) && !settled.add(<Object>[for (final GrownPiece piece in pieces) (piece.element.id, piece.stands, piece.turn)].join())) {
        same++;
        continue;
      }
      final BakedObject? object = bake.bake(pieces, seed: seed, air: air, whole: whole);
      if (object == null || found.any((BakedObject other) => _same(other, object))) {
        same++;
        continue;
      }
      same = 0;
      if (found.isEmpty) limit = math.min(most, (_mostCells ~/ math.max(1, object.object.length)).clamp(math.min(3, most), most));
      found.add(object);
    }
    return found;
  }

  static bool _same(BakedObject a, BakedObject b) {
    if (a.low != b.low || a.file.length != b.file.length || '${a.creatures}' != '${b.creatures}') return false;
    for (int i = 0; i < a.file.length; i++) {
      if (a.file[i] != b.file[i]) return false;
    }
    return true;
  }

  final Map<String, String> _names = <String, String>{};

  /// The marker of [creature], with the files that bring it once.
  String _marker(Json creature) {
    final String name = '$_name/${'${creature['type']}'.split(RegExp('[:/]')).last}', content = jsonEncode(creature);
    String free = name;
    for (int i = 2; _creatures.putIfAbsent(free, () => content) != content; i++) {
      free = '$name-$i';
    }
    written['entities/$free.json'] = creature;
    written['spawners/$free.json'] = <String, dynamic>{'initialSpawns': <Json>[<String, dynamic>{'entity': free}]};
    written['markers/$free.json'] = <String, dynamic>{'spawners': <String>[free], 'emptyAbove': false};
    return free;
  }

  final Map<String, String> _creatures = <String, String>{};

  /// Saves the variants of [id] below the last part of [key], with their [ways] and creatures, and returns their keys.
  List<String> _save(String id, String key, List<BakedObject> objects, {List<Json> ways = const <Json>[]}) {
    final String name = key.split(RegExp('[:/]')).last;
    String free = '$_name/$name';
    for (int i = 2; _names.putIfAbsent(free, () => id) != id; i++) {
      free = '$_name/${name}_$i';
    }
    final List<String> keys = <String>[
      for (int i = 0; i < objects.length; i++) objects.length == 1 ? free : '$free-${i + 1}',
    ];
    for (final (int i, String key) in keys.indexed) {
      written['objects/$key.iob'] = objects[i].file;
      if (ways.isEmpty && objects[i].creatures.isEmpty) continue;
      written['doors/$key.json'] = <String, dynamic>{
        if (ways.isNotEmpty) 'doors': ways,
        if (objects[i].creatures.isNotEmpty)
          'markers': <Json>[
            for (final MarkedCreature each in objects[i].creatures)
              <String, dynamic>{'position': <String, dynamic>{'x': each.at.x, 'y': each.at.y, 'z': each.at.z}, 'marker': _marker(each.creature)},
          ],
      };
    }
    return keys;
  }

  void _write(Json layout, int reach) {
    final ({num min, num max}) chunks = IrisStructure.maxSizeChunksRange;
    written['structures/$_name.json'] = <String, dynamic>{
      'maxSizeChunks': (reach / 16).ceil().clamp(chunks.min, chunks.max),
      'standsInFor': <String>[structure.key],
      if (edits.isNotEmpty) 'edit': edits,
      'layout': layout,
    };
  }

  /// Everything in one object, in as many variants as the original makes.
  List<Json> _finished() {
    final bool ground = spot.stand == StructureStand.ground, dig = spot.stand == StructureStand.buried && _shapes;
    bool air(int y) => ground ? y < spot.floor : !dig;
    final List<(String, int, List<BakedObject>)> made = <(String, int, List<BakedObject>)>[];
    if (samples.every((StructureGrowth growth) => _outer(growth).length == 1)) {
      final int most = math.min(_mostVariants, (3 * _mostVariants / doors.starts.length).ceil());
      for (final PoolElement start in doors.starts) {
        final List<BakedObject> objects = _variants(
          start.id, most, (math.Random random) => furnishElement(structure, start, random, aliases: structure.aliases(random)).pieces, air: air);
        if (objects.isNotEmpty) made.add((start.parts.first.key, start.weight, objects));
      }
    } else {
      final List<BakedObject> objects = _variants(
        'grow', _mostVariants, (math.Random random) => growStructure(structure, random, aliases: structure.aliases(random), turn: 0).pieces, air: air);
      if (objects.isNotEmpty) made.add((structure.key, 1, objects));
      if (_finishedBecause case final String why) notes.add('${objects.length} finished variants, because $why');
    }
    if (made.isEmpty) throw const Refusal('Its files have no blocks');
    int low = made.first.$3.first.low.y, wide = 0;
    for (final (_, _, List<BakedObject> objects) in made) {
      for (final BakedObject object in objects) {
        low = math.min(low, object.low.y);
        wide = math.max(wide, math.max(object.width, object.depth));
      }
    }
    final int sink = ground ? _sink(spot.floor - low) : 0;
    if (ground && spot.floor - low > sink) notes.add('Stands ${spot.floor - low - sink} blocks higher than the original');
    final List<Json> pieces = <Json>[
      for (final (int i, (String key, int weight, List<BakedObject> objects)) in made.indexed)
        <String, dynamic>{
          'place': _save('$i $key', key, <BakedObject>[for (final BakedObject object in objects) object.from(low)]),
          if (made.length > 1) ...?_weight(weight),
          if (sink > 0) 'sink': sink,
        },
    ];
    // One more chunk holds the ground that Iris softens around it.
    _write(ground
        ? <String, dynamic>{'site': <String, dynamic>{'center': pieces, if (_fixed) ...<String, dynamic>{'ground': 'LEVEL', 'maxCut': IrisSiteLayout.maxCutRange.max.toInt()}}}
        : <String, dynamic>{'assembly': <String, dynamic>{'start': pieces, 'count': 1, ..._ground(joinsUp: true), if (dig) 'dig': true}}, wide ~/ 2 + 16);
    return spot.entriesFrom(switch (spot.stand) {
      StructureStand.ground => 0,
      StructureStand.buried => low,
      StructureStand.free => low - spot.floor,
    });
  }

  static int _sink(int layers) => layers.clamp(IrisLayoutPiece.sinkRange.min.toInt(), IrisLayoutPiece.sinkRange.max.toInt());

  static Json? _weight(int weight) =>
      weight == IrisLayoutPiece.weight ? null : <String, dynamic>{'weight': math.min(weight, IrisLayoutPiece.weightRange.max.toInt())};

  late final OpenCorners? _corners = spot.stand == StructureStand.buried ? files.openCorners(structure.json) : null;

  /// How an assembly deals with the land. Towers that stand on each other would never find land as level as they need it.
  Json _ground({required bool joinsUp}) => switch (spot.stand) {
    StructureStand.buried => <String, dynamic>{
      'buried': true,
      if (_corners case (:final int least, :final int most)) 'openCorners': least == most ? least : <String, dynamic>{'min': least, 'max': most},
    },
    StructureStand.free => const <String, dynamic>{'levelLand': false},
    StructureStand.ground => <String, dynamic>{if (joinsUp) 'levelLand': false},
  };

  /// Every piece as an object of its own, with a door for each of its joints.
  List<Json> _joined() {
    final bool joinsUp = samples.any((StructureGrowth growth) => _outer(growth).any((GrownPiece piece) => piece.exit != null && piece.exit!.front.y != 0));
    final bool dig = _shapes && (joinsUp || spot.stand == StructureStand.buried);
    final Map<String, Map<int, int>> layers = <String, Map<int, int>>{};
    final Set<String> caps = <String>{for (final PoolElement end in doors.ends) end.id};
    final List<int> counts = <int>[];
    int reach = 0;
    for (final StructureGrowth growth in samples) {
      final List<GrownPiece> pieces = _outer(growth);
      counts.add(pieces.where((GrownPiece piece) => !(piece.closes && caps.contains(piece.element.id))).length);
      final GrownPiece first = pieces.first;
      final int middleX = (first.box.min.x + first.box.max.x) ~/ 2, middleZ = (first.box.min.z + first.box.max.z) ~/ 2;
      for (final GrownPiece piece in pieces) {
        reach = <int>[
          reach, piece.box.max.x - middleX, middleX - piece.box.min.x, piece.box.max.z - middleZ, middleZ - piece.box.min.z,
        ].reduce(math.max);
        final int deep = spot.floor - piece.box.min.y;
        final Map<int, int> own = layers[piece.element.id] ??= <int, int>{};
        own[deep] = (own[deep] ?? 0) + 1;
      }
    }
    int usual(PoolElement piece) {
      final Map<int, int> own = layers[piece.id] ?? const <int, int>{};
      return own.isEmpty ? 0 : (own.keys.toList()..sort((int a, int b) => own[b]! != own[a]! ? own[b]! - own[a]! : a - b)).first;
    }

    final Map<String, List<String>> saved = <String, List<String>>{};
    List<Json> entries(List<PoolElement> pieces) => <Json>[
      for (final PoolElement piece in pieces)
        if (saved[piece.id] ??= _savePiece(piece, dig) case final List<String> place when place.isNotEmpty)
          <String, dynamic>{
            'place': place,
            if (pieces.length > 1) ...?_weight(piece.weight),
            if (piece.most > 0) 'max': piece.most,
            if (piece.follows) ...const <String, dynamic>{'sink': 1, 'followGround': true} else if (_sink(usual(piece)) case final int sink when sink > 0) 'sink': sink,
          },
    ];
    _write(<String, dynamic>{
      'assembly': <String, dynamic>{
        'start': entries(doors.starts),
        'pieces': entries(doors.goingOn),
        if (doors.ends.isNotEmpty) 'caps': entries(doors.ends),
        'count': _count(counts),
        ..._ground(joinsUp: joinsUp),
        if (dig) 'dig': true,
      },
    }, reach);
    return spot.entries;
  }

  /// Iris draws evenly between two numbers, so they lie equally far from the average.
  static List<int> _count(List<int> counts) {
    counts.sort();
    final int usual = (counts.reduce((int a, int b) => a + b) / counts.length).round(), tenth = counts.length ~/ 10;
    final int more = math.max(0, math.min(usual - counts[tenth], counts[counts.length - 1 - tenth] - usual));
    final int highest = IrisAssemblyLayout.countRange.max.toInt();
    return <int>[math.min(usual - more, highest), math.min(usual + more, highest)];
  }

  List<String> _savePiece(PoolElement piece, bool dig) {
    final List<BakedObject> objects = _variants(
      piece.id, 4, (math.Random random) => furnishElement(structure, piece, random, aliases: aliases, turn: doors.turnOf(piece)).pieces,
      air: (_) => !dig && !piece.follows, whole: true);
    return _save(piece.id, piece.parts.first.key, objects, ways: doors.of(piece));
  }

  void _noteWhatIsMissing() {
    if (bake.lost.isNotEmpty) notes.add('Without these entities: ${_some(bake.lost)}');
    if (bake.unset.isNotEmpty) notes.add('Iris has no setting for these of its creatures: ${(bake.unset.toList()..sort()).join(', ')}');
    if (bake.oversized.isNotEmpty) notes.add('Without the settings of blocks that have too many: ${_some(bake.oversized)}');
    final Set<String> features = <String>{
      for (final StructurePool pool in structure.pools(aliases))
        for (final PoolElement element in pool.elements) ?element.feature,
    };
    final Set<String> left = <String>{for (final StructureGrowth growth in samples) ...growth.leftOut.keys};
    if (left.any(features.contains)) notes.add('Without the features in it: ${_some(left.where(features.contains))}');
    if (left.any((String name) => !features.contains(name))) {
      notes.add("Without Minecraft's own pieces: ${_some(left.where((String name) => !features.contains(name)))}");
    }
    final Iterable<TemplateRules> used = <TemplateRules>{for (final PoolElement element in elements.values) for (final ElementPart part in element.parts) bake.rules(part)};
    if (used.any((TemplateRules rules) => rules.asksLand)) notes.add('Blocks that the mod changes by the land around them stay as saved');
    final Set<String> starts = <String>{for (final PoolElement start in doors.starts) start.id};
    if (elements.values.any((PoolElement element) => element.asksCorners && (_corners == null || !starts.contains(element.id)))) {
      notes.add('Where the original asks for rock or a cave at its corners, this one does not');
    }
    final Set<String> code = <String>{for (final TemplateRules rules in used) ...rules.code};
    if (code.isNotEmpty) notes.add('Without what these processors change: ${_some(code)}');
    if (namespaceOf(fullId(structure.type)) != 'minecraft') notes.add('What the code of ${structure.type} adds is missing');
    final Set<String> creatures = <String>{
      if (asJson(structure.json['spawn_overrides']) case final Json overrides)
        for (final Object? each in overrides.values)
          for (final Object? spawn in asList(asJson(each)?['spawns']))
            if (asJson(spawn)?['type'] case final String type) fullId(type),
    };
    if (creatures.isNotEmpty) notes.add('These creatures do not spawn in it: ${_some(creatures)}');
  }

  /// The first few of [names].
  static String _some(Iterable<String> names) {
    final List<String> all = names.toSet().toList()..sort();
    return all.length <= 5 ? all.join(', ') : '${all.take(4).join(', ')} and ${all.length - 4} more';
  }
}
