import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:iris_studio/direct.dart';
import 'package:iris_studio/iris_data.dart';
import 'package:iris_studio/server_catalog.dart';
import 'package:test/test.dart';

/// Answers every catalog request when a test says so.
class _Server {
  final List<Completer<(int, String)>> catalogs = <Completer<(int, String)>>[];

  void answer(int read, String digest, {int status = 200}) => catalogs[read].complete((
    status,
    jsonEncode(<String, dynamic>{
      'version': '0.0.1',
      'minecraft': '26.4',
      'digest': digest,
      'registries': <String, dynamic>{
        'item': <String>['craft:$digest'],
      },
      'providers': <String, dynamic>{
        'special-entity': <String>[],
        'terrain-transform': <String, dynamic>{},
      },
      'incompleteBlocks': <String>[],
    }),
  ));

  Future<DirectSession> pair({Duration lasts = const Duration(hours: 1)}) {
    final List<int> key = List<int>.filled(32, 7);
    final String raw = base64Url.encode(key).replaceAll('=', '');
    final String fingerprint = 'sha256:${sha256.convert(key)}';
    final DateTime now = DateTime.now().toUtc();
    final String payload = jsonEncode(<String, dynamic>{
      'v': 1,
      'directUrl': 'http://127.0.0.1:1234',
      'scopes': <String>['read'],
      'folders': <String>['demo'],
      'serverKey': raw,
      'secret': raw,
      'tokenId': 'tok_abcdefgh',
      'fingerprint': fingerprint,
      'expiresAt': now.add(const Duration(minutes: 10)).toIso8601String(),
    });
    final StudioCode code = StudioCode.parse(
      'IRS1.${base64Url.encode(utf8.encode(payload)).replaceAll('=', '')}',
    );
    return code.exchange((Uri uri, {String? body, String? bearer}) async {
      if (uri.path == '/iris/v1/catalog') {
        final Completer<(int, String)> next = Completer<(int, String)>();
        catalogs.add(next);
        return next.future;
      }
      return (
        200,
        jsonEncode(<String, dynamic>{
          'token': 'irs_tok_abcdefgh.$raw',
          'expiresAt': now.add(lasts).toIso8601String(),
          'pack': 'demo',
          'fingerprint': fingerprint,
        }),
      );
    });
  }
}

void main() {
  late _Server server;
  late List<String?> used;
  late ServerCatalog catalog;
  setUp(() {
    server = _Server();
    used = <String?>[];
    catalog = ServerCatalog((LiveCatalog? next) => used.add(next?.digest));
  });
  tearDown(() => catalog.follow(null));

  test('the ids arrive after the project is open', () async {
    catalog.follow(await server.pair());
    await pumpEventQueue();
    expect(used, isEmpty);
    server.answer(0, 'one');
    await pumpEventQueue();
    expect(used, <String?>['one']);
  });

  test('a read that ends after the link does nothing', () async {
    catalog.follow(await server.pair());
    await pumpEventQueue();
    catalog.follow(null);
    server.answer(0, 'one');
    await pumpEventQueue();
    expect(used, isEmpty);
  });

  test('a read for the last project does nothing in the next one', () async {
    catalog.follow(await server.pair());
    await pumpEventQueue();
    catalog.follow(null);
    catalog.follow(await server.pair());
    await pumpEventQueue();
    server.answer(1, 'two');
    server.answer(0, 'one');
    await pumpEventQueue();
    expect(used, <String?>['two']);
  });

  test('the ids go with the link', () async {
    catalog.follow(await server.pair());
    await pumpEventQueue();
    server.answer(0, 'one');
    await pumpEventQueue();
    catalog.follow(null);
    catalog.follow(null);
    expect(used, <String?>['one', null]);
  });

  test('the ids go when the link expires', () async {
    catalog.follow(await server.pair(lasts: const Duration(milliseconds: 300)));
    await pumpEventQueue();
    server.answer(0, 'one');
    await pumpEventQueue();
    expect(used, <String?>['one']);
    final Stopwatch watch = Stopwatch()..start();
    while (used.length < 2 && watch.elapsed < const Duration(seconds: 5)) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(used, <String?>['one', null]);
    await catalog.refresh();
    expect(server.catalogs, hasLength(1));
  });

  test('a link that ends in many years stays', () async {
    catalog.follow(await server.pair(lasts: const Duration(days: 20000)));
    await pumpEventQueue();
    server.answer(0, 'one');
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(used, <String?>['one']);
  });

  test('an answer counts when a later request fails', () async {
    catalog.follow(await server.pair());
    await pumpEventQueue();
    unawaited(catalog.refresh());
    await pumpEventQueue();
    server.answer(1, 'busy', status: 503);
    await pumpEventQueue();
    server.answer(0, 'one');
    await pumpEventQueue();
    expect(used, <String?>['one']);
  });

  test('an answer does not wait for a later request', () async {
    catalog.follow(await server.pair());
    await pumpEventQueue();
    unawaited(catalog.refresh());
    await pumpEventQueue();
    server.answer(0, 'one');
    await pumpEventQueue();
    expect(used, <String?>['one']);
    server.answer(1, 'two');
    await pumpEventQueue();
    expect(used, <String?>['one', 'two']);
  });

  test('a link refused while another read waits keeps no ids', () async {
    catalog.follow(await server.pair());
    await pumpEventQueue();
    server.answer(0, 'one');
    await pumpEventQueue();
    unawaited(catalog.refresh());
    unawaited(catalog.refresh());
    await pumpEventQueue();
    server.answer(2, 'x', status: 401);
    await pumpEventQueue();
    server.answer(1, 'two');
    await pumpEventQueue();
    expect(used, <String?>['one', null]);
  });

  test('an answer over the size limit keeps the ids of the app', () async {
    catalog.follow(await server.pair());
    await pumpEventQueue();
    server.catalogs.single.completeError(const FormatException('Unexpected Studio response size.'));
    await pumpEventQueue();
    expect(used, isEmpty);
  });

  for (final int status in <int>[409, 503, 200]) {
    test('a first answer $status without a catalog keeps the ids of the app', () async {
      catalog.follow(await server.pair());
      await pumpEventQueue();
      server.catalogs.single.complete((status, 'x'));
      await pumpEventQueue();
      expect(used, isEmpty);
    });
  }

  test('an update that fails keeps the last ids, and a refused one drops them', () async {
    catalog.follow(await server.pair());
    await pumpEventQueue();
    server.answer(0, 'one');
    await pumpEventQueue();
    for (final (int read, int status) in <(int, int)>[(1, 503), (2, 401)]) {
      final Future<void> update = catalog.refresh();
      await pumpEventQueue();
      server.answer(read, 'late', status: status);
      await update;
      expect(used, <String?>['one', if (status == 401) null]);
    }
  });

  test('an update replaces the ids only when they changed', () async {
    catalog.follow(await server.pair());
    await pumpEventQueue();
    server.answer(0, 'one');
    await pumpEventQueue();
    for (final (int read, String digest) in <(int, String)>[(1, 'one'), (2, 'two')]) {
      final Future<void> update = catalog.refresh();
      await pumpEventQueue();
      server.answer(read, digest);
      await update;
    }
    expect(used, <String?>['one', 'two']);
  });

  test('an older answer does not replace a newer one', () async {
    catalog.follow(await server.pair());
    await pumpEventQueue();
    unawaited(catalog.refresh());
    await pumpEventQueue();
    server.answer(1, 'new');
    await pumpEventQueue();
    server.answer(0, 'old');
    await pumpEventQueue();
    expect(used, <String?>['new']);
  });

  test('without a link there is nothing to read', () async {
    await catalog.refresh();
    expect(server.catalogs, isEmpty);
    expect(used, isEmpty);
  });
}
