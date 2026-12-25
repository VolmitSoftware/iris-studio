import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:hooks/hooks.dart';

/// Compiles shaders/ into the asset that pubspec.yaml lists. Flutter runs this
/// before it collects the assets of a build, a run or a test.
Future<void> main(List<String> args) => build(args, (BuildInput input, BuildOutputBuilder output) async {
  final Directory shaders = Directory.fromUri(input.packageRoot.resolve('shaders/'));
  final List<File> files = shaders.listSync().whereType<File>().toList()
    ..sort((File a, File b) => a.path.compareTo(b.path));
  final Map<String, Map<String, String>> stages = <String, Map<String, String>>{
    for (final File file in files)
      if (_stage(file) case final String stage?)
        file.uri.pathSegments.last: <String, String>{'type': stage, 'file': file.path},
  };
  final File bundle = File.fromUri(input.packageRoot.resolve('build/region.shaderbundle'));
  final File fresh = File.fromUri(input.outputDirectory.resolve('region.shaderbundle'));
  final File compiler = _compiler();
  final ProcessResult result = await Process.run(compiler.path, <String>[
    '--sl=${fresh.path}',
    '--shader-bundle=${jsonEncode(stages)}',
    '--include=${shaders.path}',
    // Every backend compiles, and integers in shaders need at least this one.
    '--gles-language-version=300',
  ]);
  if (result.exitCode != 0) throw ProcessException('impellerc', <String>[], '${result.stderr}', result.exitCode);
  if (!bundle.existsSync() || !_same(bundle.readAsBytesSync(), fresh.readAsBytesSync())) {
    bundle.parent.createSync(recursive: true);
    // A file from after the start of this hook would count as a change to its input.
    fresh.setLastModifiedSync(<File>[compiler, ...files].map((File file) => file.lastModifiedSync()).reduce(_later));
    fresh.renameSync(bundle.path);
  }
  // With the bundle itself, so that a deleted build folder brings it back.
  output.dependencies.addAll(<Uri>[shaders.uri, for (final File file in <File>[compiler, ...files, bundle]) file.uri]);
});

String? _stage(File file) =>
    file.path.endsWith('.vert') ? 'vertex' : file.path.endsWith('.frag') ? 'fragment' : null;

DateTime _later(DateTime a, DateTime b) => a.isAfter(b) ? a : b;

bool _same(Uint8List a, Uint8List b) {
  if (a.length != b.length) return false;
  for (int i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// impellerc comes with the Flutter SDK whose Dart runs this hook.
File _compiler() {
  final Directory engines = Directory.fromUri(Uri.file(Platform.resolvedExecutable).resolve('../../artifacts/engine/'));
  final String name = Platform.isWindows ? 'impellerc.exe' : 'impellerc';
  for (final String machine in <String>['x64', 'arm64']) {
    final String host = Platform.isMacOS ? 'darwin' : Platform.operatingSystem;
    final File file = File.fromUri(engines.uri.resolve('$host-$machine/$name'));
    if (file.existsSync()) return file;
  }
  throw FileSystemException('The Flutter SDK has no $name', engines.path);
}
