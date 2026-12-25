import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/iris_release.dart';
import 'package:iris_studio/pack.dart';

import 'desk.dart';
import 'desktop_widgets.dart';

const String _main = 'dimensions/frost.json';

/// Iris on a server, with its answers to one paired Studio.
class _Server extends DeskHost {
  Pack pack;

  /// What the studio worlds answer to the next Apply. Null when none is open.
  List<String>? hotload;
  _Server(this.pack);
  static final String _key = base64Url.encode(List<int>.filled(32, 7)).replaceAll('=', '');
  static final String _fingerprint = 'sha256:${sha256.convert(List<int>.filled(32, 7))}';
  static final String _expires = DateTime.now().toUtc().add(const Duration(minutes: 10)).toIso8601String();

  @override
  Future<Uint8List?> pick(String kind) async {
    final String code = jsonEncode(<String, dynamic>{
      'v': 1,
      'directUrl': 'http://127.0.0.1:1234',
      'scopes': <String>['read', 'apply'],
      'folders': <String>['frost'],
      'serverKey': _key,
      'secret': _key,
      'tokenId': 'tok_abcdefgh',
      'fingerprint': _fingerprint,
      'expiresAt': _expires,
    });
    return utf8.encode('IRS1.${base64Url.encode(utf8.encode(code)).replaceAll('=', '')}');
  }

  @override
  Future<(int, String)> direct(Uri uri, {String? body, String? bearer}) async {
    final Map<String, dynamic>? answer = switch (uri.path) {
      '/iris/v1/pair' => <String, dynamic>{
        'token': 'irs_tok_abcdefgh.$_key',
        'expiresAt': _expires,
        'pack': 'frost',
        'fingerprint': _fingerprint,
        'version': irisVersion,
        'apply': true,
      },
      '/iris/v1/project' => _copy(),
      '/iris/v1/apply' => _apply(jsonDecode(body!) as Map<String, dynamic>),
      _ => null,
    };
    return answer == null ? (404, '{}') : (200, jsonEncode(answer));
  }

  Map<String, dynamic> _copy() {
    final Uint8List bytes = pack.zip();
    return <String, dynamic>{
      'pack': 'frost',
      'archive': base64Encode(bytes),
      'revision': sha256.convert(bytes).toString(),
    };
  }

  Map<String, dynamic> _apply(Map<String, dynamic> request) {
    pack = pack.edit(<String, Uint8List?>{
      for (final MapEntry<String, dynamic> file in (request['files'] as Map<String, dynamic>).entries)
        file.key: file.value == null ? null : base64Decode(file.value as String),
    });
    return <String, dynamic>{
      'pack': 'frost',
      'backup': 'frost-1',
      'revision': _copy()['revision'],
      'hotload': ?hotload,
    };
  }
}

void main() {
  late _Server server;
  late Desk desk;

  Future<void> rest(WidgetTester tester) async {
    for (int i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 400));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    }
  }

  Future<void> connect(WidgetTester tester) async {
    server = _Server((Creation(Foundation.blank)
          ..key = 'frost'
          ..name = 'Frost')
        .build());
    desk = Desk(tester, host: server);
    await desk.start(server.pack);
    await rest(tester);
    await desk.press('Iris');
    await desk.press('Connection');
    await desk.press('Connect to server');
    expect(find.textContaining('Bukkit', findRichText: true), findsNothing);
    await desk.press('Open .pair file');
    await rest(tester);
    await desk.press('Open server draft');
    await rest(tester);
    await desk.press('Agent access (MCP)');
    await desk.press('Edit draft');
    await desk.press('Close');
  }

  Future<void> apply(WidgetTester tester, String name) async {
    final Pack before = desk.pack;
    final Future<String?> done = server.agent.draft!.edit!(before, before.write(_main, <String, dynamic>{
      ...jsonDecode(utf8.decode(before.files[_main]!)) as Map<String, dynamic>,
      'name': name,
    }));
    await rest(tester);
    expect(await done, isNull);
    await desk.press('Iris');
    await desk.press('Server changes');
    await desk.press('Review Apply');
    await desk.press('Replace these files on the server');
    await desk.press('Apply to server');
    await rest(tester);
    expect(server.pack.files, desk.pack.files);
  }

  testWidgets('an Apply shows why a studio world did not reload and opens the setting', (WidgetTester tester) async {
    await connect(tester);
    server.hotload = <String>["Studio pack update is invalid: Dimension 'frost' regions must list a region."];
    await apply(tester, 'One');
    expect(desk.has('Studio world not reloaded   ·   1'), isTrue);
    await desk.press('Edit Dimension One Regions');
    expect(desk.has('Studio world not reloaded   ·   1'), isFalse);

    server.hotload = <String>[];
    await apply(tester, 'Two');
    expect(desk.has('Studio world not reloaded   ·   1'), isFalse);
    expect(find.textContaining('Studio world reloaded.', findRichText: true), findsOneWidget);
    server.hotload = null;
    await apply(tester, 'Three');
    expect(find.textContaining('Studio world', findRichText: true), findsNothing);
    await desk.close();
  });
}
