import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:iris_studio/direct.dart' show directResponseLimit;

/// One request to a paired Iris server. A redirect is an answer like any other.
Future<(int, String)> sendDirect(Uri uri, {String? body, String? bearer}) async {
  final HttpClient client = HttpClient()..findProxy = (_) => 'DIRECT';
  final Timer timer = Timer(
    const Duration(seconds: 95),
    () => client.close(force: true),
  );
  try {
    final HttpClientRequest request = await client.openUrl(body == null ? 'GET' : 'POST', uri);
    request.followRedirects = false;
    if (bearer != null) {
      request.headers.set('Authorization', 'Bearer $bearer');
    }
    if (body != null) {
      final Uint8List bytes = utf8.encode(body);
      request.headers.contentType = ContentType.json;
      request.contentLength = bytes.length;
      request.add(bytes);
    }
    final HttpClientResponse response = await request.close();
    // A proxy may drop Content-Length, and a small answer can unpack to a
    // large one, so the limit applies while reading.
    final int limit = directResponseLimit(uri);
    final BytesBuilder bytes = BytesBuilder(copy: false);
    await for (final List<int> part in response) {
      bytes.add(part);
      if (bytes.length > limit) {
        throw const FormatException('Unexpected Studio response size.');
      }
    }
    return (response.statusCode, utf8.decode(bytes.takeBytes()));
  } finally {
    timer.cancel();
    client.close(force: true);
  }
}
