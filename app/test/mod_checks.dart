import 'dart:typed_data';

import 'package:iris_studio/mod_store.dart';

void _expect(bool holds, String what) {
  if (!holds) throw StateError(what);
}

/// What every store of mods does. Runs in tests and in a browser page.
Future<void> checkModStore(ModStore store) async {
  Uint8List bytes(int size, int value) => Uint8List(size)..fillRange(0, size, value);
  _expect((await store.load('pack-1')).isEmpty && !await store.holds('pack-1'), 'A new draft has mods');
  _expect(await store.keep('pack-1', StoredMod('create', bytes(300000, 7), '[{"name":"Zürich"}]')), 'No room for create');
  // A view of a larger buffer.
  final Uint8List view = Uint8List.sublistView(bytes(50, 3), 10, 30);
  _expect(await store.keep('pack-1', StoredMod('adorn', view)), 'No room for adorn');
  _expect(await store.keep('pack-10', StoredMod('other', bytes(1, 1))), 'No room for other');

  _expect(await store.holds('pack-1') && !await store.holds('pack-2'), 'The store does not know which draft has mods');

  List<StoredMod> mods = await store.load('pack-1');
  _expect(mods.map((StoredMod mod) => mod.key).join(',') == 'adorn,create', 'Wrong mods: ${mods.map((StoredMod mod) => mod.key)}');
  _expect(mods.first.archive.length == 20 && mods.first.archive.every((int byte) => byte == 3), 'adorn changed');
  _expect(mods.first.server.isEmpty, 'adorn has a server');
  _expect(mods.last.archive.length == 300000 && mods.last.archive.every((int byte) => byte == 7), 'create changed');
  _expect(mods.last.server == '[{"name":"Zürich"}]', 'The text of the server changed');

  _expect(mods.every((StoredMod mod) => mod.built.isEmpty), 'Something was built');
  _expect(await store.keepBuilt('pack-1', 'create', '["Ä"]') && await store.keepBuilt('pack-1', 'adorn', '[]'), 'No room for what was built');

  _expect(await store.keep('pack-1', StoredMod('create', bytes(4, 9))), 'No room for the update');
  await store.drop('pack-1', 'adorn');
  await store.drop('pack-1', 'missing');
  mods = await store.load('pack-1');
  _expect(mods.single.key == 'create' && mods.single.archive.first == 9 && mods.single.server.isEmpty, 'The update is missing');
  _expect(mods.single.built == '["Ä"]', 'The update lost what was built');
  _expect(await store.keep('pack-1', StoredMod('adorn', view)), 'No room for adorn');
  _expect((await store.load('pack-1')).first.built.isEmpty, 'adorn came back with what was built from the old one');
  _expect((await store.load('pack-10')).single.key == 'other', 'Another draft lost its mod');

  _expect(await store.keepBuilt('pack-1', 'create', '["Ö"]') && await store.copy('pack-1', 'pack-2'), 'No room for a copy');
  final StoredMod copied = (await store.load('pack-2')).singleWhere((StoredMod mod) => mod.key == 'create');
  _expect(copied.archive.length == 4 && copied.built == '["Ö"]', 'The copy is not the same');

  await store.forget('pack-1');
  await store.forget('pack-7');
  _expect((await store.load('pack-1')).isEmpty && !await store.holds('pack-1'), 'A removed draft still has mods');
  _expect((await store.load('pack-2')).length == 2, 'The copy went with the draft it came from');
  _expect((await store.load('pack-10')).single.key == 'other', 'Another draft lost its mod with a removed one');
}
