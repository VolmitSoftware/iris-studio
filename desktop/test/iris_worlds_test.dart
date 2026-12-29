@TestOn('!windows')
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:iris_studio/host.dart';
import 'package:iris_studio/iris_release.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio_desktop/iris_java.dart';
import 'package:iris_studio_desktop/iris_worlds.dart';
import 'package:iris_studio_desktop/preview_inputs.dart';
import 'package:iris_studio_desktop/process_noise.dart';

/// Speaks the protocol of StudioServer. A pack names its behavior in the file "mark".
const String _iris = r'''#!/bin/sh
log="$(cd "$(dirname "$0")/../.." && pwd)/log"
say() { echo "$1" >> "$log"; }
for folder; do :; done
if [ "$(ls -A "$folder")" != home ] || [ -n "$(ls -A "$folder/home")" ]; then
  echo "failed: not a new folder"
  exit 1
fi
cd "$folder"
echo STUDIO_STARTED
say "start"
slow=
while read -r command name first rest; do
  case $command in
    open)
      mark=$(cat "$name/input/mark")
      say "open $name $mark $rest"
      land="$name/input/land/hills/world.land"
      [ -f "$land" ] && say "land $name $(cat "$land")"
      if [ "$mark" = broken ]; then
        echo "[studio] pack error: biomes/a.json has no layers"
        echo "STUDIO_FAILED $name $(printf 'java.lang.IllegalStateException: closed' | base64)"
      else
        echo "STUDIO_LOADED $name"
      fi;;
    run)
      say "run $name $first $rest"
      mkdir -p "$name"
      [ "$mark" = broken ] && first=fail
      case $first in
        hold) ;;
        stream) printf one > "$name/preview.bin"; echo "STUDIO_PART $name";;
        crash) echo "java.lang.OutOfMemoryError: heap"; exit 1;;
        fail) echo "STUDIO_FAILED $name $(printf 'no biome here' | base64)";;
        same) case $rest in *known) echo "STUDIO_UNCHANGED $name";; *) printf same > "$name/preview.bin"; echo "STUDIO_READY $name";; esac;;
        *) echo "STUDIO_PROGRESS $name Planning"; printf '%s' "$mark $first" > "$name/preview.bin"; echo "STUDIO_READY $name";;
      esac;;
    more)
      say "more $name"
      if [ "$(cat "$name/preview.bin")" = one ]; then
        printf two > "$name/preview.bin"; echo "STUDIO_PART $name"
      else
        printf three > "$name/preview.bin"; echo "STUDIO_READY $name"
      fi;;
    stop) say "stop $name"; echo "STUDIO_STOPPED $name";;
    close) say "close";;
    warm) say "warm";;
    maps)
      say "maps"
      [ "$name" = AAAAAAAA ] && exit 1
      echo "STUDIO_MAPS $name";;
  esac
done
say "end"
''';

void main() {
  late Directory home;
  late IrisWorlds worlds;

  setUp(() async {
    home = Directory((await Directory.systemTemp.createTemp('iris-worlds-test-')).resolveSymbolicLinksSync());
    final File java = File('${home.path}/runtime/bin/java');
    await java.create(recursive: true);
    await java.writeAsString(_iris);
    expect((await Process.run('chmod', <String>['+x', java.path])).exitCode, 0);
    await File('${home.path}/lib/core-$irisVersion.jar').create(recursive: true);
    worlds = IrisWorlds(IrisJava(home.path), PreviewInputs());
  });
  tearDown(() async {
    await worlds.close();
    await worlds.inputs.clear();
    await home.delete(recursive: true);
  });

  Pack pack(String mark) => Pack('test', <String, Uint8List>{'mark': utf8.encode(mark)});
  List<String> log() {
    final File file = File('${home.path}/log');
    return file.existsSync() ? file.readAsLinesSync() : <String>[];
  }

  Future<void> until(bool Function() done) async {
    final Stopwatch watch = Stopwatch()..start();
    while (!done()) {
      if (watch.elapsed > const Duration(seconds: 10)) fail('Waited too long. Iris got ${log()}');
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
  }

  Future<String> ask(WorldView view, Pack pack, String command, {int? seed = 1, Report? report}) =>
      view.request(pack, seed, command, report, (_, Uint8List bytes) async => utf8.decode(bytes));

  test('views of one pack and seed share a world', () async {
    final Pack plains = pack('plains');
    final WorldView map = worlds.view(), terrain = worlds.view();
    expect(
      await Future.wait(<Future<String>>[ask(map, plains, 'map'), ask(terrain, plains, 'region')]),
      <String>['plains map', 'plains region'],
    );
    expect(log().where((String line) => line == 'start'), hasLength(1));
    expect(log().where((String line) => line.startsWith('open')), <String>['open w1 plains 1']);
  });

  test('cancelling from a staging callback leaves the same world available', () async {
    final WorldView view = worlds.view();
    final Pack plains = pack('plains');
    await expectLater(ask(view, plains, 'map', report: (String text, [double? fraction]) {
      if (fraction == 1) view.stop();
    }), throwsA(isA<PreviewCancelled>()));
    expect(await ask(view, plains, 'region'), 'plains region');
    expect(log().where((String line) => line.startsWith('open')), <String>['open w1 plains 1']);
  });

  group('an answer in parts', () {
    Future<String> stream(WorldView view, Pack pack, Future<void> Function(String part) take) => view.request(pack, 1, 'stream', null,
        (_, Uint8List bytes) async => utf8.decode(bytes), take: (Uint8List part) => take(utf8.decode(part)));

    test('comes one after the other, each once the last is taken', () async {
      final List<String> parts = <String>[];
      final Completer<void> first = Completer<void>();
      final Future<String> last = stream(worlds.view(), pack('plains'), (String part) async {
        parts.add(part);
        if (part == 'one') await first.future;
      });
      await until(() => parts.isNotEmpty);
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(parts, <String>['one']);
      expect(log().where((String line) => line.startsWith('more')), isEmpty);
      first.complete();
      expect(await last, 'three');
      expect(parts, <String>['one', 'two']);
      expect(log().where((String line) => line.startsWith('more')), hasLength(2));
    });

    test('ends with its view', () async {
      final WorldView view = worlds.view();
      final Pack plains = pack('plains');
      int parts = 0;
      final Completer<void> taking = Completer<void>();
      final Future<void> cancelled = expectLater(stream(view, plains, (String part) {
        parts++;
        return taking.future;
      }), throwsA(isA<PreviewCancelled>()));
      await until(() => parts == 1);
      view.stop();
      await cancelled;
      taking.complete();
      expect(await ask(view, plains, 'map'), 'plains map');
      expect(parts, 1);
      expect(log().where((String line) => line.startsWith('more')), isEmpty);
      expect(log().where((String line) => line == 'start'), hasLength(1));
    });

    test('fails when a part cannot be read', () async {
      final WorldView view = worlds.view();
      final Pack plains = pack('plains');
      await expectLater(stream(view, plains, (String part) => throw const FormatException('Broken part')), throwsFormatException);
      expect(await ask(view, plains, 'map'), 'plains map');
    });
  });

  test('a changed pack or seed opens a new world in the warm process', () async {
    final WorldView view = worlds.view();
    final Pack plains = pack('plains');
    expect(await ask(view, plains, 'map'), 'plains map');
    expect(await ask(view, pack('hills'), 'map'), 'hills map');
    expect(await ask(view, plains, 'map', seed: 2), 'plains map');
    expect(log().where((String line) => !line.startsWith('run')), <String>[
      'start',
      'open w1 plains 1',
      'open w2 hills 1',
      'open w3 plains 2',
    ]);
  });

  test('Iris gets the land that a region takes from another dimension, and again once it is another', () async {
    const String hills = 'land/hills/world.land';
    String land = 'one';
    worlds.lands = (String file) async => file == hills ? utf8.encode(land) : null;
    final WorldView view = worlds.view();
    final Pack borrowing =
        pack('plains').write('regions/hills.json', <String, dynamic>{'land': <String, dynamic>{'dimension': 'hills:world'}});
    await ask(view, borrowing, 'map');
    land = 'two';
    await ask(view, borrowing, 'region');
    final Pack renewed = History(borrowing).reland(1).$1.current;
    await ask(view, renewed, 'map');
    expect(log().where((String line) => line.startsWith('land')), <String>['land w1 one', 'land w2 two']);
    expect(renewed.files.keys, isNot(contains(hills)));
  });

  test('a cancelled request ends at once and keeps the process', () async {
    final WorldView view = worlds.view();
    final Pack plains = pack('plains');
    final Future<String> held = ask(view, plains, 'hold');
    final Future<void> cancelled = expectLater(held, throwsA(isA<PreviewCancelled>()));
    await until(() => log().any((String line) => line.startsWith('run v1 hold')));
    view.stop();
    await cancelled;
    expect(await ask(view, plains, 'map'), 'plains map');
    expect(log().where((String line) => line == 'start'), hasLength(1));
    expect(log(), contains('stop v1'));
  });

  test('a request that has not reached Iris is dropped', () async {
    final WorldView view = worlds.view();
    final Pack plains = pack('plains');
    final Future<void> cancelled = expectLater(ask(view, plains, 'hold'), throwsA(isA<PreviewCancelled>()));
    expect(await ask(view, plains, 'map'), 'plains map');
    await cancelled;
    expect(log().where((String line) => line.startsWith('run')), <String>['run v1 map ']);
  });

  test('a second pack starts its own process while the first is busy', () async {
    final WorldView first = worlds.view(), second = worlds.view();
    final Future<void> cancelled = expectLater(ask(first, pack('plains'), 'hold'), throwsA(isA<PreviewCancelled>()));
    await until(() => log().any((String line) => line.startsWith('run v1 hold')));
    expect(await ask(second, pack('hills'), 'map'), 'hills map');
    expect(log().where((String line) => line == 'start'), hasLength(2));
    first.stop();
    await cancelled;
  });

  test('views that stop just after an edit leave their process to the edit', () async {
    final WorldView first = worlds.view(), second = worlds.view();
    final Future<void> cancelled = expectLater(ask(first, pack('plains'), 'hold'), throwsA(isA<PreviewCancelled>()));
    await until(() => log().any((String line) => line.startsWith('run v1 hold')));
    final Future<String> next = ask(second, pack('hills'), 'map');
    await Future<void>.delayed(const Duration(milliseconds: 20));
    first.stop();
    await cancelled;
    expect(await next, 'hills map');
    expect(log().where((String line) => line == 'start'), hasLength(1));
  });

  test('a world opens before a view asks', () async {
    final Pack plains = pack('plains');
    worlds.warm(plains, 1);
    await until(() => log().contains('open w1 plains 1'));
    worlds.warm(plains, 1);
    expect(await ask(worlds.view(), plains, 'map'), 'plains map');
    worlds.warm(pack('hills'), 1);
    await until(() => log().contains('open w2 hills 1'));
    await until(() => log().last == 'warm');
    expect(log().where((String line) => line.startsWith('open')), hasLength(2));
  });

  test('a request about the pack alone uses the world of any seed', () async {
    final WorldView view = worlds.view();
    final Pack plains = pack('plains'), hills = pack('hills');
    expect(await ask(view, plains, 'map', seed: 5), 'plains map');
    expect(await ask(view, plains, 'model', seed: null), 'plains model');
    expect(await ask(view, hills, 'model', seed: null), 'hills model');
    expect(await ask(view, hills, 'map', seed: 5), 'hills map');
    expect(log().where((String line) => line.startsWith('open')), <String>['open w1 plains 5', 'open w2 hills 5']);
  });

  test('a broken pack names its problem, and the repaired one works', () async {
    final WorldView view = worlds.view();
    await expectLater(
      ask(view, pack('broken'), 'map'),
      throwsA(isA<StateError>().having((StateError error) => error.message, 'message', 'biomes/a.json has no layers')),
    );
    expect(await ask(view, pack('plains'), 'map'), 'plains map');
    expect(log().where((String line) => line == 'start'), hasLength(1));
  });

  test('a failed request names its reason and leaves the world open', () async {
    final WorldView view = worlds.view();
    final Pack plains = pack('plains');
    await expectLater(
      ask(view, plains, 'fail'),
      throwsA(isA<StateError>().having((StateError error) => error.message, 'message', 'no biome here')),
    );
    expect(await ask(view, plains, 'map'), 'plains map');
    expect(log().where((String line) => line.startsWith('open')), hasLength(1));
  });

  test('a crash names its reason, and the next request starts Iris again', () async {
    final WorldView view = worlds.view();
    final Pack plains = pack('plains');
    await expectLater(
      ask(view, plains, 'crash'),
      throwsA(isA<StateError>().having((StateError error) => error.message, 'message', contains('OutOfMemoryError'))),
    );
    expect(await ask(view, plains, 'map'), 'plains map');
    expect(log().where((String line) => line == 'start'), hasLength(2));
  });

  test('an unchanged partial answer is not read again', () async {
    final WorldView view = worlds.view();
    final Pack plains = pack('plains');
    int read = 0;
    Future<String> frame(Pack pack) => view.request(pack, 1, 'same', null, (_, Uint8List bytes) async {
      read++;
      return utf8.decode(bytes);
    }, partial: (_) => true);
    final String first = await frame(plains);
    expect(identical(await frame(plains), first), isTrue);
    expect(read, 1);
    // Another world never repeats the answer of the one before.
    await frame(pack('hills'));
    expect(read, 2);
    expect(log().where((String line) => line.startsWith('run')), <String>['run v1 same ', 'run v1 same known', 'run v1 same ']);
  });

  test('noise and land need no world', () async {
    final List<Uint8List> asked = <Uint8List>[for (final int pack in <int>[7, 8]) ProcessNoise.forget(pack)];
    final List<String?> answers = await Future.wait(<Future<String?>>[worlds.maps(7, asked[0]), worlds.maps(8, asked[1])]);
    expect(answers.map((String? line) => ProcessNoise.packOf(line!)), <int>[7, 8]);
    expect(log(), <String>['start', 'maps', 'maps']);
    expect(await ask(worlds.view(), pack('plains'), 'map'), 'plains map');
    expect(log().where((String line) => line == 'start'), hasLength(1));
  });

  test('a pack hears once that its process is gone', () async {
    final Uint8List crash = ascii.encode('maps AAAAAAAA\n'), usual = ProcessNoise.forget(3);
    expect(await worlds.maps(3, crash), isNull);
    await until(() => log().isNotEmpty);
    expect(await worlds.maps(3, usual), isNull);
    expect(await worlds.maps(3, usual), isNotNull);
    expect(log().where((String line) => line == 'start'), hasLength(2));
  });

  test('progress reaches the view that asked', () async {
    final List<String> first = <String>[], second = <String>[];
    final Pack plains = pack('plains');
    await ask(worlds.view(), plains, 'map', report: (String text, [double? _]) => first.add(text));
    expect(first, containsAllInOrder(<String>['Loading terrain', 'Planning', 'Rendering preview']));
    await ask(worlds.view(), plains, 'map', report: (String text, [double? _]) => second.add(text));
    expect(second, isNot(contains('Loading terrain')));
  });

  test('an unused world is closed, and its process serves the next one', () async {
    await runZoned(
      () async {
        final WorldView view = worlds.view();
        final Pack plains = pack('plains');
        expect(await ask(view, plains, 'map'), 'plains map');
        await until(() => log().contains('close'));
        // An edit alone does not bring it back.
        worlds.warm(pack('hills'), 1);
        expect(await ask(view, plains, 'map'), 'plains map');
        expect(log().where((String line) => line == 'start' || line.startsWith('open')), <String>[
          'start',
          'open w1 plains 1',
          'open w2 plains 1',
        ]);
      },
      zoneSpecification: ZoneSpecification(
        createTimer: (Zone self, ZoneDelegate parent, Zone zone, Duration duration, void Function() run) =>
            parent.createTimer(zone, duration == const Duration(minutes: 3) ? const Duration(milliseconds: 200) : duration, run),
      ),
    );
  });

  test('closing ends every process and removes its files', () async {
    Set<String> folders() => <String>{
      for (final FileSystemEntity entity in Directory.systemTemp.listSync())
        if (entity.path.contains('iris-preview-')) entity.path,
    };
    final Set<String> before = folders();
    final WorldView view = worlds.view();
    final Future<void> cancelled = expectLater(ask(view, pack('plains'), 'hold'), throwsA(isA<PreviewCancelled>()));
    await until(() => log().any((String line) => line.startsWith('run v1 hold')));
    expect(folders().difference(before), isNotEmpty);
    await worlds.close();
    await cancelled;
    expect(folders().difference(before), isEmpty);
    expect(log().last, 'end');
  });
}
