import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:iris_studio/server/storage_area.dart';
import 'package:iris_studio_desktop/server_file.dart';

void main() {
  late Directory support;
  late File file;
  setUp(() {
    support = Directory.systemTemp.createTempSync('studio-servers-');
    file = File('${support.path}/iris-servers.json');
  });
  tearDown(() => support.deleteSync(recursive: true));

  test('servers and tokens outlive the app', () {
    ServerFile(file)
      ..setItem('iris.servers', '[]')
      ..setItem('iris.token.1', 'é')
      ..setItem('iris.token.2', 'b')
      ..removeItem('iris.token.2');
    final ServerFile next = ServerFile(file);
    expect(next.getItem('iris.servers'), '[]');
    expect(next.getItem('iris.token.1'), 'é');
    expect(next.getItem('iris.token.2'), isNull);
    expect(jsonDecode(file.readAsStringSync()), <String, Object?>{'iris.servers': '[]', 'iris.token.1': 'é'});
    expect(support.listSync().single.path, file.path);
  });

  test('nobody else on this computer reads the file', () {
    ServerFile(file).setItem('iris.token.1', 'a');
    expect(file.statSync().mode & 0x1ff, 0x180);
    ServerFile(file).setItem('iris.token.1', 'b');
    expect(file.statSync().mode & 0x1ff, 0x180);
  }, testOn: '!windows');

  test('a second window that is open sees what the first one stored', () {
    final ServerFile one = ServerFile(file), two = ServerFile(file);
    one.setItem('a', '1');
    two.setItem('b', '2');
    expect(one.getItem('b'), '2');
    expect(two.getItem('a'), '1');
  });

  test('a file that is no list of servers starts again', () {
    for (final String broken in <String>['', '{"a":', '[1]', '{"a":1}']) {
      file.writeAsStringSync(broken);
      expect(ServerFile(file).getItem('a'), isNull, reason: broken);
      ServerFile(file).setItem('b', '2');
      expect(ServerFile(file).getItem('b'), '2');
    }
  });

  test('a folder that takes no file leaves the servers in memory', () {
    final StorageAreaKeyValueStore store = StorageAreaKeyValueStore(ServerFile(File('${support.path}/none/iris-servers.json')));
    store.write('a', '1');
    expect(store.read('a'), '1');
  });
}
