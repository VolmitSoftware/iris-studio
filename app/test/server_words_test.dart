import 'package:iris_studio/server/error_copy.dart';
import 'package:iris_studio/server/scope_words.dart';
import 'package:iris_studio/server/transport.dart';
import 'package:test/test.dart';

/// Every code the server answers with, and its status.
const Map<String, int> statuses = <String, int>{
  'invalid-request': 400,
  'unauthorized': 401,
  'token-expired': 401,
  'token-revoked': 401,
  'pairing-invalid': 401,
  'scope-missing': 403,
  'folder-denied': 403,
  'origin-not-allowed': 403,
  'not-found': 404,
  'counter-replayed': 409,
  'finished': 409,
  'pairing-expired': 410,
  'too-large': 413,
  'rate-limited': 429,
  'internal': 500,
  'busy': 503,
  'server-offline': 503,
  'timeout': 504,
};

const List<String> changeCodes = <String>[
  'invalid-pack',
  'pack-active',
  'conflict',
];

const List<String> relayCodes = <String>[
  'invalid-frame',
  'too-large',
  'rate-limited',
  'handshake-failed',
  'replaced',
  'capacity',
  'queue-full',
];

const List<String> transportCodes = <String>[
  'unreachable',
  'no-answer',
  'timeout',
  'dropped',
  'closed',
  'stream-closed',
  'server-offline',
  'server-left',
  'restarting',
  'relay-unreachable',
  'wrong-server',
  'no-token',
];

void expectSound(String code, ErrorCopy? copy) {
  expect(copy, isNotNull, reason: 'no words for $code');
  expect(copy!.code, code);
  expect(copy.text, endsWith('.'), reason: code);
  expect(copy.text, isNot(anyOf(contains('—'), contains('..'))), reason: code);
  expect(copy.text, isNot(contains('  ')), reason: code);
}

void main() {
  test('should have words for every code of the contract', () {
    for (final String code in <String>[...statuses.keys, ...changeCodes]) {
      expectSound(code, knownServerCopy(code));
    }
    for (final String code in relayCodes) {
      expectSound(code, knownRelayCopy(code));
    }
    for (final String code in transportCodes) {
      expectSound(code, knownTransportCopy(code));
    }
    for (final String reason in closingReasons) {
      expectSound(reason, closingCopyOf(reason));
    }
  });

  test('should read a status without a body as a code of that status', () {
    for (final int status in statuses.values.toSet()) {
      if (status == 400) continue;
      expect(statuses[codeForStatus(status)], status, reason: '$status');
    }
    expect(serverCopy(null, status: 503), knownServerCopy('busy'));
    expect(serverCopy(null, status: 418).text, isNot(contains('418')));
    expect(serverCopy('no-such-code').text, 'The server refused the request.');
  });

  test('should call every ended token an ended pairing', () {
    for (final String code in tokenErrorCodes) {
      expect(serverCopy(code).text, 'Pairing ended.');
    }
  });

  test('should name the scope, the origin and the message of an error', () {
    expect(
      serverCopy(
        'scope-missing',
        error: <String, Object?>{'scope': 'pregen'},
      ).text,
      'Not in this pairing: Control pregeneration.',
    );
    expect(
      transportCopy(
        'origin-not-allowed',
        origin: 'https://iris.volmitsoftware.com',
      ).next,
      'Add https://iris.volmitsoftware.com to editor.allowedOrigins in iris.json.',
    );
    expect(
      serverCopy(
        'invalid-request',
        error: <String, Object?>{'message': 'No pack a.'},
      ).text,
      'The server refused the request: No pack a.',
    );
  });

  test('should read the wait of a busy server', () {
    expect(
      const ApiResponse(429, <String, Object?>{
        'error': <String, Object?>{
          'code': 'rate-limited',
          'retryAfterMillis': 250,
        },
      }).retryAfter,
      const Duration(milliseconds: 250),
    );
    expect(
      const ApiResponse(
        503,
        null,
        headers: <String, String>{'Retry-After': '2'},
      ).retryAfter,
      const Duration(seconds: 2),
    );
    expect(const ApiResponse(500, null).retryAfter, isNull);
  });

  group('a direct request the browser could not complete', () {
    test(
      'should be a dropped connection when the server answers this page',
      () {
        expect(
          directFailureCode(
            const ApiResponse(200, <String, Object?>{}),
            answersWithoutCors: false,
          ),
          'dropped',
        );
      },
    );

    test(
      'should be a refused origin when only a request without CORS is answered',
      () {
        expect(
          directFailureCode(null, answersWithoutCors: true),
          'origin-not-allowed',
        );
        expect(
          directFailureCode(
            const ApiResponse(403, <String, Object?>{
              'error': <String, Object?>{'code': 'origin-not-allowed'},
            }),
            answersWithoutCors: true,
          ),
          'origin-not-allowed',
        );
      },
    );

    test('should be unreachable when nothing answers', () {
      expect(directFailureCode(null, answersWithoutCors: false), 'unreachable');
    });
  });

  test('should say what a pairing allows in one order', () {
    expect(scopeLines(<String>['apply', 'other', 'read']), <String>[
      'Read packs',
      'Apply packs',
      'other',
    ]);
  });

  test('should ask for the same pairing again', () {
    expect(pairCommand(), '/iris editor pair');
    expect(
      pairCommand(scopes: <String>['apply', 'read', 'monitor', 'pregen']),
      '/iris editor pair',
    );
    expect(
      pairCommand(
        scopes: <String>['read', 'monitor'],
        packs: <String>['a', 'b'],
      ),
      '/iris editor pair scopes=read,monitor packs=a,b',
    );
    expect(
      pairCommand(scopes: scopeOrder, pack: 'pine-coast'),
      '/iris editor pair scopes=read,monitor,pregen,apply,apply:commands pack=pine-coast',
    );
  });
}
