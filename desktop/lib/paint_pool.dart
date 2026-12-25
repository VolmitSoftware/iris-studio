import 'dart:async';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:iris_studio/atlas.dart';
import 'package:iris_studio/pixels.dart';
import 'package:iris_studio/region.dart';

/// Paints volumes with every core but the one the interface runs on. Threads
/// share the columns and the picture, so neither is copied.
class PaintPool implements PaintHost {
  final int size;
  PaintPool([int? threads]) : size = threads ?? math.max(1, Platform.numberOfProcessors - 1);

  /// Zeros outside the Dart heap, freed with the list.
  static (Uint32List, int) _allocate(int length) {
    final Pointer<Uint32> at = calloc<Uint32>(length);
    return (at.asTypedList(length, finalizer: calloc.nativeFree), at.address);
  }

  final Expando<(int, int)> _moved = Expando<(int, int)>();
  final Expando<_SharedAtlas> _files = Expando<_SharedAtlas>();
  final Map<int, _SharedVolume> _volumes = <int, _SharedVolume>{};
  final Map<int, _Job> _jobs = <int, _Job>{};
  final Map<int, Completer<Object?>> _questions = <int, Completer<Object?>>{};

  /// What threads may still read, by the number they answer with.
  final Map<int, _Lease> _leases = <int, _Lease>{};
  List<_Thread>? _threads;
  Atlas? _atlas;
  int _last = 0;

  void _send(Object message) {
    for (final _Thread thread in _threads ??= _start()) {
      thread.send(message);
    }
  }

  List<_Thread> _start() {
    final List<_Thread> threads = List<_Thread>.generate(size, (_) => _Thread());
    final ReceivePort answers = ReceivePort()
      ..listen((Object? answer) {
        switch (answer) {
          case (final int index, final SendPort port): threads[index].open(port);
          case (final int id, final List<int> pieces): _painted(id, pieces);
          case final _Colors share: _learn(share);
          case final _Answer answer: _questions.remove(answer.id)!.complete(answer.value);
          case (final int id, final Object error, final StackTrace stack):
            (_questions.remove(id) ?? _jobs.remove(id)?.result)?.completeError(error, stack);
        }
      });
    for (int i = 0; i < size; i++) {
      unawaited(Isolate.spawn(_serve, (answers.sendPort, i, size), debugName: 'paint $i'));
    }
    return threads;
  }

  @override
  RegionPainter open(RegionRenderer region) {
    if (!identical(region.atlas, _atlas)) {
      _send((_files[_atlas = region.atlas] ??= _SharedAtlas(region.atlas)).message);
    }
    final RegionVolume area = region.area;
    final List<int> addresses = <int>[];
    final (int, int) columns = _moved[area] ??= () {
      area.move((Uint32List from) {
        final (Uint32List to, int address) = _allocate(from.length);
        addresses.add(address);
        return to..setAll(0, from);
      });
      return (addresses.first, addresses.last);
    }();
    final Uint32List none = Uint32List(0);
    final _SharedVolume volume = _SharedVolume(this, ++_last, region);
    _volumes[volume.id] = volume;
    _send(_Open(volume.id, area.filled(none, none), columns, (area.runs.length, area.offsets.length)));
    return volume;
  }

  /// Pictures wait until every thread knows all colors of the volume.
  void _learn(_Colors share) {
    final _SharedVolume? volume = _volumes[share.volume];
    if (volume == null) return;
    volume.colors.addAll(share.colors);
    if (--volume.unknown > 0) return;
    volume.region.learn(volume.colors);
    _send(_Colors(volume.id, volume.colors));
    for (final void Function() order in volume.early) {
      order();
    }
    volume.early.clear();
  }

  Future<Pixels?> _paint(_SharedVolume volume, PaintJob job, bool Function() active, PaintPace? pace) {
    _drop();
    final int pieces = (job.length + job.grain - 1) ~/ job.grain;
    final (Uint32List frame, int address) = _allocate(job.width * job.height);
    final (Uint32List multiplied, int screen) = job.solid ? (frame, address) : _allocate(frame.length);
    final (Uint32List taken, int flags) = _allocate(pieces);
    final int id = ++_last;
    final _Job pending = _jobs[id] = _Job(volume.id, Pixels.view(job.width, job.height, frame)..multiplied = multiplied, taken, active, pace);
    void order() {
      pending.clock.start();
      _leases[id] = _Lease(size, <Object>[frame, multiplied, taken]);
      _send(_Paint(id, volume.id, job, address, screen, flags, pieces));
    }

    volume.unknown > 0 ? volume.early.add(order) : order();
    return pending.result.future;
  }

  Future<T> _ask<T>(int volume, T Function(PaintBench bench) question) async {
    final int id = ++_last;
    final Completer<Object?> answer = _questions[id] = Completer<Object?>();
    _threads!.first.send(_Question(id, volume, question));
    return await answer.future as T;
  }

  /// Ends the pictures nobody waits for. Threads skip pieces that are taken.
  void _drop([int? volume]) {
    _jobs.removeWhere((int id, _Job job) {
      if (job.volume != volume && job.active()) return false;
      job.taken.fillRange(0, job.taken.length, 1);
      job.result.complete(null);
      return true;
    });
  }

  void _painted(int id, List<int> pieces) {
    final _Lease lease = _leases[id]!;
    if (--lease.threads == 0) _leases.remove(id)!.release();
    final _Job? job = _jobs[id];
    if (job == null) return;
    job.painted.addAll(pieces);
    if (job.painted.length < job.taken.length) return;
    _jobs.remove(id);
    job.pace?.took(job.clock.elapsedMicroseconds / 1000, job.frame.rgba.length);
    job.result.complete(job.active() ? job.frame : null);
  }
}

class _SharedVolume implements RegionPainter {
  final PaintPool pool;
  final int id;
  final RegionRenderer region;
  final List<int> colors = <int>[];
  final List<void Function()> early = <void Function()>[];

  /// Threads that still work on their share of [colors].
  late int unknown = pool.size;
  _SharedVolume(this.pool, this.id, this.region);

  @override
  Future<Pixels?> paint(PaintJob job, bool Function() active, {PaintPace? pace}) => pool._paint(this, job, active, pace);
  @override
  Future<T> ask<T>(T Function(PaintBench bench) question) => pool._ask(id, question);

  @override
  void close() {
    pool
      .._drop(id)
      .._volumes.remove(id)
      .._leases[id] = _Lease(pool.size, <Object>[region.area.runs, region.area.offsets, region.atlas])
      .._send(_Close(id));
  }
}

/// The files of an atlas in memory that lives as long as the atlas does.
class _SharedAtlas {
  late final _Files message;
  final List<Uint32List> _memory = <Uint32List>[];

  _SharedAtlas(Atlas atlas) {
    final List<(int, int)> blocks = <(int, int)>[];
    // Textures and models lie in the same blocks.
    final Map<Uint8List, (int, int)> known = Map<Uint8List, (int, int)>.identity();
    final Uint8List none = Uint8List(0);
    message = _Files(atlas.sealed((Uint8List block) {
      blocks.add(known[block] ??= () {
        final (Uint32List to, int address) = PaintPool._allocate((block.length + 3) >> 2);
        _memory.add(to);
        Uint8List.sublistView(to).setAll(0, block);
        return (address, block.length);
      }());
      return none;
    }), blocks);
  }
}

class _Lease {
  int threads;
  final List<Object> _memory;
  _Lease(this.threads, this._memory);

  // Release builds drop a field that nobody reads, and the memory with it.
  void release() => _memory.clear();
}

class _Job {
  final int volume;
  final Pixels frame;
  final Uint32List taken;
  final bool Function() active;
  final PaintPace? pace;

  /// Runs once the threads know the colors, which they work out only once.
  final Stopwatch clock = Stopwatch();
  final Set<int> painted = <int>{};
  final Completer<Pixels?> result = Completer<Pixels?>();
  _Job(this.volume, this.frame, this.taken, this.active, this.pace);
}

/// Keeps messages until the isolate is up.
class _Thread {
  SendPort? _port;
  final List<Object> _early = <Object>[];

  void send(Object message) => _port == null ? _early.add(message) : _port!.send(message);

  void open(SendPort port) {
    _port = port;
    _early
      ..forEach(port.send)
      ..clear();
  }
}

class _Files {
  final Atlas atlas;
  final List<(int, int)> blocks;
  _Files(this.atlas, this.blocks);
}

class _Open {
  final int id;
  final RegionVolume area;
  final (int, int) columns, lengths;
  _Open(this.id, this.area, this.columns, this.lengths);
}

class _Colors {
  final int volume;
  final List<int> colors;
  _Colors(this.volume, this.colors);
}

class _Paint {
  final int id, volume, frame, multiplied, taken, pieces;
  final PaintJob job;
  _Paint(this.id, this.volume, this.job, this.frame, this.multiplied, this.taken, this.pieces);
}

class _Question {
  final int id, volume;
  final Object? Function(PaintBench bench) ask;
  _Question(this.id, this.volume, this.ask);
}

class _Answer {
  final int id;
  final Object? value;
  _Answer(this.id, this.value);
}

class _Close {
  final int id;
  _Close(this.id);
}

Uint32List _view(int address, int length) => Pointer<Uint32>.fromAddress(address).asTypedList(length);

void _serve((SendPort answers, int index, int threads) start) {
  final (SendPort answers, int index, int threads) = start;
  final Map<int, PaintBench> benches = <int, PaintBench>{};
  final List<_Painting> open = <_Painting>[];
  late Atlas atlas;

  // The newest picture first. Questions get their turn between two pieces.
  void paint() {
    final _Painting picture = open.last;
    try {
      if (!picture.step()) {
        answers.send((picture.order.id, picture.done));
        open.removeLast();
      }
    } catch (error, stack) {
      answers
        ..send((picture.order.id, error, stack))
        ..send((picture.order.id, const <int>[]));
      open.removeLast();
    }
    if (open.isNotEmpty) Timer.run(paint);
  }

  final ReceivePort inbox = ReceivePort();
  inbox.listen((Object? message) {
    // A volume has one camera, so an open picture has to aim it again.
    for (final _Painting picture in open) {
      picture.lines = null;
    }
    switch (message) {
      case final _Files files:
        int i = 0;
        atlas = files.atlas.sealed((Uint8List _) {
          final (int address, int length) = files.blocks[i++];
          return Pointer<Uint8>.fromAddress(address).asTypedList(length);
        });
      case final _Open open:
        final PaintBench bench = benches[open.id] = PaintBench(
          open.area.filled(_view(open.columns.$1, open.lengths.$1), _view(open.columns.$2, open.lengths.$2)),
          atlas,
        );
        List<int> colors = const <int>[];
        try {
          colors = bench.colors(index, threads);
        } catch (_) {
          // The picture meets the same block and reports it.
        }
        answers.send(_Colors(open.id, colors));
      case final _Colors found:
        benches[found.volume]?.learn(found.colors);
      case final _Paint order:
        open.add(_Painting(order, benches[order.volume]!, order.pieces * index ~/ threads));
        if (open.length == 1) paint();
      case final _Question question:
        try {
          answers.send(_Answer(question.id, question.ask(benches[question.volume]!)));
        } catch (error, stack) {
          answers.send((question.id, error, stack));
        }
      case final _Close close:
        benches.remove(close.id);
        answers.send((close.id, const <int>[]));
    }
  });
  answers.send((index, inbox.sendPort));
}

/// What one thread does of a picture. Two threads that take the same piece at
/// the same time write the same pixels.
class _Painting {
  final _Paint order;
  final PaintBench bench;
  final int first;
  final Uint32List taken;
  final List<int> done = <int>[];
  LinePaint? lines;
  int _next = 0;
  late final Pixels _frame = () {
    final int length = order.job.width * order.job.height;
    final Uint32List rgba = _view(order.frame, length);
    return Pixels.view(order.job.width, order.job.height, rgba)
      ..multiplied = order.multiplied == order.frame ? rgba : _view(order.multiplied, length);
  }();
  _Painting(this.order, this.bench, this.first) : taken = _view(order.taken, order.pieces);

  /// Paints one piece no other thread has taken. False when none is left.
  bool step() {
    final PaintJob job = order.job;
    while (_next < order.pieces) {
      final int piece = (first + _next++) % order.pieces;
      if (taken[piece] != 0) continue;
      taken[piece] = 1;
      final LinePaint paint = lines ??= bench.begin(job, _frame);
      paint(piece * job.grain, math.min((piece + 1) * job.grain, job.length));
      done.add(piece);
      return true;
    }
    return false;
  }
}
