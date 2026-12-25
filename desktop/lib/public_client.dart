import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

/// Asks a public site and says nothing about the user or this computer.
Future<(int, Uint8List)> askSite(
  Uri address, {
  String? accept, required int limit, void Function(int bytes)? report, Duration patience = const Duration(seconds: 20), //
}) async {
  final HttpClient client = HttpClient()
    ..connectionTimeout = patience
    ..userAgent = 'iris-studio';
  try {
    final HttpClientRequest request = await client.getUrl(address);
    if (accept != null) request.headers.set(HttpHeaders.acceptHeader, accept);
    final HttpClientResponse response = await request.close().timeout(patience);
    final BytesBuilder body = BytesBuilder(copy: false);
    await for (final List<int> part in response.timeout(patience)) {
      body.add(part);
      if (body.length > limit) throw HttpException('More than $limit bytes', uri: address);
      report?.call(body.length);
    }
    return (response.statusCode, body.takeBytes());
  } finally {
    client.close(force: true);
  }
}
