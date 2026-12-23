import 'dart:async';
import 'dart:typed_data';

import 'package:iris_studio/noise.dart' show NoiseAtlas;
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/sketch_codec.dart';
import 'package:iris_studio/sketch_thread.dart';
import 'package:iris_studio/sketches.dart';
import 'package:test/test.dart';

typedef _Message = ({String op, int id, Parcel parcel});

/// A worker the test plays by hand.
class _Port implements SketchPort {
  final SketchPost answer;
  final void Function() fail;
  final List<_Message> heard = <_Message>[];
  bool closed = false;
  _Port(this.answer, this.fail);
  Iterable<_Message> get jobs => heard.where((_Message m) => m.op == 'noise');
  Iterable<String> get ops => heard.map((_Message m) => m.op);
  void done(_Message job, [String text = 'ok']) =>
      answer('done', job.id, Parcel(<String, dynamic>{'text': text}));
  @override
  void post(String op, int id, Parcel parcel) => heard.add((op: op, id: id, parcel: parcel));
  @override
  void close() => closed = true;
}

const Duration _beat = Duration(milliseconds: 20), _idle = Duration(milliseconds: 60), _long = Duration(minutes: 1);

class _Bench {
  final List<_Port> ports = <_Port>[];
  final bool refuse;
  int local = 0;
  final NoiseAtlas noise = NoiseAtlas();
  final Duration beat, idle;
  late final SketchThread thread = SketchThread(_open, noise, idle: idle, beat: beat);
  // A busy computer may take longer than a short beat to answer.
  _Bench({this.refuse = false, this.beat = _long, this.idle = _long});
  _Port get port => ports.last;

  Future<SketchPort?> _open(SketchPost receive, void Function() broken) async {
    if (refuse) return null;
    ports.add(_Port(receive, broken));
    return port;
  }

  SketchJob<String> run(String name, {Pack? pack}) => thread.run<String>(
    'noise', pack, () => Parcel(<String, dynamic>{'name': name}),
    (Parcel p) => p.meta['text'], () {
      local++;
      return SketchJob<String>(Future<String>.value('page $name'), () {});
    });

  Future<void> ready() async {
    await pumpEventQueue();
    port.answer('ready', 0, const Parcel(<String, dynamic>{}));
  }
}

Pack _pack(String text, {Map<String, List<int>> objects = const <String, List<int>>{}}) =>
    Pack('trial', <String, Uint8List>{
      'dimensions/trial.json': Uint8List.fromList(text.codeUnits),
      for (final MapEntry<String, List<int>> e in objects.entries)
        'objects/${e.key}.iob': Uint8List.fromList(e.value),
    });

void main() {
  test('jobs wait until the thread answers, then go in order', () async {
    final _Bench bench = _Bench();
    final SketchJob<String> first = bench.run('a'), second = bench.run('b');
    await pumpEventQueue();
    expect(bench.port.ops, <String>['start']);
    await bench.ready();
    expect(bench.port.jobs.map((_Message m) => m.parcel.meta['name']), <String>['a', 'b']);
    bench.port.done(bench.port.jobs.first, '1');
    bench.port.done(bench.port.jobs.last, '2');
    expect(await first.result, '1');
    expect(await second.result, '2');
    expect(bench.ports, hasLength(1));
  });

  test('a refused thread leaves every job to the page', () async {
    final _Bench bench = _Bench(refuse: true);
    expect(await bench.run('a').result, 'page a');
    expect(await bench.run('b').result, 'page b');
    expect(bench.local, 2);
    expect(bench.thread.refused, isTrue);
  });

  test('a thread that breaks before it answers counts as refused', () async {
    final _Bench bench = _Bench();
    final SketchJob<String> job = bench.run('a');
    await pumpEventQueue();
    bench.port.fail();
    expect(await job.result, 'page a');
    expect(bench.port.closed, isTrue);
    expect(await bench.run('b').result, 'page b');
    expect(bench.ports, hasLength(1));
  });

  test('a thread that never answers is given up', () async {
    final _Bench bench = _Bench(beat: _beat);
    expect(await bench.run('a').result, 'page a');
    expect(bench.port.closed, isTrue);
    expect(bench.thread.refused, isTrue);
  });

  test('a crash sends the job and its pack to a fresh thread once', () async {
    final _Bench bench = _Bench();
    final Pack pack = _pack('{}');
    final SketchJob<String> job = bench.run('a', pack: pack);
    await bench.ready();
    expect(bench.port.ops, <String>['start', 'pack', 'noise tiles', 'noise']);
    bench.port.fail();
    await bench.ready();
    expect(bench.ports, hasLength(2));
    expect(bench.ports.first.closed, isTrue);
    expect(bench.port.ops, <String>['start', 'pack', 'noise tiles', 'noise']);
    expect(bench.port.heard[1].parcel.toFiles().keys, contains(pack.dimension));
    bench.port.done(bench.port.jobs.single);
    expect(await job.result, 'ok');
    expect(bench.local, 0);
  });

  test('a second crash fails that job and spares the next one', () async {
    final _Bench bench = _Bench();
    final SketchJob<String> bad = bench.run('bad'), good = bench.run('good');
    final Future<void> failed = expectLater(bad.result, throwsA(isA<SketchStopped>()));
    await bench.ready();
    bench.port.fail();
    await bench.ready();
    bench.port.fail();
    await failed;
    await bench.ready();
    expect(bench.port.jobs.single.parcel.meta['name'], 'good');
    bench.port.done(bench.port.jobs.single);
    expect(await good.result, 'ok');
  });

  test('a thread that falls silent is replaced', () async {
    final _Bench bench = _Bench(beat: _beat);
    final SketchJob<String> job = bench.run('a');
    await bench.ready();
    final _Port silent = bench.port;
    while (bench.ports.length < 2) {
      await Future<void>.delayed(_beat);
    }
    expect(silent.ops, contains('ping'));
    expect(silent.closed, isTrue);
    await bench.ready();
    silent.done(silent.jobs.single, 'late');
    bench.port.done(bench.port.jobs.single);
    expect(await job.result, 'ok');
  });

  test('a slow job is left alone while the thread answers', () async {
    final _Bench bench = _Bench(beat: _beat);
    final SketchJob<String> job = bench.run('a');
    await bench.ready();
    for (int i = 0; i < 30; i++) {
      await Future<void>.delayed(_beat ~/ 2);
      bench.port.answer('pong', 0, const Parcel(<String, dynamic>{}));
    }
    expect(bench.ports, hasLength(1));
    bench.port.done(bench.port.jobs.single);
    expect(await job.result, 'ok');
  });

  test('a cancelled job is told to stop and its answer is dropped', () async {
    final _Bench bench = _Bench();
    final SketchJob<String> job = bench.run('a');
    final Future<void> cancelled = expectLater(job.result, throwsA(isA<SketchCancelled>()));
    await bench.ready();
    job.cancel();
    job.cancel();
    await cancelled;
    expect(bench.port.ops.where((String op) => op == 'cancel'), hasLength(1));
    bench.port.done(bench.port.jobs.single);
    await pumpEventQueue();
  });

  test('a job cancelled before the thread starts is never sent', () async {
    final _Bench bench = _Bench();
    final SketchJob<String> job = bench.run('a'), next = bench.run('b');
    final Future<void> cancelled = expectLater(job.result, throwsA(isA<SketchCancelled>()));
    job.cancel();
    await cancelled;
    await bench.ready();
    expect(bench.port.jobs.single.parcel.meta['name'], 'b');
    bench.port.done(bench.port.jobs.single);
    expect(await next.result, 'ok');
  });

  test('an idle thread closes and the next job starts another', () async {
    final _Bench bench = _Bench(idle: _idle);
    final Pack pack = _pack('{}');
    final SketchJob<String> job = bench.run('a', pack: pack);
    await bench.ready();
    bench.port.done(bench.port.jobs.single);
    await job.result;
    await Future<void>.delayed(_idle * 2);
    expect(bench.port.closed, isTrue);
    final SketchJob<String> next = bench.run('b', pack: pack);
    await bench.ready();
    expect(bench.ports, hasLength(2));
    expect(bench.port.ops, <String>['start', 'pack', 'noise tiles', 'noise']);
    bench.port.done(bench.port.jobs.single);
    expect(await next.result, 'ok');
  });

  test('a thread gets each noise tile once', () async {
    final _Bench bench = _Bench();
    final Pack pack = _pack('{}');
    Iterable<Iterable<String>> tiles() => bench.port.heard
        .where((_Message m) => m.op == 'noise tiles')
        .map((_Message m) => m.parcel.toFiles().keys);
    bench.noise
      ..names = <String>['IRIS', 'SIMPLEX']
      ..add(<String, Uint8List>{'IRIS': Uint8List(4)});
    unawaited(bench.run('a', pack: pack).result);
    unawaited(bench.run('b', pack: pack).result);
    await bench.ready();
    expect(tiles(), <List<String>>[<String>['IRIS']]);
    expect(bench.port.heard[2].parcel.meta['styles'], bench.noise.names);
    bench.noise.add(<String, Uint8List>{'SIMPLEX': Uint8List(4)});
    unawaited(bench.run('c', pack: pack).result);
    expect(tiles(), <List<String>>[<String>['IRIS'], <String>['SIMPLEX']]);
    bench.port.fail();
    await bench.ready();
    expect(tiles(), <List<String>>[<String>['IRIS', 'SIMPLEX']]);
    bench.port.jobs.toList().forEach(bench.port.done);
  });

  test('an answer names what it read, until a missing noise tile arrives', () async {
    final _Bench bench = _Bench();
    bench.noise.failed('CELLULAR');
    final Pack pack = _pack('{"a": 1, "b": 2}');
    final SketchJob<String> job = bench.run('a', pack: pack);
    await bench.ready();
    bench.port.answer('done', bench.port.jobs.single.id, Parcel(<String, dynamic>{
      'text': 'ok',
      'reads': <String, dynamic>{
        'all': false,
        'reads': <String, dynamic>{
          'dimensions/trial.json': <dynamic>['a'],
        },
      },
    }));
    await job.result;
    expect(job.inputs!.matches(_pack('{"a": 1, "b": 3}')), isTrue);
    expect(job.inputs!.matches(_pack('{"a": 2, "b": 2}')), isFalse);
    bench.noise.add(<String, Uint8List>{'CELLULAR': Uint8List(160 * 160)});
    expect(job.inputs!.matches(pack), isFalse);
  });

  test('a tile that arrives while its job runs drops the answer', () async {
    final _Bench bench = _Bench();
    bench.noise.failed('CELLULAR');
    final Pack pack = _pack('{}');
    final SketchJob<String> job = bench.run('a', pack: pack);
    await bench.ready();
    bench.noise.add(<String, Uint8List>{'CELLULAR': Uint8List(160 * 160)});
    bench.port.answer('done', bench.port.jobs.single.id, Parcel(<String, dynamic>{
      'text': 'ok',
      'reads': <String, dynamic>{'all': false, 'reads': <String, dynamic>{}},
    }));
    await job.result;
    expect(job.inputs!.matches(pack), isFalse);
  });

  test('preparing starts one thread, which rests like any other', () async {
    final _Bench bench = _Bench(idle: _idle);
    bench.thread.prepare();
    bench.thread.prepare();
    await bench.ready();
    expect(bench.ports, hasLength(1));
    expect(bench.port.ops, <String>['start']);
    await Future<void>.delayed(_idle * 2);
    expect(bench.port.closed, isTrue);
  });

  test('stopping while the thread loads closes it on arrival', () async {
    final _Bench bench = _Bench();
    final SketchJob<String> job = bench.run('a');
    final Future<void> cancelled = expectLater(job.result, throwsA(isA<SketchCancelled>()));
    bench.thread.stop();
    await cancelled;
    await pumpEventQueue();
    expect(bench.ports.every((_Port p) => p.closed), isTrue);
  });

  test('a new revision sends changed files and names replaced objects', () async {
    final _Bench bench = _Bench();
    final Pack first = _pack('{}', objects: <String, List<int>>{'oak': <int>[1], 'gone': <int>[2]});
    final Pack second = Pack('trial', <String, Uint8List>{
      ...first.files,
      '.iris/schema/biomes-schema.json': Uint8List(5),
      'biomes/a.json': Uint8List(3),
      'objects/oak.iob': Uint8List.fromList(<int>[3]),
      'objects/new.iob': Uint8List.fromList(<int>[4]),
    }..remove('objects/gone.iob'));
    bench.run('a', pack: first).result.ignore();
    bench.run('b', pack: second).result.ignore();
    bench.run('c', pack: first).result.ignore();
    await bench.ready();
    final List<_Message> packs = bench.port.heard.where((_Message m) => m.op == 'pack').toList();
    expect(packs, hasLength(2));
    expect(packs.first.parcel.toFiles().keys, <String>[first.dimension]);
    expect(packs.first.parcel.meta['stale'], isEmpty);
    expect(packs.last.parcel.toFiles().keys, <String>['biomes/a.json']);
    expect(packs.last.parcel.meta['stale'],
        unorderedEquals(<String>['objects/oak.iob', 'objects/new.iob', 'objects/gone.iob']));
    expect(bench.port.jobs.map((_Message m) => m.parcel.meta['pack']),
        <int>[packs.first.id, packs.last.id, packs.first.id]);
    bench.thread.stop();
  });

  test('a thread remembers four revisions', () async {
    final _Bench bench = _Bench();
    for (int i = 0; i < 5; i++) {
      bench.run('$i', pack: _pack('$i')).result.ignore();
    }
    await bench.ready();
    final List<_Message> packs = bench.port.heard.where((_Message m) => m.op == 'pack').toList();
    expect(packs.map((_Message m) => m.parcel.meta['drop']),
        <int?>[null, null, null, null, packs.first.id]);
    bench.thread.stop();
  });
}
