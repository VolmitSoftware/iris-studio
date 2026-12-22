import 'dart:async';

import 'package:iris_studio/sketches.dart';
import 'package:test/test.dart';

void main() {
  late List<(String, Completer<String>)> started;
  late List<String> shown;
  late List<Object> failed;
  late LatestSketch<String> latest;
  void ask(String name) => latest.ask(() {
    final Completer<String> work = Completer<String>();
    started.add((name, work));
    return SketchJob<String>(work.future, () => work.completeError(const SketchCancelled()));
  }, shown.add, failed.add);
  setUp(() {
    started = <(String, Completer<String>)>[];
    shown = <String>[];
    failed = <Object>[];
    latest = LatestSketch<String>();
  });

  test('a moving value shows frames and skips what it passed', () async {
    ask('1');
    ask('2');
    ask('3');
    expect(started.map(((String, Completer<String>) e) => e.$1), <String>['1']);
    started.last.$2.complete('one');
    await pumpEventQueue();
    expect(shown, <String>['one']);
    expect(started.map(((String, Completer<String>) e) => e.$1), <String>['1', '3']);
    started.last.$2.complete('three');
    await pumpEventQueue();
    expect(shown, <String>['one', 'three']);
    expect(latest.busy, isFalse);
  });

  test('a failure is reported and the next value still runs', () async {
    ask('1');
    ask('2');
    started.last.$2.completeError(const FormatException('bad'));
    await pumpEventQueue();
    expect(failed.single, isA<FormatException>());
    started.last.$2.complete('two');
    await pumpEventQueue();
    expect(shown, <String>['two']);
  });

  test('a closed view shows nothing and stops its job', () async {
    ask('1');
    ask('2');
    latest.close();
    await pumpEventQueue();
    expect(started, hasLength(1));
    expect(started.single.$2.isCompleted, isTrue);
    expect(shown, isEmpty);
    expect(failed, isEmpty);
  });
}
