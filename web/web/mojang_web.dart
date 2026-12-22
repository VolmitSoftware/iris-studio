import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:iris_studio/mojang_assets.dart';
import 'package:web/web.dart' as web;

/// Browser range requests. Mojang's CDN allows any origin, and a plain
/// `bytes=start-end` Range header needs no CORS preflight.
class FetchRangeReader implements RangeReader {
  static const Duration timeout = Duration(seconds: 30);

  @override
  Future<Uint8List> get(Uri url, {int? start, int? end}) async {
    final web.Headers headers = web.Headers();
    if (start != null) headers.set('Range', 'bytes=$start-${end ?? ''}');
    final web.AbortController stop = web.AbortController();
    final Timer timer = Timer(timeout, () => stop.abort());
    try {
      final web.Response response = await web.window.fetch(
        url.toString().toJS,
        // Chromium downloads the whole jar to fill its cache for a range request.
        web.RequestInit(headers: headers, redirect: 'error', cache: 'no-store', signal: stop.signal),
      ).toDart;
      final int expected = start == null ? 200 : 206;
      if (response.status != expected) {
        stop.abort();
        throw FormatException('Mojang returned ${response.status} for $url');
      }
      return (await response.arrayBuffer().toDart).toDart.asUint8List();
    } finally {
      timer.cancel();
    }
  }
}

/// SHA-256 by the browser, off the page's thread. Null on pages without it.
Sha256? get browserDigest {
  if (!web.window.isSecureContext) return null;
  return (Uint8List bytes) async {
    final JSArrayBuffer hash = (await web.window.crypto.subtle.digest('SHA-256'.toJS, bytes.toJS).toDart)! as JSArrayBuffer;
    return <String>[
      for (final int byte in hash.toDart.asUint8List()) byte.toRadixString(16).padLeft(2, '0'),
    ].join();
  };
}
