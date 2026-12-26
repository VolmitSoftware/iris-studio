import 'dart:typed_data';

import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/mod_captured.dart';
import 'package:iris_studio/mod_climate.dart';
import 'package:iris_studio/mod_content.dart';
import 'package:iris_studio/mod_ground.dart';
import 'package:iris_studio/mod_ground_land.dart';
import 'package:iris_studio/mod_jar.dart';
import 'package:iris_studio/vanilla_land.dart';
import 'package:iris_studio/zip.dart';
import 'package:test/test.dart';

import 'ground_fixture.dart';

const String _over = 'minecraft:overworld', _deep = 'minecraft:the_nether';

Json _loss(String part, {String type = 'mod.Code', String mod = 'mod', String reason = 'no codec'}) => <String, dynamic>{
  'part': part, 'class': type, 'mod': mod, 'reason': reason, 'ground': true, //
};
const Map<String, List<String>> _homes = <String, List<String>>{
  _over: <String>['minecraft:plains', 'mod:grove', 'terrablender:deferred_placeholder'],
  _deep: <String>['mod:ember'],
};
Json _list(Map<String, List<Json>> dimensions, {Map<String, List<String>> homes = _homes}) => <String, dynamic>{
  'digest': 'one',
  'format': 129,
  'dimensions': <Object>[
    for (final MapEntry<String, List<Json>>(:String key, :List<Json> value) in dimensions.entries)
      <String, dynamic>{'id': key, 'biomes': homes[key] ?? const <String>[], 'missing': value},
  ],
};

ModJar _jar(Map<String, Object> files) =>
    ModJar(id: 'mod', mods: const <ModContent>[], media: const <String, Uint8List>{}, data: bytesOf(files), archive: Uint8List(0));

/// A mod that places its biomes and lays their ground by code.
final ModJar _coded = _jar(<String, Object>{
  for (final String biome in <String>['grove', 'ember', 'lost']) 'data/mod/worldgen/biome/$biome.json': <String, dynamic>{'temperature': 1, 'downfall': 1},
});

final Json _rules = sequence(<Object>[
  when(isBiome(<String>['mod:ember', 'mod:grove', 'mod:lost']), when(depth(0), blockRule('mod:moss'))),
  when(depth(0), blockRule('minecraft:grass_block')),
]);

Json _box(String biome) => <String, dynamic>{
  'biome': biome,
  'parameters': <String, dynamic>{
    for (final String each in <String>['temperature', 'humidity', 'continentalness', 'erosion', 'weirdness', 'depth', 'offset']) each: 0,
  },
};

/// The overworld with a region of the mod, and biome files of everything that its rules name.
Map<String, Object> _overworld() => <String, Object>{
  ...groundPack(_rules, source: <String, dynamic>{'type': 'minecraft:multi_noise', 'biomes': <Object>[_box('minecraft:plains')]}),
  'data/minecraft/iris/biome_placement/overworld.json': <String, dynamic>{
    'regions': <String, dynamic>{
      'size': 3,
      'list': <Object>[
        <String, dynamic>{'name': _over, 'weight': 3},
        <String, dynamic>{'name': 'mod:land', 'weight': 1, 'biomes': <Object>[_box('mod:grove')]},
      ],
    },
  },
  for (final String biome in <String>['mod/worldgen/biome/ember', 'mod/worldgen/biome/grove', 'mod/worldgen/biome/lost', 'minecraft/worldgen/biome/plains'])
    'data/$biome.json': <String, dynamic>{'temperature': 1, 'downfall': 1},
};

Map<String, Object> _nether() => <String, Object>{
  'data/minecraft/dimension/the_nether.json': <String, dynamic>{
    'type': _deep,
    'generator': <String, dynamic>{
      'type': 'minecraft:noise',
      'settings': 'minecraft:nether',
      'biome_source': <String, dynamic>{'type': 'minecraft:multi_noise', 'biomes': <Object>[_box('mod:ember')]},
    },
  },
  'data/minecraft/worldgen/noise_settings/nether.json': <String, dynamic>{
    ...groundPack(when(depth(0), blockRule('mod:ash')))['data/minecraft/worldgen/noise_settings/overworld.json']! as Json,
    'default_block': 'minecraft:netherrack',
  },
};

CapturedLand _land({List<Json> over = const <Json>[], List<Json> deep = const <Json>[], Map<String, List<String>> homes = _homes}) => CapturedLand(
  _list(<String, List<Json>>{_over: over, _deep: deep}, homes: homes),
  <String, Uint8List>{_over: writeZip(bytesOf(_overworld())), _deep: writeZip(bytesOf(_nether()))},
);

ModGround _ground(String biome, CapturedLand? server) =>
    groundOf(groundLandOf(_coded, null, biome, server: server), groundBiome(biome), GroundPlace.land, folder: 'x');
String _top(ModGround ground) => '${(((ground.settings['layers']! as List<Object?>).first! as Json)['palette']! as List<Object?>).map((Object? each) => (each! as Json)['block'])}';

void main() {
  test('a server says which dimensions it can hand over', () {
    expect(
      CapturedLand.dimensionsIn(_list(<String, List<Json>>{_over: <Json>[_loss('generator')], 'mod:far/moon': <Json>[], 'mod:huge': <Json>[_loss('archive', type: '', mod: '')]})),
      <String>[_over, 'mod:far/moon'],
    );
    for (final Json broken in <Json>[
      const <String, dynamic>{},
      _list(<String, List<Json>>{'../up': <Json>[]}),
      <String, dynamic>{..._list(const <String, List<Json>>{}), 'dimensions': const <Object>[3]},
      _list(<String, List<Json>>{_over: <Json>[<String, dynamic>{'part': 4}]}),
      <String, dynamic>{..._list(const <String, List<Json>>{}), 'dimensions': <Object>[<String, dynamic>{'id': _over, 'missing': const <Object>[]}]},
    ]) {
      expect(() => CapturedLand.dimensionsIn(broken), throwsFormatException);
    }
  });

  test('ground that a mod lays by code comes from the server', () {
    expect(_ground('mod:grove', null).state, GroundState.unknown);
    final ModGround ground = _ground('mod:grove', _land());
    expect(ground.state, GroundState.whole);
    expect(_top(ground), '(mod:moss)');
  });

  test('a biome belongs where it is placed, not where a rule names it', () {
    final GroundLand land = groundLandOf(_coded, null, 'mod:ember', server: _land())!;
    expect(land.key, _deep);
    expect(_top(_ground('mod:ember', _land())), '(mod:ash)');
  });

  test('a biome that code places belongs to the dimension that has it', () {
    final CapturedLand server = _land(
      over: <Json>[_loss('biome_source')],
      homes: <String, List<String>>{..._homes, _over: <String>[..._homes[_over]!, 'mod:lost']},
    );
    expect(groundLandOf(_coded, null, 'mod:lost', server: server)!.key, _over);
    expect(_ground('mod:lost', server).state, GroundState.whole);
    expect(server.climates()['mod:lost'], isNull);
  });

  test('rules that the server cannot write are named', () {
    final ModGround ground = _ground('mod:grove', _land(over: <Json>[_loss('worldgen/noise_settings/minecraft:overworld'), _loss('worldgen/feature/mod:tree')]));
    expect(ground.state, GroundState.partly);
    expect(ground.notes, <String>['Part of its dimension is code of mod and left out']);
    expect(_ground('mod:grove', _land(over: <Json>[_loss('worldgen/material_rule', type: 'game.a.Rule', mod: '')])).notes.single, contains('code of Rule'));
    // Rules of another dimension do not matter here.
    expect(_ground('mod:ember', _land(over: <Json>[_loss('worldgen/noise_settings')])).state, GroundState.whole);
  });

  test('a dimension without its settings leaves the ground to the jar', () {
    final CapturedLand server = CapturedLand(
      _list(<String, List<Json>>{_over: <Json>[_loss('generator')]}),
      <String, Uint8List>{
        _over: writeZip(bytesOf(<String, Object>{'data/mod/worldgen/biome/grove.json': const <String, dynamic>{}})),
      },
    );
    expect(_ground('mod:grove', server).state, GroundState.unknown);
  });

  test('a server without the mod says nothing about it', () {
    final ModJar pack = _jar(<String, Object>{...groundPack(when(depth(0), blockRule('b:sand')), source: <String, dynamic>{'type': 'minecraft:fixed', 'biome': 'b:dune'}), 'data/b/worldgen/biome/dune.json': const <String, dynamic>{}});
    final GroundLand land = groundLandOf(pack, null, 'b:dune', server: _land())!;
    expect(_top(groundOf(land, groundBiome('b:dune'), GroundPlace.land, folder: 'x')), '(b:sand)');
    expect(_land().runs(pack.data), isFalse);
    expect(_land().runs(_coded.data), isTrue);
    expect(_land(homes: const <String, List<String>>{}).runs(_coded.data), isFalse);
  });

  test('files that only the jar has stay under those of the server', () {
    final Map<String, Object> over = _overworld();
    (over['data/minecraft/worldgen/noise_settings/overworld.json']! as Json)['material_rule'] = const <String, dynamic>{'type': 'lithostitched:reference', 'rules': 'mod:all'};
    final ModJar jar = _jar(<String, Object>{
      'data/mod/worldgen/biome/grove.json': const <String, dynamic>{},
      'data/mod/lithostitched/surface_rule/all.json': when(depth(0), blockRule('mod:peat')),
      // The server has put these among its own already.
      'data/mod/lithostitched/worldgen_modifier/rules.json': <String, dynamic>{
        'type': 'lithostitched:add_surface_rule', 'levels': <String>[_over], 'surface_rule': blockRule('mod:twice'), //
      },
    });
    final CapturedLand server = CapturedLand(_list(<String, List<Json>>{_over: const <Json>[]}), <String, Uint8List>{_over: writeZip(bytesOf(over))});
    final GroundLand land = groundLandOf(jar, VanillaLand.none, 'mod:grove', server: server)!;
    expect(_top(groundOf(land, groundBiome('mod:grove'), GroundPlace.land, folder: 'x')), '(mod:peat)');
  });

  test('regions of the server give a climate to biomes that code places', () {
    final Map<String, ModClimate> climates = _land().climates();
    expect(climates['mod:grove']!.share, closeTo(.25, .001));
    expect(climates['mod:grove']!.place, GroundPlace.land);
    expect(_land().climates(tags: <String, List<String>>{'mod:grove': <String>['#minecraft:is_beach']})['mod:grove']!.place, GroundPlace.shore);
    expect(climates['minecraft:plains']!.share, closeTo(.75, .001));
  });

  test('a damaged archive is refused', () {
    expect(() => CapturedLand(_list(<String, List<Json>>{_over: const <Json>[]}), <String, Uint8List>{_over: Uint8List(40)}).climates(), throwsFormatException);
  });
}
