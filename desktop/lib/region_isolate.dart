import 'dart:async';
import 'dart:collection';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:iris_studio/region.dart';

import 'native_columns.dart';

/// Puts a region together on a thread of its own.
class RegionIsolate implements RegionIntake {
  final int x, z;
  RegionVolume? _behind;
  RegionIsolate(this.x, this.z, this._behind);

  /// What the thread may still read.
  final List<RegionVolume> _lent = <RegionVolume>[];
  final Queue<Completer<RegionStep>> _waiting = Queue<Completer<RegionStep>>();
  final List<Object?> _early = <Object?>[];
  RawReceivePort? _answers;
  SendPort? _port;

  _Columns _lend(RegionVolume volume) {
    _lent.add(volume);
    return _Columns.of(volume);
  }

  @override
  Future<RegionStep> add(Uint8List part, {required bool caves}) => _ask((part, caves));

  @override
  Future<RegionStep> estimate(RegionVolume sketch, {Uint32List? before, required bool caves}) =>
      _ask((_lend(sketch), before, caves));

  Future<RegionStep> _ask(Object question) {
    final Completer<RegionStep> answer = Completer<RegionStep>();
    _waiting.add(answer);
    if (_answers == null) _start();
    _send(question);
    return answer.future;
  }

  void _send(Object? message) => _port == null ? _early.add(message) : _port!.send(message);

  void _start() {
    final RawReceivePort answers = _answers = RawReceivePort();
    answers.handler = (Object? message) {
      switch (message) {
        case final SendPort port:
          _port = port;
          _early
            ..forEach(port.send)
            ..clear();
        case final _Step step:
          _waiting.removeFirst().complete(step.read());
        case (final Object error, final StackTrace stack):
          _waiting.removeFirst().completeError(error, stack);
        default:
          answers.close();
          _lent.clear();
          for (final Completer<RegionStep> answer in _waiting) {
            answer.completeError(StateError('The region stopped'));
          }
          _waiting.clear();
      }
    };
    final _Columns? behind = _behind == null ? null : _lend(_behind!);
    _behind = null;
    unawaited(Isolate.spawn(_serve, (answers.sendPort, x, z, behind), onExit: answers.sendPort, debugName: 'Region'));
  }

  /// What was asked before still gets its answer.
  @override
  void close() {
    if (_answers != null) _send(null);
  }
}

/// A volume by its addresses.
class _Columns {
  final int x, z, floor, height;
  final List<String> palette;
  final (int, int) addresses, lengths;
  final Uint8List? stages;
  final Uint32List prints;
  _Columns.of(RegionVolume volume, [(int, int)? known])
    : x = volume.x,
      z = volume.z,
      floor = volume.floor,
      height = volume.height,
      palette = volume.palette,
      addresses = known ?? NativeColumns.of(volume),
      lengths = (volume.runs.length, volume.offsets.length),
      stages = volume.stages,
      prints = volume.prints;

  RegionVolume view() => RegionVolume.arrays(x, z, floor, height, palette, NativeColumns.view(addresses.$1, lengths.$1),
      NativeColumns.view(addresses.$2, lengths.$2), stages: stages, prints: prints);
}

class _Step {
  final _Columns volume;
  final _Columns? caves, joined;
  final Uint16List? roots;
  final bool? openings;
  final int land, complete;
  final bool estimated;
  _Step(this.volume, this.caves, this.openings, this.joined, this.roots, this.land, this.complete, this.estimated);

  RegionStep read() {
    Uint32List own(int address, int length) => NativeColumns.own(address, length);
    final RegionVolume area = RegionVolume.arrays(volume.x, volume.z, volume.floor, volume.height, volume.palette,
        own(volume.addresses.$1, volume.lengths.$1), own(volume.addresses.$2, volume.lengths.$2),
        cavityRuns: caves == null ? null : own(caves!.addresses.$1, caves!.lengths.$1),
        cavityOffsets: caves == null ? null : own(caves!.addresses.$2, caves!.lengths.$2),
        openings: openings, stages: volume.stages, prints: volume.prints);
    NativeColumns.remember(area, volume.addresses);
    if (caves case final _Columns caves?) NativeColumns.remember(area.cavities, caves.addresses);
    final _Columns? joined = this.joined;
    final RegionVolume? shown = joined == null
        ? null
        : RegionVolume.arrays(joined.x, joined.z, joined.floor, joined.height, joined.palette, own(joined.addresses.$1, joined.lengths.$1),
            own(joined.addresses.$2, joined.lengths.$2), stages: joined.stages, prints: joined.prints);
    if (shown != null) NativeColumns.remember(shown, joined!.addresses);
    area.join(shown, roots);
    return (volume: area, land: land, complete: complete, estimated: estimated);
  }
}

void _serve((SendPort answers, int x, int z, _Columns? behind) start) {
  final (SendPort answers, int x, int z, _Columns? behind) = start;
  final List<int> made = <int>[];
  Uint32List allocate(int length) {
    final (Uint32List list, int address) = NativeColumns.lend(length);
    made.add(address);
    return list;
  }

  _Columns lent(RegionVolume volume) {
    volume.move((Uint32List from) => allocate(from.length)..setAll(0, from));
    return _Columns.of(volume, (made[made.length - 2], made.last));
  }

  final RegionStream stream = RegionStream(x, z, behind: behind?.view(), allocate: allocate);
  final RawReceivePort inbox = RawReceivePort();
  inbox.handler = (Object? message) {
    if (message == null) return inbox.close();
    made.clear();
    try {
      final (RegionStep step, bool caved) = switch (message) {
        (final Uint8List part, final bool caves) => (stream.add(part), caves),
        (final _Columns sketch, final Uint32List? before, final bool caves) =>
          (stream.estimate(sketch.view(), before: before), caves),
        _ => throw ArgumentError.value(message),
      };
      final _Columns volume = _Columns.of(step.volume, (made[0], made[1]));
      final RegionVolume joined = step.volume.joined;
      _Columns? caves;
      // The last picture stays, so a later look under the ground needs no work of the interface.
      if (caved || step.complete == RegionStream.chunks) {
        caves = lent(step.volume.cavities);
      }
      answers.send(_Step(volume, caves, caves == null ? null : step.volume.cavities.hasOpenings,
          identical(joined, step.volume) ? null : lent(joined), joined.roots, step.land, step.complete, step.estimated));
    } catch (error, stack) {
      answers.send((error, stack));
    }
  };
  answers.send(inbox.sendPort);
}
