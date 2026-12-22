import 'dart:convert';
import 'dart:io';

import 'package:iris_studio/iris_release.dart';
import 'package:test/test.dart';

void main() {
  test('the MCP adapter reports the Studio version', () async {
    final Process adapter = await Process.start(Platform.resolvedExecutable, <String>['../tool/iris_studio_mcp.dart']);
    adapter.stdin.writeln(jsonEncode(<String, Object>{
      'jsonrpc': '2.0',
      'id': 1,
      'method': 'initialize',
      'params': <String, Object>{'protocolVersion': '2025-06-18'},
    }));
    await adapter.stdin.close();
    final String line = await adapter.stdout.transform(utf8.decoder).transform(const LineSplitter()).first;
    final Map<String, Object?> reply = jsonDecode(line) as Map<String, Object?>;
    expect(reply['result'], containsPair('serverInfo', <String, String>{'name': 'iris-studio', 'version': irisVersion}));
    adapter.kill();
    await adapter.exitCode;
  });
}
