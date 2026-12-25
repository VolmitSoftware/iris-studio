import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/mod_captured.dart';
import 'package:iris_studio/mod_climate.dart';
import 'package:iris_studio/mod_content.dart';
import 'package:iris_studio/mod_jar.dart';
import 'package:iris_studio/mod_kept_land.dart';
import 'package:iris_studio/mod_link.dart';
import 'package:iris_studio/mod_shelf.dart';
import 'package:iris_studio/mod_store.dart';
import 'package:iris_studio/pack.dart';
import 'package:test/test.dart';

ModContent _content(String id, {String version = '1', ModSource source = ModSource.jar}) => ModContent(
  id: id,
  name: '${id[0].toUpperCase()}${id.substring(1)}',
  version: version,
  source: source,
  blocks: <String, Map<String, List<String>>>{'$id:block': <String, List<String>>{}},
  items: const <String>[],
  entities: const <String>[],
  titles: const <String, String>{},
  land: ModLand.none,
);

/// The archive of a made-up jar is only its id and version.
ModJar _jar(String id, [String version = '1']) => ModJar(
  id: id,
  mods: <ModContent>[_content('aaa_lib'), _content(id, version: version)],
  media: <String, Uint8List>{'assets/$id/blockstates/block.json': Uint8List(1)},
  data: const <String, Uint8List>{},
  archive: utf8.encode('$id $version'),
);

ModJar _served(String id, {String version = '1', ModSource source = ModSource.server}) => ModJar(
  id: id,
  mods: <ModContent>[_content(id, version: version, source: source)],
  media: const <String, Uint8List>{},
  data: const <String, Uint8List>{},
  archive: utf8.encode('$id 1'),
  format: 129,
);

ModJar _datapack(String id) => ModJar(
  id: id,
  mods: <ModContent>[_content(id, version: '', source: ModSource.datapack)],
  media: const <String, Uint8List>{},
  data: const <String, Uint8List>{},
  archive: utf8.encode('$id datapack'),
);

final String _hash = 'a' * 64;

ServedFile _file(String id, {bool land = true, bool datapack = false}) => ServedFile(id: id, sha256: _hash, datapack: datapack, land: land);

ServerMod _offer(String id, {List<String>? spaces, String version = '1', bool datapack = false, String? hash}) => ServerMod(
  id: id, name: id, version: version, datapack: datapack, namespaces: spaces ?? <String>[id], size: 9, sha256: hash ?? _hash,
);

Future<ModJar> _read(Uint8List archive) async {
  final List<String> parts = utf8.decode(archive).split(' ');
  if (parts.length != 2) throw const FormatException('This is no archive.');
  return parts.last == 'datapack' ? _datapack(parts.first) : _jar(parts.first, parts.last);
}

class _Full extends MemoryMods {
  @override
  Future<bool> keep(String draft, StoredMod mod) async => false;
}

class _Refused extends MemoryMods {
  @override
  Future<bool> keep(String draft, StoredMod mod) async => throw StateError('A private window');
}

Pack _pack(String text) => Pack('p', <String, Uint8List>{'dimensions/p.json': utf8.encode(text)});

void main() {
  late MemoryMods store;
  ModShelf shelf([String draft = 'pack-1', ModStore? other]) => ModShelf(other ?? store, draft, _read);
  List<String> names(ModShelf shelf) => <String>[for (final ProjectMod mod in shelf.mods) mod.name];
  setUp(() => store = MemoryMods());

  test('a mod comes back with its project and with no other', () async {
    final ModShelf first = shelf();
    expect(await first.put(ProjectMod.of(_jar('create'))), isTrue);
    expect(await first.put(ProjectMod.of(_jar('adorn'))), isTrue);
    expect(names(first), <String>['Adorn', 'Create']);
    expect(first.at('create')!.main.id, 'create');
    expect(first.contents.map((ModContent mod) => mod.id), containsAll(<String>['create', 'adorn', 'aaa_lib']));
    expect(first.media.keys, hasLength(2));

    final ModShelf again = shelf();
    int changes = 0;
    expect(await again.open(() => changes++), isEmpty);
    expect(names(again), <String>['Adorn', 'Create']);
    expect(again.opening, isFalse);
    expect(changes, 3);
    final ModShelf other = shelf('pack-2');
    await other.open(() {});
    expect(other.mods, isEmpty);
  });

  test('a newer file takes the place of the old one', () async {
    final ModShelf mods = shelf();
    await mods.put(ProjectMod.of(_jar('create')));
    await mods.put(ProjectMod.of(_jar('create', '2')));
    expect(mods.mods.single.version, '2');
    expect((await store.load('pack-1')).single.key, 'create');
  });

  test('what a server said about a mod is stored with it', () async {
    final ModShelf mods = shelf();
    await mods.put(ProjectMod.of(_served('create', version: '9'), from: _file('create')));
    final ModShelf again = shelf();
    await again.open(() {});
    final ProjectMod create = again.mods.single;
    expect((create.version, create.source, create.jar.format), ('9', ModSource.server, 129));
    expect((create.from!.id, create.from!.sha256, create.from!.land, create.datapack), ('create', _hash, true, false));
  });

  test('stored data that cannot be read counts as absent', () async {
    await store.keep('pack-1', StoredMod('create', utf8.encode('create 1'), '{"mods":[{"id": 4}]}'));
    await store.keep('pack-1', StoredMod('ruined', utf8.encode('nothing')));
    await store.keep('pack-1', StoredMod('adorn', utf8.encode('adorn 1')));
    final ModShelf mods = shelf();
    expect(await mods.open(() {}), <String>['create', 'ruined']);
    expect(names(mods), <String>['Adorn']);
  });

  test('a mod works without storage', () async {
    for (final ModStore none in <ModStore>[_Full(), _Refused()]) {
      final ModShelf mods = shelf('pack-1', none);
      expect(await mods.put(ProjectMod.of(_jar('create'))), isFalse);
      expect(names(mods), <String>['Create']);
    }
  });

  test('undo brings a removed mod back and redo takes it away', () async {
    final ModShelf mods = shelf();
    final ProjectMod create = ProjectMod.of(_jar('create'));
    await mods.put(create);
    final History history = History(_pack('1'))..edit(_pack('2'));
    final Pack before = history.current, after = _pack('3');
    history.edit(after);
    mods.remove(create, before, after);
    expect(mods.mods, isEmpty);
    history.edit(_pack('4'));
    expect(mods.follow(history), isFalse);

    history.undo();
    expect(mods.follow(history), isFalse);
    history.undo();
    expect(mods.follow(history), isTrue);
    expect(names(mods), <String>['Create']);
    history.undo();
    expect(mods.follow(history), isFalse);
    history
      ..redo()
      ..redo();
    expect(mods.follow(history), isTrue);
    expect(mods.mods, isEmpty);
    await pumpEventQueue();
    expect(await store.load('pack-1'), isEmpty);

    history.undo();
    mods.follow(history);
    history.edit(_pack('5'));
    expect(mods.follow(history), isFalse);
    expect(names(mods), <String>['Create']);
    await pumpEventQueue();
    expect(await store.load('pack-1'), hasLength(1));
  });

  test('undo finds the mod after another program changed a file', () async {
    final ModShelf mods = shelf();
    final ProjectMod create = ProjectMod.of(_jar('create'));
    await mods.put(create);
    History history = History(_pack('1'))..edit(_pack('2'));
    mods.remove(create, history.versions.first, history.current);
    final (History next, Map<Pack, Pack> moved) = history.adopt(<String, Uint8List?>{'a.json': Uint8List(2)});
    history = next..undo();
    mods.carry(moved);
    expect(mods.follow(history), isTrue);
    expect(names(mods), <String>['Create']);
  });

  test('a draft with a new id takes its mods along', () async {
    final ModShelf mods = shelf();
    await mods.put(ProjectMod.of(_jar('create')));
    expect(await mods.move('pack-2'), isTrue);
    expect(await store.load('pack-1'), hasLength(1));
    expect(await store.load('pack-2'), hasLength(1));
  });

  test('a duplicate gets the mods of the project it comes from', () async {
    final ModShelf mods = shelf();
    await mods.put(ProjectMod.of(_jar('create')));
    mods.at('create')!.built[(ModPart.structure, 'create:mill')] = const Built(<String>['No wheel'], <String>[]);
    await mods.keepBuilt(mods.at('create')!, (_, _) => true);
    final ModShelf copy = shelf('pack-2');
    expect(await store.copy('pack-1', 'pack-2'), isTrue);
    await copy.open(() {});
    expect(names(copy), <String>['Create']);
    expect(copy.at('create')!.built.values.single.notes, <String>['No wheel']);
    expect(await store.load('pack-1'), hasLength(1));
  });

  group('a server offers', () {
    List<(String, String?)> offered(List<ServerMod> mods, List<ProjectMod> have, {bool land = true}) => <(String, String?)>[
      for (final (ServerMod mod, ProjectMod? old) in offers(
        ServerMods(129, mods, land ? const <String, dynamic>{'biomes': <Object>[]} : const <String, dynamic>{}),
        have,
      ))
        (mod.id, old?.key),
    ];
    final ServerMod create = _offer('create'), pack = _offer('terralith_2', spaces: <String>['terralith'], version: '', datapack: true);

    test('what the project does not have', () {
      expect(offered(<ServerMod>[create, pack], const <ProjectMod>[]), <(String, String?)>[('create', null), ('terralith_2', null)]);
      expect(offered(<ServerMod>[_offer('library', spaces: const <String>[])], const <ProjectMod>[]), isEmpty);
    });

    test('its file when the project has another version from somewhere else', () {
      expect(offered(<ServerMod>[create], <ProjectMod>[ProjectMod.of(_jar('create', '2'))]), <(String, String?)>[('create', 'create')]);
      expect(offered(<ServerMod>[create], <ProjectMod>[ProjectMod.of(_jar('create'))]), isEmpty);
    });

    test('a file again once it changed there', () {
      final ProjectMod same = ProjectMod.of(_served('create', version: 'other'), from: _file('create'));
      expect(offered(<ServerMod>[create], <ProjectMod>[same]), isEmpty);
      expect(offered(<ServerMod>[_offer('create', hash: 'b' * 64)], <ProjectMod>[same]), <(String, String?)>[('create', 'create')]);
      final ProjectMod old = ProjectMod.of(_served('terralith', source: ModSource.server), from: _file('terralith_2', datapack: true));
      expect(offered(<ServerMod>[pack], <ProjectMod>[old]), isEmpty);
      expect(offered(<ServerMod>[_offer('terralith_2', version: '', datapack: true, hash: 'b' * 64)], <ProjectMod>[old]),
          <(String, String?)>[('terralith_2', 'terralith.datapack')]);
    });

    test('a file again once the server knows its land', () {
      final ProjectMod early = ProjectMod.of(_served('create'), from: _file('create', land: false));
      expect(offered(<ServerMod>[create], <ProjectMod>[early], land: false), isEmpty);
      expect(offered(<ServerMod>[create], <ProjectMod>[early]), <(String, String?)>[('create', 'create')]);
    });

    test('a datapack that has the namespace of a mod in the project', () {
      final ServerMod changes = _offer('create_fixes', spaces: <String>['create'], version: '', datapack: true);
      expect(offered(<ServerMod>[changes], <ProjectMod>[ProjectMod.of(_jar('create'))]), <(String, String?)>[('create_fixes', null)]);
    });
  });

  group('the land of a server', () {
    KeptLand land(String digest) => KeptLand(
      CapturedLand(<String, dynamic>{'digest': digest * 64, 'dimensions': <Object>[]}, <String, Uint8List>{
        'minecraft:overworld': utf8.encode('over $digest'), 'minecraft:the_end': utf8.encode('end'),
      }),
      <String, ModClimate>{'fern:marsh': const ModClimate(place: GroundPlace.shore, share: .02, usual: .03, beside: <String>['minecraft:swamp'])},
    );
    ModBiome biome(String key) => ModBiome(
      key: key, temperature: 1, downfall: 1, precipitation: true, tags: const <String>{}, features: const <List<String>>[], definition: const <String, dynamic>{},
    );
    ModJar jar(String id) => ModJar(
      id: id,
      mods: <ModContent>[ModContent(
        id: id, name: id, version: '1', source: ModSource.server,
        blocks: const <String, Map<String, List<String>>>{}, items: const <String>[], entities: const <String>[], titles: const <String, String>{},
        land: ModLand(
          biomes: <String, ModBiome>{for (final String key in <String>['$id:marsh', '$id:dune']) key: biome(key)},
          features: const <String, ModFeature>{}, structures: const <String, ModStructure>{}, blockTags: const <String, List<String>>{},
        ),
      )],
      media: const <String, Uint8List>{}, data: const <String, Uint8List>{}, archive: utf8.encode('$id 1'),
    );
    ProjectMod mod(String id, [KeptLand? land]) => ProjectMod.of(jar(id), from: _file(id), land: land);
    Future<List<String>> keys() async => <String>[for (final StoredMod each in await store.load('pack-1')) each.key];
    final String a = '_land.${'a' * 32}', b = '_land.${'b' * 32}';

    test('is stored once for the mods that share it', () async {
      final ModShelf mods = shelf();
      final KeptLand one = land('a');
      expect(await mods.put(mod('fern', one)), isTrue);
      expect(await mods.put(mod('moss', one)), isTrue);
      await mods.put(mod('create'));
      expect(await keys(), <String>[a, 'create', 'fern', 'moss']);
      expect(mods.landOf(one.land.list), same(one));

      final ModShelf again = shelf();
      expect(await again.open(() {}), isEmpty);
      expect(names(again), <String>['create', 'fern', 'moss']);
      final ProjectMod fern = again.at('fern')!;
      expect(fern.jar.server!.list, one.land.list);
      expect(fern.jar.server!.archives.map((String id, Uint8List file) => MapEntry<String, String>(id, utf8.decode(file))),
          <String, String>{'minecraft:overworld': 'over a', 'minecraft:the_end': 'end'});
      expect(fern.main.land.biomes['fern:marsh']!.climate!.place, GroundPlace.shore);
      expect(fern.main.land.biomes['fern:dune']!.climate, isNull);
      expect(identical(again.at('moss')!.jar.server, fern.jar.server), isTrue);
      expect(again.at('create')!.jar.server, isNull);
      expect(again.landOf(one.land.list), isNotNull);
      expect(again.landOf(land('b').land.list), isNull);
    });

    test('goes with the last mod that has it and comes back with an undo', () async {
      final ModShelf mods = shelf();
      final KeptLand one = land('a');
      await mods.put(mod('fern', one));
      await mods.put(mod('moss', one));
      final Pack first = _pack('{}'), second = first.edit(<String, Uint8List?>{}), third = second.edit(<String, Uint8List?>{});
      final History history = History(first)..edit(second);
      mods.remove(mods.at('fern')!, first, second);
      await pumpEventQueue();
      expect(await keys(), <String>[a, 'moss']);
      history.edit(third);
      mods.remove(mods.at('moss')!, second, third);
      await pumpEventQueue();
      expect(await keys(), isEmpty);
      history.undo();
      expect(mods.follow(history), isTrue);
      await pumpEventQueue();
      expect(await keys(), <String>[a, 'moss']);
    });

    test('is replaced with an update, and moves and copies with the draft', () async {
      final ModShelf mods = shelf();
      await mods.put(mod('fern', land('a')));
      await mods.put(mod('fern', land('b')));
      await pumpEventQueue();
      expect(await keys(), <String>[b, 'fern']);
      expect(await mods.move('pack-5'), isTrue);
      expect(await store.load('pack-5'), hasLength(2));
      final ModShelf copy = shelf('pack-6');
      expect(await store.copy('pack-5', 'pack-6'), isTrue);
      await copy.open(() {});
      expect(copy.at('fern')!.jar.server, isNotNull);
    });

    test('is asked for again when it is damaged', () async {
      final ModShelf mods = shelf();
      await mods.put(mod('fern', land('a')));
      await store.keep('pack-1', StoredMod(a, Uint8List(3), '{"list":{}}'));
      final ModShelf again = shelf();
      expect(await again.open(() {}), isEmpty);
      expect(again.at('fern')!.jar.server, isNull);
    });

    test('is a reason to offer a mod with biomes again', () {
      List<String> offered(ProjectMod mod) => <String>[
        for (final (ServerMod, ProjectMod?) each in offers(ServerMods(129, <ServerMod>[_offer('fern')], const <String, dynamic>{'biomes': <Object>[]}), <ProjectMod>[mod]))
          each.$1.id,
      ];
      expect(offered(mod('fern')), <String>['fern']);
      expect(offered(mod('fern', land('a'))), isEmpty);
      // The same version from a file, which cannot tell where its biomes lie.
      expect(offered(ProjectMod.of(jar('fern'))), <String>['fern']);
      expect(offered(ProjectMod.of(land('a').under(ModJar(
        id: 'fern',
        mods: <ModContent>[_content('fern')],
        media: const <String, Uint8List>{}, data: const <String, Uint8List>{}, archive: Uint8List(0),
      )))), isEmpty);
    });
  });

  test('a datapack and a mod with one namespace stay apart', () async {
    final ModShelf mods = shelf();
    await mods.put(ProjectMod.of(_jar('create')));
    await mods.put(ProjectMod.of(_datapack('create'), file: 'Create Fixes 1.2.zip'));
    expect(mods.mods.map((ProjectMod mod) => (mod.key, mod.datapack)), <(String, bool)>[('create', false), ('create.datapack', true)]);
  });

  test('datapacks that only change Minecraft have the name of their file', () async {
    final ModShelf mods = shelf();
    await mods.put(ProjectMod.of(_datapack('minecraft'), file: 'Better Rivers v1.4 [26.1].zip'));
    await mods.put(ProjectMod.of(_datapack('minecraft'), file: 'nether-heights_2.0.zip'));
    await mods.put(ProjectMod.of(_datapack('minecraft'), from: _file('flat_sea', datapack: true)));
    expect(names(mods), <String>['Better rivers', 'Flat sea', 'Nether heights']);
    final ModShelf again = shelf();
    await again.open(() {});
    expect(names(again), <String>['Better rivers', 'Flat sea', 'Nether heights']);
    expect(again.mods.every((ProjectMod mod) => mod.datapack), isTrue);
  });

  test('only a datapack or a server knows that nothing places a feature by itself', () {
    ModFeature ore(String key, List<String> biomes) => ModFeature(
      key: key, type: 'minecraft:ore', config: const <String, dynamic>{}, placement: const <Json>[],
      kind: ModFeatureKind.ore, biomes: biomes, blocks: const <String>[],
    );
    ModContent content(ModSource source) => ModContent(
      id: 'tin', name: 'Tin', version: '1', source: source,
      blocks: const <String, Map<String, List<String>>>{}, items: const <String>[], entities: const <String>[],
      titles: const <String, String>{},
      land: ModLand(
        biomes: const <String, ModBiome>{},
        structures: const <String, ModStructure>{},
        blockTags: const <String, List<String>>{},
        features: <String, ModFeature>{'tin:loose': ore('tin:loose', const <String>[]), 'tin:ore': ore('tin:ore', const <String>['tin:hills'])},
      ),
    );
    ProjectMod mod(ModSource source, {ServedFile? from}) => ProjectMod.of(
      ModJar(id: 'tin', mods: <ModContent>[content(source)], media: const <String, Uint8List>{}, data: const <String, Uint8List>{}, archive: Uint8List(0)),
      from: from,
    );
    bool nowhere(ProjectMod mod, String key) => mod.placesNowhere(mod.main, ModPart.feature, key);
    ServedFile served({required bool land}) => ServedFile(id: 'tin', sha256: '', datapack: false, land: land);
    // A mod can do it in its code.
    expect(nowhere(mod(ModSource.jar), 'tin:loose'), isFalse);
    expect(nowhere(mod(ModSource.server, from: served(land: false)), 'tin:loose'), isFalse);
    expect(nowhere(mod(ModSource.server, from: served(land: true)), 'tin:loose'), isTrue);
    expect(nowhere(mod(ModSource.datapack), 'tin:loose'), isTrue);
    expect(nowhere(mod(ModSource.datapack), 'tin:ore'), isFalse);
  });

  test('plugins show while their server is connected and are never stored', () async {
    final ModShelf mods = shelf();
    await mods.put(ProjectMod.of(_jar('create')));
    mods.plugins = <ModContent>[
      _content('nexo', source: ModSource.plugin),
      _content('create', version: '7', source: ModSource.plugin),
    ];
    expect(names(mods), <String>['Create', 'Nexo']);
    expect(mods.at('create')!.version, '1');
    mods.plugins = const <ModContent>[];
    expect(names(mods), <String>['Create']);
    expect(await store.load('pack-1'), hasLength(1));
  });

  group('what was built from a mod', () {
    const (ModPart, String) patch = (ModPart.feature, 'create:pumpkin_patch'), biome = (ModPart.biome, 'create:pumpkin_patch');
    const Built built = Built(<String>['No vines'], <String>['objects/create/patch.iob']);
    Future<List<Built?>> stored(ModShelf mods) async {
      await pumpEventQueue();
      final ModShelf again = shelf();
      await again.open(() {});
      return <Built?>[again.at('create')?.built[patch], again.at('create')?.built[biome]];
    }

    test('comes back with the project, by part and key', () async {
      final ModShelf mods = shelf();
      await mods.put(ProjectMod.of(_jar('create')));
      mods.at('create')!.built[patch] = built;
      expect(await mods.keepBuilt(mods.at('create')!, (ModPart part, String key) => true), isTrue);
      final [Built? feature, Built? land] = await stored(mods);
      expect(feature!.notes, <String>['No vines']);
      expect(feature.files, <String>['objects/create/patch.iob']);
      expect(land, isNull);
    });

    test('goes from the store when the pack no longer has it, and undo still finds it', () async {
      final ModShelf mods = shelf();
      await mods.put(ProjectMod.of(_jar('create')));
      final ProjectMod create = mods.at('create')!;
      create.built
        ..[patch] = built
        ..[biome] = built;
      await mods.keepBuilt(create, (ModPart part, String key) => part == ModPart.biome);
      final [Built? feature, Built? land] = await stored(mods);
      expect(feature, isNull);
      expect(land, isNotNull);
      expect(create.built[patch], isNotNull);
    });

    test('stays when a newer file takes the place of the mod', () async {
      final ModShelf mods = shelf();
      await mods.put(ProjectMod.of(_jar('create')));
      mods.at('create')!.built[patch] = built;
      await mods.keepBuilt(mods.at('create')!, (_, _) => true);
      await mods.put(ProjectMod.of(_jar('create', '2')));
      expect(mods.at('create')!.built[patch], isNotNull);
      expect((await stored(mods)).first, isNotNull);
    });

    test('goes with the mod and comes back with it', () async {
      final ModShelf mods = shelf();
      final ProjectMod create = ProjectMod.of(_jar('create'));
      await mods.put(create);
      create.built[patch] = built;
      await mods.keepBuilt(create, (_, _) => true);
      final History history = History(_pack('1'))..edit(_pack('2'));
      mods.remove(create, history.versions.first, history.current);
      expect(await stored(mods), <Built?>[null, null]);
      history.undo();
      mods.follow(history);
      expect((await stored(mods)).first, isNotNull);
    });

    test('counts as absent when it cannot be read', () async {
      await store.keep('pack-1', ProjectMod.of(_jar('create')).stored!);
      await store.keepBuilt('pack-1', 'create', '[{"part":"moon"}]');
      final ModShelf mods = shelf();
      expect(await mods.open(() {}), isEmpty);
      expect(mods.at('create')!.built, isEmpty);
    });
  });

  test('a key is a safe file name', () {
    expect(StoredMod.keyOf('create'), 'create');
    expect(StoredMod.keyOf('file/Terralith 2.zip'), 'file_terralith_2.zip');
    expect(StoredMod.keyOf('../x'), '_.._x');
    expect(StoredMod.keyOf(''), '_');
    expect(StoredMod.keyOf('x' * 90), hasLength(64));
    expect(() => StoredMod('../x', Uint8List(0)), throwsArgumentError);
  });
}
