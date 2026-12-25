import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iris_studio/code_editor.dart';
import 'package:iris_studio_desktop/code_editors.dart';

void main() {
  late Directory root;
  setUp(() => root = Directory.systemTemp.createTempSync('editors'));
  tearDown(() => root.deleteSync(recursive: true));

  void program(String path, {String script = 'exit 0'}) {
    final File file = File('${root.path}/$path')
      ..parent.createSync(recursive: true)
      ..writeAsStringSync('#!/bin/sh\n$script\n');
    if (!Platform.isWindows) Process.runSync('chmod', <String>['+x', file.path]);
  }

  Future<List<String>> names(Map<String, String> environment, {required bool windows}) async => <String>[
    for (final CodeEditor editor in await findPrograms(environment, windows: windows)) editor.name,
  ];

  test('Windows has its editors in the folders for programs', () async {
    program('local/Programs/Microsoft VS Code/Code.exe');
    program('all/Zed/Zed.exe');
    program('tools/codium/VSCodium.exe');
    final Map<String, String> environment = <String, String>{
      'LOCALAPPDATA': '${root.path}/local',
      'ProgramFiles': '${root.path}/all',
      'PATH': 'C:\\Windows;${root.path}/tools/codium/bin',
    };
    expect(await names(environment, windows: true), <String>['VSCode', 'VSCodium', 'Zed']);
    expect(await names(const <String, String>{}, windows: true), isEmpty);
  });

  group('Linux', () {
    test('has its editors on the path and in the folder of the user', () async {
      program('bin/code');
      program('home/.local/bin/zeditor');
      program('home/.local/share/flatpak/exports/bin/com.vscodium.codium');
      File('${root.path}/bin/code-insiders').writeAsStringSync('');
      expect(await names(<String, String>{'PATH': '/nowhere:${root.path}/bin', 'HOME': '${root.path}/home'}, windows: false),
          <String>['VSCode', 'VSCodium', 'Zed']);
    });

    test('has another zed that is no editor', () async {
      program('bin/zed', script: 'echo "zed: invalid option" >&2; exit 1');
      expect(await names(<String, String>{'PATH': '${root.path}/bin'}, windows: false), isEmpty);
      program('bin/zed', script: 'echo "Zed 1.28.1 /usr/libexec/zed-editor"');
      expect(await names(<String, String>{'PATH': '${root.path}/bin'}, windows: false), <String>['Zed']);
    });

    test('starts an editor with the path as it is', () async {
      final String log = '${root.path}/log', folder = '/packs/deep snow & ice';
      program('bin/code', script: 'printf "%s|%s" "\$#" "\$1" > "$log.new"; mv "$log.new" "$log"');
      final CodeEditor editor = (await findPrograms(<String, String>{'PATH': '${root.path}/bin'}, windows: false)).single;
      await editor.open(folder);
      for (int i = 0; !File(log).existsSync() && i < 200; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      expect(File(log).readAsStringSync(), '1|$folder');
    });
  }, skip: Platform.isWindows ? 'Needs a shell' : null);

  test('macOS finds and opens editors by their bundle', () async {
    final TestWidgetsFlutterBinding binding = TestWidgetsFlutterBinding.ensureInitialized();
    const MethodChannel channel = MethodChannel('iris.studio/editors');
    final List<Object?> opened = <Object?>[];
    binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (MethodCall call) async {
      if (call.method == 'find') {
        return (call.arguments as List<Object?>).where((Object? bundle) => bundle != 'com.vscodium').toList();
      }
      opened.add(call.arguments);
      if (opened.length > 1) throw PlatformException(code: 'editor', message: 'The editor is no longer on this Mac');
      return null;
    });
    addTearDown(() => binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null));
    final List<CodeEditor> found = await findCodeEditors();
    expect(<String>[for (final CodeEditor editor in found) editor.name], <String>['VSCode', 'VSCode Insiders', 'Zed', 'Zed Preview']);
    await found.first.open('/packs/frost/frost.code-workspace');
    expect(opened.single, <String>['com.microsoft.VSCode', '/packs/frost/frost.code-workspace']);
    await expectLater(found.first.open('/packs/frost'), throwsFormatException);
  }, skip: Platform.isMacOS ? null : 'Only macOS asks the system');
}
