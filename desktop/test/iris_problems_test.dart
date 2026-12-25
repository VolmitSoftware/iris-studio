import 'package:flutter_test/flutter_test.dart';
import 'package:iris_studio_desktop/iris_java.dart';

void main() {
  late IrisProblems problems;
  setUp(() => problems = IrisProblems('/tmp/preview'));

  test('what Iris says of a pack is told in its own words, each once', () {
    <String>[
      '[12:01:02 ERROR]: [Iris] Failed to warm the cache',
      "[studio] pack error: Biome 'estranged/baobab-grove' terrain3D.densityStyle.style is not a known noise style.",
      '[studio] pack error: caves/tube.json tunnel.width is 0; it must be at least 1',
      '[studio] pack error: caves/tube.json tunnel.width is 0; it must be at least 1',
    ].forEach(problems.add);
    expect(
      problems.describe('java.lang.IllegalStateException: Pack validation blocked generation.\n\tat art.arcane.iris.Probe.run(Probe.java:9)'),
      "Biome 'estranged/baobab-grove' terrain3D.densityStyle.style is not a known noise style.\n"
      'caves/tube.json tunnel.width is 0; it must be at least 1',
    );
  });
  test('the pack is heard over a long log', () {
    for (int i = 0; i < 30; i++) {
      problems.add('[Iris] Failed attempt $i');
    }
    problems.add('[studio] pack error: biomes/a.json has no layers');
    expect(problems.describe(), 'biomes/a.json has no layers');
  });
  test('a trace gives its cause without the names of classes', () {
    expect(
      problems.describe(
        'java.util.concurrent.CompletionException: java.lang.IllegalStateException: no biome here\n'
        '\tat java.base/java.util.concurrent.CompletableFuture.encodeThrowable(CompletableFuture.java:368)\n'
        '\tat art.arcane.iris.FailedException.<init>(FailedException.java:3)\n'
        'Caused by: java.lang.IllegalStateException: no biome here\n'
        '\t... 7 more\n',
      ),
      'no biome here',
    );
    expect(
      problems.describe(
        'java.lang.IllegalStateException: Preview failed\n'
        '\tat art.arcane.iris.Probe.run(Probe.java:9)\n'
        '\tSuppressed: java.io.IOException: the folder is gone\n'
        '\t\tat art.arcane.iris.Probe.close(Probe.java:12)\n'
        '\tCaused by: java.io.IOException: no room beside it\n'
        'Caused by: java.lang.IllegalStateException: no biome here\n'
        '\tat art.arcane.iris.Probe.pick(Probe.java:20)\n'
        '\tSuppressed: java.io.IOException: the stream failed\n'
        '\t\tCaused by: java.io.IOException: Broken pipe\n'
        '\t\t... 3 more\n',
      ),
      'no biome here',
      reason: 'what fails while Java cleans up is not the cause',
    );
    expect(problems.describe('java.lang.NullPointerException\n\tat art.arcane.iris.Probe.run(Probe.java:9)'), 'NullPointerException');
  });
  test('lines of the log lose their marks and the folder of the preview', () {
    problems
      ..add('[12:01:02 ERROR]: [Iris] Failed to read /tmp/preview/biomes/a.json')
      ..add('Loading 4 biomes')
      ..add('\tSuppressed: java.io.IOException: Stream closed');
    expect(problems.describe(), 'Failed to read biomes/a.json');
    problems.clear();
    expect(problems.describe(), isNull);
  });
}
