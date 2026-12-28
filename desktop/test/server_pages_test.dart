import 'dart:typed_data';
import 'dart:ui' show Size;

import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:iris_studio/server/server_hub.dart';
import 'package:iris_studio/server/transport.dart' show ConnectionPath;

import 'desktop_widgets.dart';
import 'server_desk.dart';

const Size phone = Size(390, 844);

MemoryIris iris([List<String> packs = const <String>['frost']]) => MemoryIris(<String, Map<String, Uint8List>>{
  for (final String pack in packs) pack: madePack(pack, '${pack[0].toUpperCase()}${pack.substring(1)}'),
});

void main() {
  late ServerDesk desk;

  Future<void> begin(WidgetTester tester, MemoryIris server, {bool paired = true, Size size = const Size(1500, 1000)}) async {
    desk = ServerDesk(tester, ServerHost(server, paired: paired));
    await desk.begin(size: size);
  }

  Future<void> link(String link) async {
    desk.server.pair!(link);
    await desk.settle();
  }

  ServerState state() => desk.server.servers.state(desk.server.servers.servers.single.id);

  group('the pairing page', () {
    testWidgets('one link and one press open the only pack', (WidgetTester tester) async {
      await begin(tester, iris(), paired: false);
      await link(fakeCode(label: 'laptop'));
      expect(desk.has('Pair Twin Peaks'), isTrue);
      expect(desk.shows('Works until'), isTrue);
      for (final String scope in <String>['Read packs', 'Monitor the server', 'Control pregeneration', 'Apply packs']) {
        expect(desk.shows(scope), isTrue, reason: scope);
      }
      expect(desk.has('Remember this browser'), isTrue);
      expect(desk.shows(fakeFingerprint), isFalse, reason: 'Details are folded');
      await desk.press('Details');
      expect(desk.shows(fakeFingerprint), isTrue);
      await desk.press('Details');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await desk.rest(16);
      expect(desk.has('Pair Twin Peaks'), isFalse);
      await desk.access();
      expect(desk.nameHere, 'Frost');
      await desk.close();
    });

    testWidgets('a link names the pack that opens', (WidgetTester tester) async {
      await begin(tester, iris(<String>['frost', 'pine-coast']), paired: false);
      await link('https://iris.volmitsoftware.com/#/pair/${fakeCode()}?pack=pine-coast');
      await desk.press('Pair');
      await desk.rest(16);
      await desk.access();
      expect(desk.pack.key, 'pine-coast');
      await desk.close();
    });

    testWidgets('several packs are shown to choose from', (WidgetTester tester) async {
      await begin(tester, iris(<String>['frost', 'pine-coast']), paired: false);
      await link(fakeCode());
      await desk.press('Pair');
      await desk.rest();
      expect(desk.has('Open frost of Twin Peaks'), isTrue);
      expect(desk.has('Open pine-coast of Twin Peaks'), isTrue);
      expect(desk.shows('unless used'), isTrue);
      expect(desk.shows('Start from a template'), isFalse);
      await desk.press('Back');
      expect(desk.shows('Start from a template'), isTrue);
      await desk.close();
    });

    testWidgets('Pair a server names the command and takes a pasted link without another button', (WidgetTester tester) async {
      await begin(tester, iris(), paired: false);
      await desk.press('Pair a server');
      expect(desk.shows('/iris editor pair'), isTrue);
      await desk.press('Copy');
      expect(desk.server.copied, <String>['/iris editor pair']);
      expect(desk.has('Copied'), isTrue);
      await desk.enter('something else');
      expect(desk.has('This is not a pairing link.'), isTrue);
      await desk.enter(fakeCode());
      expect(desk.has('Pair Twin Peaks'), isTrue);
      expect(desk.has('Pairing link'), isFalse);
      await desk.press('Cancel');
      expect(desk.server.servers.servers, isEmpty);
      await desk.close();
    });

    testWidgets('a used link asks for a new one', (WidgetTester tester) async {
      await begin(tester, iris(), paired: false);
      desk.iris.refusePairing = refusal(401, 'pairing-invalid');
      await link(fakeCode());
      await desk.press('Pair');
      await desk.rest();
      expect(desk.has('This link was already used.'), isTrue);
      desk.iris.refusePairing = null;
      await desk.enter(fakeCode(tokenId: 'tok_0002AbCd'));
      expect(desk.has('This link was already used.'), isFalse);
      await desk.press('Pair');
      await desk.rest(16);
      await desk.access();
      expect(desk.nameHere, 'Frost');
      await desk.close();
    });

    testWidgets('a server that does not answer can be asked again', (WidgetTester tester) async {
      await begin(tester, iris(), paired: false);
      desk.iris.network.down.addAll(ConnectionPath.values);
      await link(fakeCode());
      await desk.press('Pair');
      await desk.rest();
      expect(desk.shows('did not answer'), isTrue);
      desk.iris.network.down.clear();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await desk.rest(16);
      expect(state(), ServerState.online);
      await desk.close();
    });

    testWidgets('a link over an open project keeps it, and Cancel goes back', (WidgetTester tester) async {
      await begin(tester, iris(<String>['frost', 'pine-coast']));
      await desk.openPack('frost');
      await desk.rename('Mine');
      await link(fakeCode());
      expect(desk.has('Pair Twin Peaks'), isTrue);
      await desk.press('Cancel');
      expect(desk.nameHere, 'Mine');
      await desk.close();
    });
  });

  group('the servers of the start page', () {
    testWidgets('a row tells how the server is', (WidgetTester tester) async {
      await begin(tester, iris());
      expect(desk.has('Online'), isTrue);
      await desk.iris.network.serverLeaves();
      await desk.rest(12);
      expect(desk.has('Not reachable'), isTrue);
      expect(desk.has('Open frost of Twin Peaks'), isTrue, reason: 'the packs stay');
      desk.iris.network.serverReturns();
      await desk.rest(12);
      expect(desk.has('Online'), isTrue);
      await desk.close();
    });

    testWidgets('a pairing that ended is one press from the next one', (WidgetTester tester) async {
      await begin(tester, iris());
      await desk.iris.network.lastStream.closing('token-revoked');
      await desk.rest();
      expect(desk.has('Pairing ended'), isTrue);
      await desk.press('Twin Peaks');
      expect(desk.shows('/iris editor pair'), isTrue);
      await desk.enter(fakeCode());
      await desk.press('Pair');
      await desk.rest(16);
      expect(state(), ServerState.online);
      await desk.close();
    });

    testWidgets('Forget server can be taken back, else it ends the pairing', (WidgetTester tester) async {
      await begin(tester, iris());
      await desk.press('Connection of Twin Peaks');
      await desk.press('Forget server');
      expect(desk.has('Forgot Twin Peaks.'), isTrue);
      expect(desk.has('Twin Peaks'), isFalse);
      await desk.press('Undo');
      await desk.rest();
      expect(state(), ServerState.online);
      expect(desk.iris.ended, isEmpty);
      await desk.press('Connection of Twin Peaks');
      await desk.press('Forget server');
      await desk.rest(30);
      expect(desk.has('Undo'), isFalse);
      expect(desk.iris.ended, hasLength(1));
      expect(desk.server.servers.servers, isEmpty);
      await desk.close();
    });
  });

  group('an open pack', () {
    testWidgets('a change on the server comes in as one step with its name', (WidgetTester tester) async {
      await begin(tester, iris());
      await desk.openPack('frost');
      desk.iris.write('frost', <String, Uint8List?>{
        'dimensions/frost.json': ServerDesk.renamed(desk.iris.packs['frost']!['dimensions/frost.json']!, 'Theirs'),
      });
      await desk.rest();
      expect(desk.nameHere, 'Theirs');
      await desk.press('Undo');
      await desk.rest();
      expect(desk.nameHere, 'Frost');
      await desk.close();
    });

    testWidgets('a file changed on both sides waits for a choice', (WidgetTester tester) async {
      await begin(tester, iris());
      await desk.openPack('frost');
      await desk.rename('Mine');
      desk.iris.write('frost', <String, Uint8List?>{
        'dimensions/frost.json': ServerDesk.renamed(desk.iris.packs['frost']!['dimensions/frost.json']!, 'Theirs'),
      });
      await desk.rest();
      expect(desk.nameHere, 'Mine');
      await desk.press('1 conflict with Twin Peaks');
      expect(desk.shows('Changed in Studio and on Twin Peaks'), isTrue);
      await desk.press('Dimension Mine');
      await desk.press('Import selected (1)');
      await desk.rest();
      expect(desk.nameHere, 'Theirs');
      expect(desk.has('1 conflict with Twin Peaks'), isFalse);
      await desk.close();
    });

    testWidgets('a break shows in the bottom bar and is over by itself', (WidgetTester tester) async {
      await begin(tester, iris());
      await desk.openPack('frost');
      await desk.iris.network.serverLeaves();
      await desk.rest(12);
      expect(desk.has('Twin Peaks not reachable'), isTrue);
      await desk.rename('Mine');
      expect(desk.nameHere, 'Mine', reason: 'editing goes on');
      desk.iris.network.serverReturns();
      await desk.rest(12);
      expect(desk.has('Twin Peaks not reachable'), isFalse);
      await desk.press('Projects');
      await desk.rest();
      expect(desk.has('Draft'), isTrue);
      await desk.press('Open frost of Twin Peaks');
      await desk.rest();
      await desk.access();
      expect(desk.nameHere, 'Mine', reason: 'the same draft opens');
      await desk.close();
    });

    testWidgets('the monitor follows a pregeneration and controls it', (WidgetTester tester) async {
      await begin(tester, iris());
      await desk.openPack('frost');
      await desk.page('Monitor');
      expect(desk.has('No job'), isTrue);
      desk.iris.work(const <String, Object?>{
        'job': 'a1',
        'world': 'frost',
        'paused': false,
        'stopping': false,
        'generated': 1200,
        'total': 4000,
        'pending': 8,
        'failed': 0,
        'rate': 42.5,
        'eta': 65000,
      });
      await desk.settle();
      expect(desk.shows('1,200 of 4,000 chunks'), isTrue);
      await desk.press('Pause');
      await desk.rest();
      expect(desk.shows('Paused'), isTrue);
      await desk.press('Cancel pregeneration');
      await desk.rest();
      expect(desk.has('No job'), isTrue);
      await desk.close();
    });

    testWidgets('the monitor of a narrower pairing names the command', (WidgetTester tester) async {
      await begin(tester, iris()..scopes = <String>['read']);
      await desk.openPack('frost');
      await desk.page('Monitor');
      expect(desk.has('Not in this pairing'), isTrue);
      expect(desk.shows('/iris editor pair scopes=read,monitor pack=frost'), isTrue);
      await desk.close();
    });
  });

  testWidgets('the pages fit a phone', (WidgetTester tester) async {
    await begin(tester, iris(), size: phone);
    await desk.press('Connection of Twin Peaks');
    expect(desk.has('Forget server'), isTrue);
    await desk.press('Back');
    await desk.press('Pair a server');
    await desk.enter(fakeCode());
    await desk.press('Details');
    expect(desk.has('Pair'), isTrue);
    await desk.press('Cancel');
    await desk.press('Open frost of Twin Peaks');
    await desk.rest(14);
    await desk.iris.network.serverLeaves();
    await desk.rest(12);
    expect(desk.shows('not reachable'), isTrue);
    await desk.close();
  });
}
