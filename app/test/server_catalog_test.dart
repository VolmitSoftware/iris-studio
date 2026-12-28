import 'dart:convert';
import 'dart:typed_data';

import 'package:iris_studio/iris_data.dart';
import 'package:iris_studio/mod_link.dart';
import 'package:iris_studio/server/server_files.dart';
import 'package:iris_studio/server/server_hub.dart';
import 'package:iris_studio/server/transport.dart';
import 'package:iris_studio/server_catalog.dart';
import 'package:test/test.dart';

import 'server_fake.dart';
import 'server_iris.dart';

Map<String, Object?> _catalog(String digest) => <String, Object?>{
  'version': '0.0.1',
  'minecraft': '26.4',
  'digest': digest,
  'registries': <String, Object?>{
    'item': <String>['craft:$digest'],
    'block': <String, Object?>{
      'craft:lamp': <String, Object?>{
        'lit': <String>['true', 'false'],
      },
    },
  },
  'providers': <String, Object?>{
    'special-entity': <String>[],
    'terrain-transform': <String, Object?>{},
  },
  'incompleteBlocks': <String>[],
};

void main() {
  late MemoryIris iris;
  late ServerHub hub;
  late ServerFiles files;
  late List<String?> used;
  late Map<String, String> stored;
  late ServerCatalog catalog;

  ServerCatalog reader() => ServerCatalog(
    (LiveCatalog? next) => used.add(next?.digest),
    (String key) async => stored[key],
    (String key, String value) async => stored[key] = value,
  );

  setUp(() {
    iris = MemoryIris(<String, Map<String, Uint8List>>{});
    iris.documents['catalog'] = _catalog('one');
    hub = pairedHub(iris);
    addTearDown(hub.dispose);
    files = ServerFiles(hub, bothPaths.id);
    used = <String?>[];
    stored = <String, String>{};
    catalog = reader();
  });

  Future<void> online() async {
    hub.keep(<String>{bothPaths.id});
    expect(await until(() => files.online), isTrue);
  }

  int asked() => iris.network.sent
      .where(
        ((ConnectionPath, ApiRequest) sent) =>
            sent.$2.path.startsWith(ServerFiles.catalog),
      )
      .length;

  test('the ids arrive after the project is open', () async {
    await online();
    catalog.follow(files);
    expect(used, isEmpty);
    expect(await until(() => used.isNotEmpty), isTrue);
    expect(used, <String?>['one']);
  });

  test('the ids of another server or of none replace them', () async {
    await online();
    catalog.follow(files);
    await until(() => used.isNotEmpty);
    catalog.follow(null);
    expect(used, <String?>['one', null]);
  });

  test('a read that ends after the project does nothing', () async {
    await online();
    catalog
      ..follow(files)
      ..follow(null);
    await settle();
    await settle();
    expect(used, isEmpty);
  });

  test('ids that are the same are not sent and not used again', () async {
    await online();
    catalog.follow(files);
    await until(() => used.isNotEmpty);
    await catalog.refresh();
    expect(used, <String?>['one']);
    expect(iris.network.sent.last.$2.path, contains('?have='));
    iris.documents['catalog'] = _catalog('two');
    await catalog.refresh();
    expect(used, <String?>['one', 'two']);
  });

  test('a server that is back is asked once, also after it was forgotten', () async {
    await online();
    catalog.follow(files);
    await until(() => used.isNotEmpty);
    catalog.answers(files);
    expect(await until(() => asked() == 2), isTrue);
    await settle();
    catalog
      ..follow(null)
      ..answers(ServerFiles(hub, bothPaths.id));
    expect(await until(() => used.length == 3), isTrue);
    await settle();
    expect(used, <String?>['one', null, 'one']);
    expect(asked(), 3);
  });

  test('a land that Iris cannot read is told in words', () async {
    await online();
    final Matcher told = throwsA(
      isA<FormatException>().having(
        (FormatException error) => error.message,
        'message',
        'Iris cannot read the land of this server.',
      ),
    );
    await expectLater(files.land(), told);
    await expectLater(files.landFiles('minecraft:overworld'), told);
  });

  test('ids that cannot be read change nothing', () async {
    await online();
    iris.documents['catalog'] = <String, Object?>{'version': 3};
    catalog.follow(files);
    await until(() => asked() > 0);
    await settle();
    expect(used, isEmpty);
  });

  test('the ids of the last session count without the server', () async {
    await online();
    catalog.follow(files);
    await until(() => stored.isNotEmpty);
    final MemoryIris away = MemoryIris(<String, Map<String, Uint8List>>{});
    final ServerHub later = pairedHub(away);
    addTearDown(later.dispose);
    used.clear();
    reader().follow(ServerFiles(later, bothPaths.id));
    expect(await until(() => used.isNotEmpty), isTrue);
    expect(used, <String?>['one']);
    expect(away.network.sent, isEmpty);
  });

  test('the mods and the land come as lists and archives', () async {
    await online();
    iris.documents['mods'] = <String, Object?>{
      'format': 110,
      'worldgen': <String, Object?>{},
      'mods': <Object?>[
        <String, Object?>{
          'id': 'sails',
          'kind': 'mod',
          'name': 'Sails',
          'version': '1.2',
          'namespaces': <String>['sails'],
          'size': 12,
          'sha256': hashOf(<int>[1]),
        },
      ],
    };
    iris.documents['land'] = <String, Object?>{
      'digest': hashOf(<int>[2]),
    };
    iris.archives['sails'] = Uint8List.fromList(utf8.encode('the archive'));
    final ServerMods mods = await files.mods();
    expect(mods.mods.single.name, 'Sails');
    expect(utf8.decode(await files.modFiles(mods.mods.single)), 'the archive');
    expect((await files.land())['digest'], hashOf(<int>[2]));
    iris.documents['land'] = <String, Object?>{'digest': 'no'};
    await expectLater(files.land(), throwsFormatException);
  });

  test('a server that does not answer is named and not waited for', () async {
    await expectLater(
      files.mods(),
      throwsA(
        isA<FormatException>().having(
          (FormatException error) => error.message,
          'message',
          'Twin Peaks not reachable',
        ),
      ),
    );
  });

  test('the list of linked drafts survives being written down', () {
    const Map<String, LinkedDraft> drafts = <String, LinkedDraft>{
      'pack-1': LinkedDraft(
        server: fakeFingerprint,
        pack: 'pine-coast',
        name: 'Twin Peaks',
        changed: true,
      ),
    };
    expect(LinkedDraft.read(LinkedDraft.encode(drafts)), drafts);
    expect(LinkedDraft.read(null), isEmpty);
    expect(LinkedDraft.read('{'), isEmpty);
    expect(drafts['pack-1']!.id, bothPaths.id);
  });
}
