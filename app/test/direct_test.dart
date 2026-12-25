import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:iris_studio/atlas.dart' show Json;
import 'package:iris_studio/direct.dart';
import 'package:iris_studio/iris_data.dart';
import 'package:iris_studio/iris_release.dart';
import 'package:iris_studio/mod_link.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/revisions.dart';
import 'package:test/test.dart';

void main() {
  final key = List<int>.generate(32, (i) => i);
  final raw = base64Url.encode(key).replaceAll('=', '');
  final fingerprint = 'sha256:${sha256.convert(key)}';
  final expiry = DateTime.now()
      .toUtc()
      .add(const Duration(minutes: 10))
      .toIso8601String();
  const tokenId = 'tok_abcdefgh';
  const address = 'http://127.0.0.1:1234';
  StudioCode code([Map<String, dynamic> overrides = const {}]) {
    final json = jsonEncode({
      'v': 1,
      'directUrl': address,
      'scopes': ['read'],
      'folders': ['demo'],
      'serverKey': raw,
      'secret': raw,
      'tokenId': tokenId,
      'fingerprint': fingerprint,
      'expiresAt': expiry,
      ...overrides,
    });
    return StudioCode.parse(
      'IRS1.${base64Url.encode(utf8.encode(json)).replaceAll('=', '')}',
    );
  }

  const dimension = 'dimensions/demo.json';
  final base = Pack('demo', {
    dimension: encodeDocument({'name': 'Demo'}),
  });
  final bytes = base.zip();
  final token = 'irs_$tokenId.$raw';
  DirectRequest request({
    String? revision,
    String? pack,
    String? identity,
    int status = 200,
    Object? version = irisVersion,
  }) => (uri, {body, bearer}) async {
    if (uri.path == '/iris/v1/pair') {
      expect(uri.origin, address);
      expect(jsonDecode(body!), {'tokenId': tokenId, 'secret': raw});
      expect(bearer, isNull);
      return (
        status,
        jsonEncode({
          'token': token,
          'expiresAt': expiry,
          'pack': pack ?? 'demo',
          'fingerprint': identity ?? fingerprint,
          'version': ?version,
        }),
      );
    }
    expect(uri.toString(), '$address/iris/v1/project');
    expect(body, isNull);
    expect(bearer, token);
    return (
      200,
      jsonEncode({
        'archive': base64Encode(bytes),
        'revision': revision ?? sha256.convert(bytes).toString(),
        'pack': 'demo',
      }),
    );
  };
  test('validates direct endpoint, key and read grant', () {
    for (final bad in [
      {'directUrl': 'http://example.org'},
      {'directUrl': 'http://127.0.0.1:1234/path'},
      {'directUrl': 'https://user@example.org'},
      {'directUrl': 'https://example.org?code'},
      {'relayUrl': 'wss://example.org'},
      {
        'folders': ['../demo'],
      },
      {
        'folders': ['demo', 'other'],
      },
      {
        'scopes': ['admin'],
      },
      {
        'scopes': ['apply'],
      },
      {
        'scopes': ['read', 'read'],
      },
      {
        'scopes': ['read', 'pregen', 'admin'],
      },
      {'fingerprint': 'sha256:fake'},
      {'v': 2},
    ]) {
      expect(() => code(bad), throwsFormatException);
    }
  });
  test('accepts a remote server only over HTTPS', () {
    expect(
      code({'directUrl': 'https://iris.example.org:8443'}).address.host,
      'iris.example.org',
    );
    expect(
      () => code({'directUrl': 'http://192.0.2.7:8443'}),
      throwsFormatException,
    );
  });
  test('reads each grant from the code', () {
    for (final (scopes, writable, pregen) in [
      (['read'], false, false),
      (['read', 'apply'], true, false),
      (['read', 'pregen'], false, true),
      (['read', 'apply', 'pregen'], true, true),
    ]) {
      final link = code({'scopes': scopes});
      expect((link.writable, link.pregen), (writable, pregen));
    }
  });
  test('pregeneration control needs its own grant and names one job', () async {
    final grant = code({
      'scopes': ['read', 'pregen'],
    });
    await expectLater(grant.exchange(request()), throwsFormatException);
    final readOnly = await code().exchange(request());
    await expectLater(
      readOnly.control('job-1', PregenAction.pause),
      throwsFormatException,
    );
    var status = 200;
    final sent = <Object?>[];
    final session = await grant.exchange((uri, {body, bearer}) async {
      if (uri.path.endsWith('/pair')) {
        final result = await request()(uri, body: body, bearer: bearer);
        return (
          200,
          jsonEncode({...jsonDecode(result.$2) as Map, 'pregen': true}),
        );
      }
      expect(uri.toString(), '$address/iris/v1/pregen');
      expect(bearer, token);
      sent.add(jsonDecode(body!));
      return (
        status,
        jsonEncode({
          'pack': 'demo',
          'version': '4',
          'active': false,
          'studio': false,
          'busy': false,
          'pregen': {
            'generated': 1,
            'total': 4,
            'pending': 0,
            'failed': 0,
            'paused': true,
            'stopping': false,
            'eta': 0,
            'rate': 0,
            'job': 'job-1',
            'world': 'demo_world',
          },
        }),
      );
    });
    final after = await session.control('job-1', PregenAction.pause);
    expect(after.pregen!.paused, isTrue);
    expect(after.pregen!.job, 'job-1');
    expect(after.pregen!.world, 'demo_world');
    expect(sent.single, {'job': 'job-1', 'action': 'pause'});
    status = 409;
    await expectLater(
      session.control('job-1', PregenAction.cancel),
      throwsA(
        isA<FormatException>().having(
          (e) => e.message,
          'message',
          contains('no longer running'),
        ),
      ),
    );
  });
  test('expiry is checked before sending the code', () async {
    var called = false;
    await expectLater(
      code({'expiresAt': '2001-01-01T00:00:00Z'})
          .exchange((_, {body, bearer}) async {
            called = true;
            return (200, '{}');
          }),
      throwsFormatException,
    );
    expect(called, isFalse);
  });
  test('checks identity, pack, one-time grant and snapshot revision', () async {
    final link = code();
    for (final invalid in [
      request(pack: 'another'),
      request(identity: 'changed'),
      request(status: 410),
    ]) {
      await expectLater(link.exchange(invalid), throwsFormatException);
    }
    final invalid = await link.exchange(request(revision: 'invalid'));
    await expectLater(invalid.fetch(), throwsFormatException);
    final client = await link.exchange(request());
    final copy = await client.fetch();
    expect(copy.source.read(dimension), base.read(dimension));
    expect(copy.revision, sha256.convert(bytes).toString());
  });
  test('Apply requires a matching grant and verified readback', () async {
    final grant = code({
      'scopes': ['read', 'apply'],
    });
    await expectLater(grant.exchange(request()), throwsFormatException);
    final original = ServerCopy(base, sha256.convert(bytes).toString());
    final journal = RevisionJournal();
    final draft = base.write(dimension, {'name': 'New'});
    final readOnly = await code().exchange(request());
    await expectLater(
      readOnly.apply(original, draft, journal),
      throwsFormatException,
    );
    final next = draft.zip();
    final revision = sha256.convert(next).toString();
    var stale = false;
    Map<String, dynamic> reload = const <String, dynamic>{};
    final session = await grant.exchange((uri, {body, bearer}) async {
      if (uri.path.endsWith('/pair')) {
        final result = await request()(uri, body: body, bearer: bearer);
        return (
          200,
          jsonEncode({...jsonDecode(result.$2) as Map, 'apply': true}),
        );
      }
      expect(bearer, token);
      if (uri.path.endsWith('/apply')) {
        expect(jsonDecode(body!), {
          'revision': original.revision,
          'files': {dimension: base64Encode(draft.files[dimension]!)},
        });
        return (
          200,
          jsonEncode({
            'pack': 'demo',
            'backup': 'demo-123',
            'revision': revision,
            ...reload,
          }),
        );
      }
      if (stale) return request()(uri, bearer: bearer);
      return (
        200,
        jsonEncode({
          'pack': 'demo',
          'revision': revision,
          'archive': base64Encode(next),
        }),
      );
    });
    final Applied applied = await session.apply(original, draft, journal);
    expect(applied.backup, 'demo-123');
    expect(applied.copy.revision, revision);
    expect(applied.hotload, isNull);
    for (final List<String> errors in <List<String>>[
      <String>[],
      <String>['Studio pack update is invalid: no biome', 'The studio world is still reloading.'],
    ]) {
      reload = <String, dynamic>{'hotload': errors};
      expect((await session.apply(original, draft, journal)).hotload, errors);
    }
    for (final Object? unusable in <Object?>[null, 'no biome', true, <Object>[1], <Object?>['no biome', null]]) {
      reload = <String, dynamic>{'hotload': unusable};
      await expectLater(session.apply(original, draft, journal), throwsFormatException, reason: '$unusable');
    }
    reload = const <String, dynamic>{};
    stale = true;
    await expectLater(
      session.apply(original, draft, journal),
      throwsFormatException,
    );
  });
  test('a refused Apply says that a world is in the way, not Studio', () async {
    final StudioCode grant = code(<String, dynamic>{'scopes': <String>['read', 'apply']});
    final DirectSession session = await grant.exchange((Uri uri, {String? body, String? bearer}) async {
      if (uri.path.endsWith('/apply')) return (423, '{}');
      final (int status, String text) = await request()(uri, body: body, bearer: bearer);
      return (status, uri.path.endsWith('/pair') ? jsonEncode(<String, dynamic>{...jsonDecode(text) as Json, 'apply': true}) : text);
    });
    final ServerCopy copy = await session.fetch();
    await expectLater(
      session.apply(copy, copy.source.write(dimension, <String, dynamic>{'name': 'New'}), RevisionJournal()),
      throwsA(isA<FormatException>().having(
        (FormatException error) => error.message,
        'message',
        allOf(contains('running world'), isNot(contains('Studio'))),
      )),
    );
  });
  group('the Iris version of the server', () {
    /// A server that would take every change, so that only Studio can refuse.
    Future<(DirectSession, List<String>)> connect(Object? version) async {
      final List<String> asked = <String>[];
      final DirectSession session = await code(<String, dynamic>{
        'scopes': <String>['read', 'apply', 'pregen'],
      }).exchange((Uri uri, {String? body, String? bearer}) async {
        asked.add(uri.path);
        final (int status, String text) = await request(version: version)(
          uri.path.endsWith('/pair') ? uri : uri.resolve('/iris/v1/project'),
          body: uri.path.endsWith('/pair') ? body : null,
          bearer: bearer,
        );
        return switch (uri.path) {
          '/iris/v1/pair' => (
            status,
            jsonEncode(<String, dynamic>{...jsonDecode(text) as Json, 'apply': true, 'pregen': true}),
          ),
          '/iris/v1/project' => (status, text),
          '/iris/v1/pregen' || '/iris/v1/status' => (
            200,
            '{"pack":"demo","version":"1","active":false,"studio":false,"busy":false}',
          ),
          _ => (409, '{}'),
        };
      });
      return (session, asked..clear());
    }

    test('that equals Studio allows Apply', () async {
      final (DirectSession session, List<String> asked) = await connect(irisVersion);
      expect(session.version, irisVersion);
      expect(session.canApply, isTrue);
      expect(session.access, 'Apply and pregeneration control');
      final ServerCopy copy = await session.fetch();
      await expectLater(
        session.apply(copy, copy.source.write(dimension, <String, dynamic>{'name': 'New'}), RevisionJournal()),
        throwsFormatException,
      );
      expect(asked, <String>['/iris/v1/project', '/iris/v1/apply']);
    });

    for (final (String name, Object? version, String? kept) in <(String, Object?, String?)>[
      ('that differs', '0.0.1', '0.0.1'),
      ('that only starts the same', '$irisVersion-SNAPSHOT', '$irisVersion-SNAPSHOT'),
      ('that is missing', null, null),
      ('that is no text', 440, null),
      ('that is no version', '<b>$irisVersion</b>', null),
    ]) {
      test('$name leaves everything but Apply', () async {
        final (DirectSession session, List<String> asked) = await connect(version);
        expect(session.version, kept);
        expect(session.canApply, isFalse);
        expect(session.access, 'Pregeneration control');
        final ServerCopy copy = await session.fetch();
        await session.status();
        await session.control('job-1', PregenAction.pause);
        asked.clear();
        await expectLater(
          session.apply(copy, copy.source.write(dimension, <String, dynamic>{'name': 'New'}), RevisionJournal()),
          throwsFormatException,
        );
        expect(asked, isEmpty);
      });
    }
  });

  group('the catalog of the server', () {
    Json answer([Json changes = const <String, dynamic>{}]) => <String, dynamic>{
      'version': '0.0.1',
      'minecraft': '26.4',
      'digest': 'abc',
      'registries': <String, dynamic>{
        'block': <String, dynamic>{
          'craft:pillar': <String, dynamic>{
            'axis': <String>['x', 'y'],
          },
        },
        'item': <String>['craft:ruby'],
      },
      'providers': <String, dynamic>{
        'special-entity': <String>['mobs:king'],
        'terrain-transform': <String, dynamic>{
          'test:ridge': <String>['1'],
        },
      },
      'incompleteBlocks': <String>[],
      ...changes,
    };

    Future<LiveCatalog> read(int status, String text) async {
      final DirectSession session = await code().exchange((Uri uri, {String? body, String? bearer}) async {
        if (uri.path != '/iris/v1/catalog') return request(version: '0.0.1')(uri, body: body, bearer: bearer);
        expect(uri.toString(), '$address/iris/v1/catalog');
        expect(body, isNull);
        expect(bearer, token);
        return (status, text);
      });
      return session.catalog();
    }

    test('is read with a link that cannot write', () async {
      final LiveCatalog catalog = await read(200, jsonEncode(answer()));
      expect(catalog.registries.has('item', 'craft:ruby'), isTrue);
      expect(catalog.registries.states('craft:pillar'), <String, List<String>>{
        'axis': <String>['x', 'y'],
      });
      expect(catalog.specialEntities, <String>['mobs:king']);
    });

    for (final (String name, int status, String text) in <(String, int, String)>[
      ('refuses', 401, '{}'),
      ('cannot read its registries', 503, '{}'),
      ('sends no JSON', 200, 'Service unavailable'),
      ('sends a list', 200, '[]'),
      ('leaves the registries out', 200, '{"version":"1"}'),
      ('names items by number', 200, jsonEncode(answer(<String, dynamic>{
        'registries': <String, dynamic>{'item': <int>[1, 2]},
      }))),
      ('sends a registry as text', 200, jsonEncode(answer(<String, dynamic>{
        'registries': <String, dynamic>{'item': 'craft:ruby'},
      }))),
      ('sends a block without its properties', 200, jsonEncode(answer(<String, dynamic>{
        'registries': <String, dynamic>{
          'block': <String, dynamic>{'craft:pillar': <String>['axis']},
        },
      }))),
      ('names providers by number', 200, jsonEncode(answer(<String, dynamic>{
        'providers': <String, dynamic>{
          'special-entity': <int>[1],
          'terrain-transform': <String, dynamic>{},
        },
      }))),
      ('does not say which blocks are missing', 200, jsonEncode(answer()..remove('incompleteBlocks'))),
      ('names plugins by number', 200, jsonEncode(answer(<String, dynamic>{
        'incompleteBlocks': <int>[1],
      }))),
    ]) {
      test('fails cleanly when the server $name', () async {
        await expectLater(read(status, text), throwsFormatException);
      });
    }

    test('may be as large as a server with hundreds of mods needs', () {
      // Vanilla has 8,030 ids in 344,844 bytes.
      final int limit = directResponseLimit(Uri.parse('$address/iris/v1/catalog'));
      expect(limit, greaterThan(344844 * 60));
      expect(limit, lessThan(directResponseLimit(Uri.parse('$address/iris/v1/project'))));
    });
  });

  group('the mods of the server', () {
    final Uint8List jar = utf8.encode('jar');
    final String hash = sha256.convert(jar).toString();
    Json entry([Json changes = const <String, dynamic>{}]) => <String, dynamic>{
      'id': 'create', 'kind': 'mod', 'name': 'Create', 'version': '6.0.8',
      'namespaces': <String>['create'], 'size': 1200, 'sha256': hash,
      ...changes,
    };
    String list(List<Object?> mods, [Json changes = const <String, dynamic>{}]) => jsonEncode(<String, dynamic>{
      'digest': 'abc', 'format': 129, 'mods': mods, 'worldgen': <String, dynamic>{}, ...changes,
    });
    Future<DirectSession> link(String path, int status, String text) =>
        code().exchange((Uri uri, {String? body, String? bearer}) async {
          if (uri.path.endsWith('/pair')) return request(version: '0.0.1')(uri, body: body, bearer: bearer);
          expect('$uri', '$address/iris/v1/$path');
          expect(body, isNull);
          expect(bearer, token);
          return (status, text);
        });

    test('are listed with its datapacks', () async {
      final ServerMods found = await (await link('mods', 200, list(<Object?>[
        entry(),
        entry(<String, dynamic>{'id': 'terralith', 'kind': 'datapack', 'name': 'Terralith', 'version': ''}),
      ]))).mods();
      expect(found.format, 129);
      expect(found.worldgen, isEmpty);
      expect(found.mods.map((ServerMod mod) => (mod.id, mod.version, mod.datapack)),
          <(String, String, bool)>[('create', '6.0.8', false), ('terralith', '', true)]);
    });

    for (final (String name, int status, String text) in <(String, int, String)>[
      ('refuses', 401, '{}'),
      ('sends no JSON', 200, 'Service unavailable'),
      ('leaves the land out', 200, '{"digest":"a","format":129,"mods":[]}'),
      ('leaves the format out', 200, '{"digest":"a","mods":[],"worldgen":{}}'),
      ('sends a mod as text', 200, list(<Object?>['create'])),
      ('sends a mod without a name', 200, list(<Object?>[entry()..remove('name')])),
      ('sends a mod of another kind', 200, list(<Object?>[entry(<String, dynamic>{'kind': 'plugin'})])),
      ('sends a path as an id', 200, list(<Object?>[entry(<String, dynamic>{'id': '..'})])),
      ('sends a folder as an id', 200, list(<Object?>[entry(<String, dynamic>{'id': 'file/pack'})])),
      ('sends a number as a version', 200, list(<Object?>[entry(<String, dynamic>{'version': 6})])),
      ('sends a short hash', 200, list(<Object?>[entry(<String, dynamic>{'sha256': 'abc'})])),
    ]) {
      test('fail cleanly when the server $name', () async {
        await expectLater((await link('mods', status, text)).mods(), throwsFormatException);
      });
    }

    ServerMod mod(String id) => ServerMod.read(entry(<String, dynamic>{'id': id}));
    String files([Json changes = const <String, dynamic>{}]) => jsonEncode(<String, dynamic>{
      'id': 'create', 'sha256': hash, 'archive': base64Encode(jar), ...changes,
    });

    test('come with their files', () async {
      expect(await (await link('mods/create', 200, files())).modFiles(mod('create')), jar);
      // The hash in the list is the one of the file on the server, which has more in it.
      final ServerMod other = ServerMod.read(entry(<String, dynamic>{'sha256': '0' * 64}));
      expect(await (await link('mods/create', 200, files())).modFiles(other), jar);
    });

    for (final (String name, int status, String text) in <(String, int, String)>[
      ('no longer has it', 404, '{}'),
      ('sends another mod', 200, files(<String, dynamic>{'id': 'other'})),
      ('sends other bytes', 200, files(<String, dynamic>{'archive': base64Encode(utf8.encode('rat'))})),
      ('sends no archive', 200, files(<String, dynamic>{'archive': 'not base64!'})),
    ]) {
      test('fail cleanly when the server $name', () async {
        await expectLater((await link('mods/create', status, text)).modFiles(mod('create')), throwsFormatException);
      });
    }

    test('come with the land that they make', () async {
      final Json land = <String, dynamic>{'digest': hash, 'format': <String, dynamic>{}, 'dimensions': <Object>[]};
      expect(await (await link('land', 200, jsonEncode(land))).land(), land);
      final String overworld = files(<String, dynamic>{'id': 'minecraft:overworld'});
      expect(await (await link('land/minecraft%3Aoverworld', 200, overworld)).landFiles('minecraft:overworld'), jar);
      await expectLater((await link('land', 200, '{"digest":"abc"}')).land(), throwsFormatException);
      await expectLater((await link('land/minecraft%3Athe_end', 200, overworld)).landFiles('minecraft:the_end'), throwsFormatException);
      await expectLater((await link('land/minecraft%3Athe_end', 409, '{}')).landFiles('minecraft:the_end'), throwsFormatException);
    });

    test('may be as large as the project', () {
      for (final String path in <String>['land', 'catalog']) {
        expect(directResponseLimit(Uri.parse('$address/iris/v1/$path')), directResponseLimit(Uri.parse('$address/iris/v1/mods')));
      }
      expect(directResponseLimit(Uri.parse('$address/iris/v1/land/minecraft%3Aoverworld')),
          directResponseLimit(Uri.parse('$address/iris/v1/project')));
      expect(directResponseLimit(Uri.parse('$address/iris/v1/mods/create')),
          directResponseLimit(Uri.parse('$address/iris/v1/project')));
      expect(directResponseLimit(Uri.parse('$address/iris/v1/mods')),
          directResponseLimit(Uri.parse('$address/iris/v1/catalog')));
    });
  });

  test('no request or error text carries the code or the bearer', () async {
    final List<String> addresses = <String>[], problems = <String>[];
    int status = 200;
    String? text;
    final StudioCode grant = code(<String, dynamic>{
      'scopes': <String>['read', 'apply', 'pregen'],
    });
    Future<(int, String)> server(Uri uri, {String? body, String? bearer}) async {
      addresses.add('$uri');
      if (!uri.path.endsWith('/pair')) {
        if (text == null) throw StateError('$uri $body $bearer');
        return (status, text);
      }
      return (
        200,
        jsonEncode(<String, dynamic>{
          'token': token,
          'expiresAt': expiry,
          'pack': 'demo',
          'fingerprint': fingerprint,
          'version': irisVersion,
          'apply': true,
          'pregen': true,
        }),
      );
    }

    Future<void> problem(Future<Object?> Function() work) async {
      try {
        await work();
        fail('Expected a failure');
      } on FormatException catch (error) {
        problems.add('$error ${error.message} ${error.source}');
      }
    }

    final DirectSession session = await grant.exchange(server);
    final ServerCopy copy = ServerCopy(base, sha256.convert(bytes).toString());
    for (final (int, String?) answer in <(int, String?)>[
      (0, null),
      (401, '{"error":"$token"}'),
      (503, token),
      (200, token),
      (200, '{"token":"$token"}'),
    ]) {
      (status, text) = answer;
      await problem(session.catalog);
      await problem(session.mods);
      await problem(session.fetch);
      await problem(session.status);
      await problem(() => session.control('job-1', PregenAction.pause));
      await problem(
        () => session.apply(copy, base.write(dimension, <String, dynamic>{'name': 'New'}), RevisionJournal()),
      );
      await problem(() => grant.exchange((Uri uri, {String? body, String? bearer}) async {
        addresses.add('$uri');
        return text == null ? throw StateError('$body') : (status, text);
      }));
    }
    expect(addresses.toSet(), <String>{
      for (final String route in <String>['pair', 'catalog', 'mods', 'project', 'status', 'pregen', 'apply'])
        '$address/iris/v1/$route',
    });
    for (final String text in <String>[...addresses, ...problems]) {
      for (final String private in <String>[raw, token, tokenId]) {
        expect(text, isNot(contains(private)));
      }
    }
  });

  test('reports aggregate pregen progress and server validation', () {
    final status = ServerStatus.from({
      'version': '4',
      'active': false,
      'studio': true,
      'busy': false,
      'validated': 12345,
      'errors': 1,
      'warnings': 2,
      'pregen': {
        'generated': 15,
        'total': 20,
        'pending': 2,
        'failed': 1,
        'paused': true,
        'stopping': false,
        'eta': 10,
        'rate': 8.7,
      },
    });
    expect(status.pregen!.fraction, .75);
    expect(status.pregen!.paused, isTrue);
    expect(status.pregen!.job, isNull);
    expect(status.errors, 1);
    expect(status.validated!.millisecondsSinceEpoch, 12345);
  });
  test('three-way review handles additions, concurrent edits and deletes', () {
    final original = base
        .write('biomes/old.json', {})
        .write('biomes/gone.json', {});
    final local = original
        .write(dimension, {'name': 'Draft'})
        .write('biomes/old.json', {'name': 'Mine'})
        .write('regions/local.json', {})
        .write('biomes/common.json', {});
    final server = base
        .write(dimension, {'name': 'Remote'})
        .write('biomes/common.json', {})
        .write('regions/server.json', {});
    final journal = RevisionJournal();
    final review = ServerReview(journal, original, local, server);
    expect(review.paths, [
      'biomes/gone.json',
      'biomes/old.json',
      dimension,
      'regions/server.json',
    ]);
    expect(review.conflicts, {dimension, 'biomes/old.json'});
    final merged = review.merge(
      review.paths.toSet().difference(review.conflicts),
    );
    expect(merged.read(dimension)['name'], 'Draft');
    expect(merged.files.containsKey('biomes/old.json'), isTrue);
    expect(journal.changed(local, merged), [
      'biomes/gone.json',
      'regions/server.json',
    ]);
    expect(review.merge({dimension}).read(dimension)['name'], 'Remote');
    expect(
      () => ServerReview(journal, base, local, Pack('other', {})),
      throwsFormatException,
    );
  });
}
