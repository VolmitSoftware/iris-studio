/// A WebSocket as the two paths to a server need it: text frames only. The
/// browser's and the desktop app's are in `web/web/transports.dart` and
/// `desktop/lib/transports.dart`.
abstract class TextSocket {
  /// Completes once the socket is open, with an error when it never opens.
  Future<void> get opened;

  /// The frames of the other side. Done when the socket closes.
  Stream<String> get frames;

  /// Why the other side closed the socket, once it is closed.
  int? get closeCode;
  String? get closeReason;

  void send(String text);

  void close();
}

typedef SocketFactory = TextSocket Function(String url);

/// How long a socket may take to open. A path that hangs (a prompt of the
/// browser that nobody answers, a dead proxy) fails instead.
const Duration socketTimeout = Duration(seconds: 10);

String withoutSlash(String url) =>
    url.endsWith('/') ? url.substring(0, url.length - 1) : url;

/// The path of the event stream that follows [pack].
String eventsPath(String? pack) => pack == null
    ? '/v1/events'
    : '/v1/events?pack=${Uri.encodeComponent(pack)}';
