import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:iris_studio_desktop/public_client.dart';

import 'wire.dart';

void main() {
  test('a public site hears nothing but the address', () async {
    final WireRoom room = WireRoom((_) => httpAnswer('200 OK', utf8.encode('7a4c9b4')));
    final List<int> sizes = <int>[];
    final (int status, Uint8List body) = await room.run(
      () => askSite(Uri.parse('http://example.org/commits/master'), accept: 'text/plain', limit: 100, report: sizes.add),
    );
    expect((status, utf8.decode(body), sizes.last), (200, '7a4c9b4', 7));
    final List<String> lines = room.wire.request.trim().toLowerCase().split('\r\n');
    expect(lines, unorderedEquals(<String>[
      'get /commits/master http/1.1', 'host: example.org', 'user-agent: iris-studio', 'accept: text/plain', 'accept-encoding: gzip', //
    ]));
  });

  test('a public site cannot send more than was asked for', () async {
    await expectLater(
      WireRoom((_) => httpAnswer('200 OK', Uint8List(11))).run(
        () => askSite(Uri.parse('http://example.org/pack.zip'), limit: 10),
      ),
      throwsA(isA<HttpException>()),
    );
  });
}
