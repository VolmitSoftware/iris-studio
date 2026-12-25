import 'dart:io';

import 'package:flutter/services.dart';
import 'package:iris_studio/code_editor.dart';

/// An editor that Studio knows, and what each system calls it.
class KnownEditor {
  final String name;
  final bool workspace;

  /// The bundle identifier on macOS.
  final String bundle;

  /// The program on Windows, below the folder for programs.
  final String program;

  /// The commands on Linux, with the names that Flatpak gives them.
  final List<String> commands;
  const KnownEditor(this.name, this.bundle, this.program, this.commands, {this.workspace = true});
}

const List<KnownEditor> knownEditors = <KnownEditor>[
  KnownEditor('VSCode', 'com.microsoft.VSCode', 'Microsoft VS Code/Code.exe', <String>['code', 'com.visualstudio.code']),
  KnownEditor('VSCode Insiders', 'com.microsoft.VSCodeInsiders', 'Microsoft VS Code Insiders/Code - Insiders.exe',
      <String>['code-insiders', 'com.visualstudio.code.insiders']),
  KnownEditor('VSCodium', 'com.vscodium', 'VSCodium/VSCodium.exe', <String>['codium', 'com.vscodium.codium']),
  KnownEditor('Zed', 'dev.zed.Zed', 'Zed/Zed.exe', <String>['zeditor', 'zedit', 'dev.zed.Zed', 'zed'], workspace: false),
  KnownEditor('Zed Preview', 'dev.zed.Zed-Preview', 'Zed Preview/Zed.exe', <String>[], workspace: false),
];

/// The editors on this computer.
Future<List<CodeEditor>> findCodeEditors() async {
  if (!Platform.isMacOS) return findPrograms(Platform.environment, windows: Platform.isWindows);
  final List<String> there = await _MacEditor._channel.invokeListMethod<String>(
        'find',
        <String>[for (final KnownEditor editor in knownEditors) editor.bundle],
      ) ??
      const <String>[];
  return <CodeEditor>[
    for (final KnownEditor editor in knownEditors)
      if (there.contains(editor.bundle)) _MacEditor(editor),
  ];
}

/// The editors that [environment] leads to.
Future<List<CodeEditor>> findPrograms(Map<String, String> environment, {required bool windows}) async {
  final List<CodeEditor> found = <CodeEditor>[];
  for (final KnownEditor editor in knownEditors) {
    final String? program = windows ? _onWindows(environment, editor) : await _onLinux(environment, editor);
    if (program != null) found.add(_Program(editor, program));
  }
  return found;
}

String? _onWindows(Map<String, String> environment, KnownEditor editor) {
  final String exe = editor.program.split('/').last;
  return _firstWhere(<String>[
    if (environment['LOCALAPPDATA'] case final String home?) '$home/Programs/${editor.program}',
    if (environment['ProgramFiles'] case final String all?) '$all/${editor.program}',
    // Both editors put a folder for the command line on the path, beside the program itself.
    for (final String folder in (environment['PATH'] ?? '').split(';'))
      if (RegExp(r'^(.+)[\\/]bin[\\/]?$').firstMatch(folder)?.group(1) case final String root?) '$root/$exe',
  ], (FileStat file) => file.type == FileSystemEntityType.file);
}

Future<String?> _onLinux(Map<String, String> environment, KnownEditor editor) async {
  final String home = environment['HOME'] ?? '';
  final Set<String> folders = <String>{
    ...(environment['PATH'] ?? '').split(':').where((String folder) => folder.isNotEmpty),
    // A program from the menu of the desktop often misses these.
    '$home/.local/bin',
    '$home/.local/share/flatpak/exports/bin',
    '/var/lib/flatpak/exports/bin',
    '/snap/bin',
  };
  for (final String command in editor.commands) {
    final String? program = _firstWhere(
      folders.map((String folder) => '$folder/$command'),
      (FileStat file) => file.type == FileSystemEntityType.file && file.mode & 0x49 != 0,
    );
    if (program == null || command == 'zed' && !await _isZed(program)) continue;
    return program;
  }
  return null;
}

/// ZFS has a command called zed too.
Future<bool> _isZed(String program) async {
  try {
    final ProcessResult answer =
        await Process.run(program, const <String>['--version']).timeout(const Duration(seconds: 5));
    return '${answer.stdout}'.startsWith('Zed ');
  } on Exception {
    return false;
  }
}

String? _firstWhere(Iterable<String> paths, bool Function(FileStat file) fits) {
  for (final String path in paths) {
    if (fits(FileStat.statSync(path))) return path;
  }
  return null;
}

class _Program extends CodeEditor {
  final String program;
  _Program(KnownEditor editor, this.program) : super(editor.name, workspace: editor.workspace);

  @override
  Future<void> open(String path) => Process.start(program, <String>[path], mode: ProcessStartMode.detached);
}

/// Opened by the system, because the sandbox lets Studio start no other program.
class _MacEditor extends CodeEditor {
  static const MethodChannel _channel = MethodChannel('iris.studio/editors');
  final String _bundle;
  _MacEditor(KnownEditor editor) : _bundle = editor.bundle, super(editor.name, workspace: editor.workspace);

  @override
  Future<void> open(String path) async {
    try {
      await _channel.invokeMethod<void>('open', <String>[_bundle, path]);
    } on PlatformException catch (error) {
      throw FormatException(error.message ?? error.code);
    }
  }
}
