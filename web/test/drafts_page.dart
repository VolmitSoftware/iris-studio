import 'dart:js_interop';
import 'dart:math';
import 'dart:typed_data';

import 'package:iris_studio/drafts.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/revisions.dart';
import 'package:iris_studio/turn.dart';
import 'package:iris_studio/zip.dart';
import 'package:web/web.dart' as web;

import '../../app/test/draft_checks.dart';
import '../../app/test/mod_checks.dart';
import '../web/archive_streams.dart' as streams;
import '../web/archives.dart' as archives;
import '../web/channel_turn.dart';
import '../web/folders.dart';
import '../web/mod_storage.dart';
import '../web/storage.dart';

@JS('irisCheck')
external set _entry(JSFunction check);

@JS('irisChecks')
external set _names(JSArray<JSString> names);

/// tool/drafts.cjs lets this many changes through and then stops the page's
/// transaction. Zero never stops.
@JS('stopAt')
external int stopAt;

/// tool/drafts.cjs counts the entries that the browser inflates.
@JS('inflated')
external int get _inflated;

final Map<String, Future<void> Function()> _checks =
    <String, Future<void> Function()>{
      for (final MapEntry<String, Future<void> Function(DraftStore Function())>
          check
          in draftChecks.entries)
        check.key: () => check.value(BrowserStorage.new),
      'mods stay with their draft': () => checkModStore(BrowserMods(BrowserStorage())),
      'a stop at any change keeps the old draft': _stops,
      'damaged archives give the messages of the Dart reader': _damaged,
      'archives survive a round trip': _roundTrip,
      'a large archive gives its documents first': _documentsFirst,
      'a folder keeps its files and their order': _folder,
      'a damaged entry ends the work': _endsEarly,
      'a step too large for the browser costs the history only': _largeStep,
    };

void main() {
  nextTurn = channelTurn;
  _names = <JSString>[for (final String name in _checks.keys) name.toJS].toJS;
  _entry = ((JSString name) => _run(name.toDart).toJS).toJS;
}

Future<JSString> _run(String name) async {
  try {
    await _checks[name]!();
    return ''.toJS;
  } catch (error) {
    return '$error'.toJS;
  }
}

void _expect(bool holds, String what) {
  if (!holds) throw StateError(what);
}

bool _sameFiles(Map<String, Uint8List> a, Map<String, Uint8List> b) {
  if (a.length != b.length) return false;
  for (final MapEntry<String, Uint8List> file in a.entries) {
    final Uint8List? other = b[file.key];
    if (other == null || other.length != file.value.length) return false;
    for (int i = 0; i < other.length; i++) {
      if (other[i] != file.value[i]) return false;
    }
  }
  return true;
}

Future<void> _stops() async {
  final BrowserStorage store = BrowserStorage();
  // The stops are for the saves, not for the creation of the database.
  await store.list();
  final DraftWriter writer = DraftWriter(store);
  final RevisionJournal journal = RevisionJournal();
  // More than one record of files.
  final History history = History(
    draftPack(300).edit(<String, Uint8List?>{
      'objects/a.iob': Uint8List(5 << 20),
      'objects/b.iob': Uint8List(5 << 20),
    }),
  );
  final List<void Function()> turns = <void Function()>[
    () {},
    () => history.edit(
      history.current.edit(<String, Uint8List?>{
        for (int i = 0; i < 20; i++) 'biomes/$i.json': Uint8List(i),
        'biomes/30.json': null,
      }),
    ),
    () => journal.named[history.current] = 'Named',
    history.undo,
    () => history.edit(history.current.remove('biomes/2.json')),
  ];
  final List<int> stops = <int>[];
  Pack? previous;
  for (final void Function() turn in turns) {
    turn();
    for (int stop = 1; ; stop += stop < 40 ? 1 : 97) {
      stopAt = stop;
      bool failed = false;
      try {
        await writer.save(history, journal, 'stop $stop');
      } on StateError {
        failed = true;
      }
      stopAt = 0;
      final StoredDraft? stored = await BrowserStorage().load(writer.id);
      final Pack? wanted = failed ? previous : history.current;
      _expect((stored == null) == (wanted == null), 'half a draft at $stop');
      if (stored != null) {
        _expect(_sameFiles(stored.pack.files, wanted!.files), 'files at $stop');
        final History read = RevisionJournal().restore(
          stored.pack,
          stored.token,
          stored.history,
        );
        _expect(identical(read.current, stored.pack), 'history at $stop');
      }
      if (!failed) {
        stops.add(stop - 1);
        break;
      }
    }
    previous = history.current;
  }
  // Every change of the smaller saves was tried.
  _expect('$stops' == '[9, 25, 3, 26, 5]', 'stops after $stops changes');
}

final Map<String, Uint8List> _files = <String, Uint8List>{
  'valley/dimensions/valley.json': encodeDocument(<String, String>{
    'name': 'Valley ' * 40,
  }),
  'valley/objects/a.iob': Uint8List.fromList(
    List<int>.generate(9000, (int i) => (i * i * 31 + i ~/ 7) & 255),
  ),
  'valley/objects/empty.iob': Uint8List(0),
};

Future<String> _outcome(Future<Map<String, Uint8List>> Function() read) async {
  try {
    final Map<String, Uint8List> files = await read();
    return <String>[
      for (final MapEntry<String, Uint8List> file in files.entries)
        '${file.key} ${crc32(file.value)}',
    ].join('\n');
  } on FormatException catch (error) {
    return error.message;
  }
}

Future<void> _damaged() async {
  final Uint8List whole = writeZip(_files);
  final Random random = Random(5);
  final Set<String> outcomes = <String>{};
  for (int i = 0; i < 600; i++) {
    final Uint8List bytes = i % 9 == 0
        ? Uint8List.sublistView(whole, 0, random.nextInt(whole.length))
        : Uint8List.fromList(whole);
    // The entries' own headers and the directory hold most of the decisions.
    final int at = i.isEven
        ? whole.length - 1 - random.nextInt(330)
        : random.nextInt(whole.length);
    if (i % 9 != 0) bytes[at] = random.nextInt(256);
    final String wanted = await _outcome(() async => unzip(bytes));
    final String found = i % 40 == 0
        ? await _outcome(() => archives.readArchive(bytes))
        : await _outcome(
            () async => (await streams.readArchive(bytes)).toFiles(),
          );
    _expect(found == wanted, 'byte $at: "$found", not "$wanted"');
    outcomes.add(wanted);
  }
  _expect(outcomes.length > 10, 'only ${outcomes.length} outcomes');
}

Future<void> _roundTrip() async {
  final Uint8List bytes = await archives.writeArchive(_files);
  _expect(_sameFiles(unzip(bytes), _files), 'the Dart reader disagrees');
  _expect(
    _sameFiles(await archives.readArchive(bytes), _files),
    'the browser reader disagrees',
  );
}

Future<void> _documentsFirst() async {
  final Random random = Random(3);
  final Map<String, Uint8List> files = <String, Uint8List>{
    for (int i = 0; i < 40; i++) ...<String, Uint8List>{
      'valley/objects/$i.iob': Uint8List.fromList(
        List<int>.generate(1 << 19, (_) => random.nextInt(256)),
      ),
      'valley/loot/$i.json': encodeDocument(<String, int>{'rolls': i}),
      'valley/.iris/schema/$i.json': Uint8List(i),
    },
    ..._files,
  };
  Map<String, Uint8List>? early;
  final Map<String, Uint8List> read = await archives.readArchive(
    writeZip(files),
    (Map<String, Uint8List> documents) => early = documents,
  );
  _expect(_sameFiles(read, files), 'the files disagree');
  _expect(
    early!.keys.join(' ') ==
        files.keys
            .where((String name) => name.endsWith('.json') && !name.contains('/.'))
            .join(' '),
    'the documents did not come first',
  );
  _expect(
    early!.entries.every(
      (MapEntry<String, Uint8List> file) =>
          identical(read[file.key], file.value),
    ),
    'the documents were read twice',
  );
}

Future<void> _folder() async {
  final Map<String, Uint8List> files = <String, Uint8List>{
    for (int i = 0; i < 1200; i++) ...<String, Uint8List>{
      'valley/objects/$i.iob': Uint8List(i % 7)..fillRange(0, i % 7, i),
      'valley/loot/$i.json': encodeDocument(<String, int>{'rolls': i}),
    },
  };
  Map<String, Uint8List>? early;
  final Map<String, Uint8List> read = await readFolder(
    <String, web.Blob>{
      for (final MapEntry<String, Uint8List> file in files.entries)
        file.key: web.Blob(<web.BlobPart>[file.value.toJS].toJS),
    },
    (Map<String, Uint8List> documents) => early = documents,
  );
  _expect(_sameFiles(read, files), 'the files disagree');
  _expect(
    read.keys.join(' ') == files.keys.join(' '),
    'the reads change the order',
  );
  _expect(early!.length == 1200, 'the documents did not come first');
  _expect(
    early!.entries.every(
      (MapEntry<String, Uint8List> file) =>
          identical(read[file.key], file.value),
    ),
    'the documents were read twice',
  );
}

Future<void> _endsEarly() async {
  final Uint8List bytes = writeZip(<String, Uint8List>{
    for (int i = 0; i < 2000; i++) 'loot/$i.json': Uint8List(3000),
  });
  // The checksum of the first entry in the directory.
  bytes[ByteData.sublistView(bytes, bytes.length - 6).getUint32(0, Endian.little) + 16] ^= 1;
  final int before = _inflated;
  final String outcome = await _outcome(
    () async => (await streams.readArchive(bytes)).toFiles(),
  );
  _expect(outcome.contains('CRC32'), outcome);
  await Future<void>.delayed(const Duration(milliseconds: 300));
  final int count = _inflated - before;
  _expect(count < 1000, 'inflated $count entries');
}

Future<void> _largeStep() async {
  final BrowserStorage store = BrowserStorage();
  final DraftWriter writer = DraftWriter(store);
  final RevisionJournal journal = RevisionJournal();
  final History history = History(
    draftPack(3).edit(<String, Uint8List?>{
      'objects/a.iob': Uint8List(70 << 20),
      'objects/b.iob': Uint8List(70 << 20),
    }),
  );
  _expect(await writer.save(history, journal, 'a') == '', 'first save');
  history.edit(
    history.current.edit(<String, Uint8List?>{
      'objects/a.iob': null,
      'objects/b.iob': null,
    }),
  );
  final String message = await writer.save(history, journal, 'b');
  _expect(message.contains('history could not be stored'), message);
  final StoredDraft stored = (await BrowserStorage().load(writer.id))!;
  _expect(_sameFiles(stored.pack.files, history.current.files), 'files');
}
