import 'dart:convert';
import 'dart:io';

import 'package:iris_studio/iris_data.dart' show MapTile;
import 'package:iris_studio/iris_options.dart' show mapTiles;
import 'package:iris_studio/iris_release.dart';
import 'package:test/test.dart';

/// What the adapter answers to [method].
Future<Map<String, dynamic>> _ask(String method, [Map<String, Object> params = const <String, Object>{}]) async {
  final Process adapter = await Process.start(Platform.resolvedExecutable, <String>['../tool/iris_studio_mcp.dart']);
  adapter.stdin.writeln(jsonEncode(<String, Object>{'jsonrpc': '2.0', 'id': 1, 'method': method, 'params': params}));
  await adapter.stdin.close();
  final String line = await adapter.stdout.transform(utf8.decoder).transform(const LineSplitter()).first;
  adapter.kill();
  await adapter.exitCode;
  return (jsonDecode(line) as Map<String, dynamic>)['result'] as Map<String, dynamic>;
}

void main() {
  test('the MCP adapter reports the Studio version', () async {
    final Map<String, dynamic> result = await _ask('initialize', <String, Object>{'protocolVersion': '2025-06-18'});
    expect(result, containsPair('serverInfo', <String, String>{'name': 'iris-studio', 'version': irisVersion}));
  });

  test('the MCP adapter offers the maps of Iris', () async {
    final List<dynamic> tools = (await _ask('tools/list'))['tools'] as List<dynamic>;
    final Map<String, dynamic> map = tools.cast<Map<String, dynamic>>().singleWhere(
      (Map<String, dynamic> tool) => tool['name'] == 'iris_map',
    );
    expect(map['inputSchema']['properties']['layer']['enum'], <String>[for (final MapTile tile in mapTiles) tile.id]);
  });
}
