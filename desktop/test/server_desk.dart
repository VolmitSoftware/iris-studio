import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' show Size;

import 'package:flutter/widgets.dart' show EditableText, Element, Semantics;
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/server/server_connection.dart' show realDelay;
import 'package:iris_studio/server/server_hub.dart';
import 'package:iris_studio/server/server_profiles.dart';

import '../../app/test/server_iris.dart';
import 'desk.dart';
import 'desktop_widgets.dart';

export '../../app/test/server_fake.dart' hide settle;
export '../../app/test/server_iris.dart';

/// Studio with a way to an Iris in memory, which it can be paired with.
class ServerHost extends DeskHost {
  ServerHost(this.iris, {this.paired = true});

  final MemoryIris iris;
  final bool paired;
  final List<String> copied = <String>[];
  void Function(String link)? pair;

  @override
  ServerHub createServers() {
    final ServerHub hub = pairedHub(iris, delay: realDelay);
    if (!paired) hub.profiles.save(const <ServerProfile>[]);
    return hub..reload();
  }

  @override
  Future<void> erase(String key) async => saved.remove(key);

  @override
  bool get hasTabs => true;

  @override
  Future<void> copy(String text) async => copied.add(text);

  @override
  void watchPairing(void Function(String link)? open) => pair = open;
}

/// A pack as Studio makes it.
Map<String, Uint8List> madePack(String key, String name) => Map<String, Uint8List>.of(
  (Creation(Foundation.blank)
        ..key = key
        ..name = name)
      .build()
      .files,
);

class ServerDesk extends Desk {
  ServerDesk(super.tester, ServerHost host) : server = host, super(host: host);

  final ServerHost server;
  MemoryIris get iris => server.iris;

  /// Opens Studio at its start page.
  Future<void> begin({Size size = const Size(1500, 1000)}) async {
    await launch(null, size);
    await rest();
  }

  /// Lets the server answer.
  Future<void> rest([int turns = 8]) async {
    for (int i = 0; i < turns; i++) {
      await tester.pump(const Duration(milliseconds: 400));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 15)));
    }
    await settle();
  }

  /// Types into the field on screen that came last.
  Future<void> enter(String text) async {
    await tester.enterText(find.byType(EditableText).last, text);
    await settle();
  }

  /// What can be pressed, for a look into a test that fails.
  List<String> get controls => <String>[
    for (final Element element in find.byType(Semantics).evaluate())
      if ((element.widget as Semantics).properties.label case final String name when name.isNotEmpty) name,
  ];

  /// The waits for answers go on after the last page is closed, up to half a minute.
  @override
  Future<void> close() async {
    await super.close();
    await tester.pump(const Duration(seconds: 31));
  }

  bool shows(String part) => find.textContaining(part, findRichText: true).evaluate().isNotEmpty;

  /// Opens a pack from the start page.
  Future<void> openPack(String pack) async {
    await press('Open $pack of Twin Peaks');
    await rest(14);
    await access();
  }

  /// Changes the name of the dimension.
  Future<void> rename(String name) async {
    final Pack before = pack;
    final String main = before.dimension;
    final Future<String?> done = host.agent.draft!.edit!(before, before.write(main, <String, dynamic>{
      ...jsonDecode(utf8.decode(before.files[main]!)) as Map<String, dynamic>,
      'name': name,
    }));
    await rest();
    expect(await done, isNull);
  }

  String nameThere(String pack) => _name(iris.packs[pack]!['dimensions/$pack.json']!);
  String get nameHere => _name(pack.files[pack.dimension]!);
  static String _name(Uint8List bytes) => (jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>)['name'] as String;

  /// The server's own version of a dimension.
  static Uint8List renamed(Uint8List bytes, String name) => utf8.encode(
    jsonEncode(<String, dynamic>{...jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>, 'name': name}),
  );

  Future<void> page(String name) async {
    await press('Iris');
    await press(name);
  }
}
