import 'dart:io';
import 'dart:typed_data';

/// Pack [files] with tool/bundles.py into app/lib/assets/[name].gz.
void saveBundle(String name, Map<String, Uint8List> files) {
  final Directory work = Directory.systemTemp.createTempSync('bundle-');
  try {
    for (final MapEntry<String, Uint8List> file in files.entries) {
      File('${work.path}/${file.key}')
        ..createSync(recursive: true)
        ..writeAsBytesSync(file.value);
    }
    final ProcessResult result = Process.runSync(
      'python3',
      <String>['-B', '../tool/bundles.py', work.path, 'lib/assets/$name.gz'],
    );
    if (result.exitCode != 0) throw StateError('${result.stderr}');
    stdout.write(result.stdout);
  } finally {
    work.deleteSync(recursive: true);
  }
}
