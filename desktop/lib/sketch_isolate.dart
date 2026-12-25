import 'dart:async';
import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:iris_studio/assets_unavailable.dart';
import 'package:iris_studio/iris_noise.dart';
import 'package:iris_studio/problem.dart';
import 'package:iris_studio/sketch_codec.dart';
import 'package:iris_studio/sketch_server.dart';
import 'package:iris_studio/sketch_thread.dart';
import 'package:iris_studio/sketches.dart';
import 'package:native_synchronization/mailbox.dart';
import 'package:native_synchronization/sendable.dart';

import 'iris_worlds.dart';
import 'process_noise.dart';

typedef _Message = (String op, int id, Parcel parcel);

/// A request for the process of Iris. The isolate waits for its answer in the mailbox.
typedef _Request = (int pack, Uint8List line);
typedef _Start = ({SendPort page, Sendable<Mailbox> answers, int first});

class _IsolatePort implements SketchPort {
  // No isolate opens more packs than this.
  static const int _packs = 1 << 8;
  static int _count = 0;
  final IrisWorlds _worlds;

  /// How often a waiting isolate gives a sign of life, and for how long.
  final Duration _sign, _patience;
  late final SketchPost _receive;
  final RawReceivePort _in = RawReceivePort();
  final Mailbox _answers = Mailbox();
  final Set<int> _known = <int>{};
  bool _ended = false;
  Timer? _force;
  late final Isolate _isolate;
  late final SendPort _out;
  _IsolatePort(this._worlds, this._sign, this._patience);

  Future<void> open(SketchPost receive, void Function() broken) async {
    _receive = receive;
    final Completer<SendPort> opened = Completer<SendPort>();
    _in.handler = (Object? message) {
      switch (message) {
        case (final String op, final int id, final Parcel parcel):
          receive(op, id, parcel);
        case (final int pack, final Uint8List line):
          _known.add(pack);
          unawaited(_ask(pack, line));
        case final SendPort out:
          opened.complete(out);
        default:
          _end();
          broken();
      }
    };
    _isolate = await Isolate.spawn(_serve, (page: _in.sendPort, answers: _answers.asSendable, first: _count++ * _packs),
        onExit: _in.sendPort, debugName: 'Sketches');
    _out = await opened.future;
  }

  Future<void> _ask(int pack, Uint8List line) async {
    // The isolate cannot answer a ping while it waits for Iris.
    final int most = _patience.inMicroseconds ~/ _sign.inMicroseconds;
    final Timer signs = Timer.periodic(_sign, (Timer timer) {
      if (_ended || timer.tick >= most) timer.cancel();
      if (!_ended) _receive('pong', 0, const Parcel(<String, dynamic>{}));
    });
    Uint8List answer;
    try {
      final String? found = await _worlds.maps(pack, line);
      answer = found == null ? Uint8List(0) : latin1.encode(found);
    } catch (error) {
      answer = utf8.encode(problemText(error));
    }
    signs.cancel();
    if (!_ended) _answers.put(answer);
  }

  void _end() {
    _answers.close();
    _leave();
  }

  void _leave() {
    _force?.cancel();
    _ended = true;
    _in.close();
    _worlds.forget(_known);
  }

  @override
  void post(String op, int id, Parcel parcel) => _out.send((op, id, parcel));

  @override
  void close() {
    if (_ended) return;
    // An isolate that waits for an answer only ends once it has one.
    _in.handler = (Object? message) {
      if (message is _Request) {
        _answers.put(Uint8List(0));
      } else if (message == null) {
        _end();
      }
    };
    // Killed inside of a request, it would keep the lock of the mailbox for ever.
    _isolate.kill(priority: Isolate.beforeNextEvent);
    _force = Timer(const Duration(seconds: 10), () {
      _leave();
      _isolate.kill(priority: Isolate.immediate);
    });
  }
}

/// The drawings of a project, on isolates that ask the process of [worlds].
Sketches irisSketches(IrisWorlds worlds) => RemoteSketches(
    LocalSketches(() => throw const AssetsUnavailable('noise', 'Only an isolate can wait for Iris.')),
    () => SketchThread(sketchIsolate(worlds)));

/// Opens long-lived isolates that take their noise from the process of [worlds].
OpenPort sketchIsolate(IrisWorlds worlds,
        {Duration sign = const Duration(seconds: 5), Duration patience = const Duration(minutes: 5)}) =>
    (SketchPost receive, void Function() broken) async {
  final _IsolatePort port = _IsolatePort(worlds, sign, patience);
  await port.open(receive, broken);
  return port;
};

void _serve(_Start start) {
  final Mailbox answers = start.answers.materialize();
  final SendPort page = start.page;
  final IrisNoise noise = ProcessNoise((int pack, Uint8List line) {
    final _Request request = (pack, line);
    page.send(request);
    return answers.take();
  }, start.first);
  final SketchServer server =
      SketchServer((String op, int id, Parcel parcel) => page.send((op, id, parcel)), () async => noise);
  final RawReceivePort port = RawReceivePort();
  port.handler = (_Message message) => server.receive(message.$1, message.$2, message.$3);
  page.send(port.sendPort);
}
