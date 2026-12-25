import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:iris_studio/bundle_io.dart';
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/host.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/preview_link.dart';
import 'package:iris_studio/samples.dart';
import 'package:test/test.dart';

void main() {
  final samples = TerrainSamples(
    repositoryBundle('..', 'samples/blank'),
  );
  final source =
      (Creation(Foundation.blank)
            ..name = 'Blank'
            ..key = 'blank')
          .build();
  final chunk = samples.chunk(0);
  final raw = Uint8List.sublistView(chunk.data);
  final secret = 'a' * 43, token = 'b' * 43;
  final code = 'IRP1.41555.$secret';
  test(
    'only download regions from a capable peer for the paired revision',
    () async {
      final begun = Completer<int>();
      final cancelled = Completer<int>();
      final completed = Completer<Uint8List>();
      var capable = false;
      final requests = <int>[];
      Future<PreviewLink> connect() => PreviewLink.connect(
        code,
        source,
        (uri, {body, bearer}) async {
          final data = jsonDecode(body!) as Map;
          if (data.containsKey('project')) {
            expect(bearer, secret);
            return (
              200,
              jsonEncode({
                'token': token,
                if (capable) 'regions': true,
                'expires': DateTime.now()
                    .add(const Duration(hours: 1))
                    .toIso8601String(),
              }),
            );
          }
          expect(bearer, token);
          if (data['cancelRegion'] case final int id) cancelled.complete(id);
          return (200, '{}');
        },
        download: (uri, bearer, data) {
          expect(uri.toString(), 'http://127.0.0.1:41555/iris/v1/preview');
          expect(bearer, token);
          final id = data['region']!, part = requests.where((int known) => known == id).length;
          expect(data, {'region': id, 'seed': -246, 'x': -32, 'z': 64, 'part': part});
          expect(regionIdentity(data), '$id/-246/-32/64/$part');
          requests.add(id);
          if (!begun.isCompleted) {
            begun.complete(id);
            return completed.future;
          }
          return Future.value(part < 2 ? raw : Uint8List(0));
        },
      );
      final parts = <Uint8List>[];
      Future<void> take(Uint8List part) async => parts.add(part);
      final old = await connect();
      expect(old.supportsRegions, isFalse);
      await expectLater(
        old.liveRegion(source, -246, -32, 64, take),
        throwsFormatException,
      );
      await old.close();
      capable = true;
      final link = await connect();
      expect(link.supportsRegions, isTrue);
      final edited = source.write(source.dimension, {'name': 'changed'});
      await expectLater(
        link.liveRegion(edited, -246, -32, 64, take),
        throwsFormatException,
      );
      expect(requests, isEmpty);
      final pending = link.liveRegion(source, -246, -32, 64, take);
      final first = await begun.future;
      link.cancel();
      expect(await cancelled.future, first);
      final next = link.liveRegion(source, -246, -32, 64, take);
      await pumpEventQueue();
      expect(requests, [first]);
      completed.complete(raw);
      await expectLater(pending, throwsA(isA<PreviewCancelled>()));
      await next;
      expect(parts, [same(raw), same(raw)]);
      expect(requests.last, greaterThan(first));
      await link.close();
      await expectLater(
        link.liveRegion(source, -246, -32, 64, take),
        throwsFormatException,
      );
      expect(requests, hasLength(4));
    },
  );
  test('a new region does not wait for a part that is still on screen', () async {
    final asked = <Map>[];
    final told = Completer<(int, String)>();
    final link = await PreviewLink.connect(code, source, (uri, {body, bearer}) async {
      final data = jsonDecode(body!) as Map;
      if (data.containsKey('project')) {
        return (200, jsonEncode({'token': token, 'regions': true, 'expires': DateTime.now().add(const Duration(hours: 1)).toIso8601String()}));
      }
      return data.containsKey('cancelRegion') ? told.future : (200, '{}');
    }, download: (uri, bearer, data) async {
      asked.add(data);
      return data['x'] == 0 ? raw : Uint8List(0);
    });
    final shown = Completer<void>();
    final old = link.liveRegion(source, 1, 0, 0, (part) {
      if (!shown.isCompleted) shown.complete();
      return Completer<void>().future;
    });
    await shown.future;
    final stale = expectLater(old, throwsA(isA<PreviewCancelled>()));
    final next = link.liveRegion(source, 1, 32, 0, (part) => fail('No parts'));
    await stale;
    await pumpEventQueue();
    expect(asked, hasLength(1));
    told.complete((200, '{}'));
    await next;
    expect(asked.last, {'region': greaterThan(asked.first['region'] as int), 'seed': 1, 'x': 32, 'z': 0, 'part': 0});
    await link.close();
  },
  );
  test(
    'pairing identifies a ZIP by its contents independent of file order',
    () {
      final reversed = Pack(
        source.key,
        Map.fromEntries(source.files.entries.toList().reversed),
      );
      final desktop = Pack.unzip(reversed.zip());
      expect(
        TerrainSamples.fingerprint(desktop),
        TerrainSamples.fingerprint(source),
      );
      final edited = desktop.write('README.txt', utf8.encode('Author notes'));
      expect(
        TerrainSamples.fingerprint(edited),
        isNot(TerrainSamples.fingerprint(source)),
      );
    },
  );
  test('only accepts local preview codes before any request', () async {
    for (final bad in [
      'IRP1.443.$secret',
      'IRP1.65536.$secret',
      'IRP1.remote.$secret',
      'IRS1.$secret',
    ]) {
      await expectLater(
        PreviewLink.connect(bad, source, (uri, {body, bearer}) async {
          fail('Unexpected request to $uri');
        }),
        throwsFormatException,
      );
    }
  });
  test('shares only the revision and coordinates and rejects stale or damaged chunks', () async {
    final requests = <Map>[];
    final bytes = Uint8List.fromList(raw);
    final link = await PreviewLink.connect(code, source, (
      uri, {
      body,
      bearer,
    }) async {
      expect(uri.toString(), 'http://127.0.0.1:41555/iris/v1/preview');
      requests.add(jsonDecode(body!));
      if (requests.length == 1) {
        expect(bearer, secret);
        expect(requests.single, {
          'project': TerrainSamples.fingerprint(source),
        });
        return (
          200,
          jsonEncode({
            'token': token,
            'expires': DateTime.now()
                .toUtc()
                .add(const Duration(hours: 1))
                .toIso8601String(),
          }),
        );
      }
      expect(bearer, token);
      return (200, jsonEncode({'volume': base64Encode(bytes)}));
    });
    final read = await link.generate(source, 1337, chunk.x, chunk.z);
    expect(read.dimension, source.key);
    expect(read.seed, '1337');
    expect(requests.last, {'seed': 1337, 'x': chunk.x, 'z': chunk.z});
    final edited = source.write(source.dimension, {'name': 'changed'});
    await expectLater(link.generate(edited, 1337, 0, 0), throwsFormatException);
    expect(requests, hasLength(2));
    await expectLater(
      link.generate(source, 2, chunk.x, chunk.z),
      throwsFormatException,
    );
    await expectLater(
      link.generate(source, 1337, chunk.x + 1, chunk.z),
      throwsFormatException,
    );
    bytes[chunk.start] = 255;
    await expectLater(
      link.generate(source, 1337, chunk.x, chunk.z),
      throwsFormatException,
    );
    await link.close();
    expect(requests.last, {'stop': true});
  });
}
