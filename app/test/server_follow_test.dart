import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:iris_studio/folder_sync.dart';
import 'package:iris_studio/iris_release.dart';
import 'package:iris_studio/pack_files.dart';
import 'package:iris_studio/server/pack_transfer.dart';
import 'package:iris_studio/server/pairing.dart';
import 'package:iris_studio/server/server_draft.dart';
import 'package:iris_studio/server/server_follow.dart';
import 'package:iris_studio/server/server_hub.dart';
import 'package:iris_studio/server/server_profiles.dart';
import 'package:iris_studio/server/transport.dart';
import 'package:test/test.dart';

import 'server_fake.dart';
import 'server_iris.dart' hide until;
import 'server_iris.dart' as fake show until;

Uint8List text(String words) => Uint8List.fromList(utf8.encode(words));

Map<String, Uint8List> pinePack() => <String, Uint8List>{
  'dimensions/pine-coast.json': text('{"name":"Pine coast"}'),
  'biomes/plains.json': text('{"name":"Plains"}'),
  'biomes/beach.json': text('{"name":"Beach"}'),
  'objects/tree.iob': text('tree'),
};

/// Studio with one open draft.
class FakeDraft implements DraftSide {
  FakeDraft(Map<String, Uint8List> files) : files = PackFiles(files);

  @override
  PackFiles files;
  @override
  bool midway = false;
  bool stored = true;
  String? kept;
  int changes = 0;
  final List<Map<String, Uint8List?>> taken = <Map<String, Uint8List?>>[];

  void edit(String path, String? words) => files = files.change(
    <String, Uint8List?>{path: words == null ? null : text(words)},
  );

  String? read(String path) => switch (files[path]) {
    final Uint8List bytes => utf8.decode(bytes),
    _ => null,
  };

  @override
  Future<bool> take(Map<String, Uint8List?> changes) async {
    taken.add(changes);
    files = files.change(changes);
    return true;
  }

  @override
  Future<bool> keep(ServerLink link) async {
    if (stored) kept = link.encode();
    return stored;
  }

  @override
  void changed() => changes++;
}

/// A server, the hub of a page and a draft that follows its pack.
class Desk {
  Desk({
    Map<String, Uint8List>? pack,
    Map<String, Uint8List>? local,
    ServerLink? link,
    MemoryIris? iris,
    ServerProfile profile = bothPaths,
  }) : iris =
           iris ??
           MemoryIris(<String, Map<String, Uint8List>>{
             'pine-coast': pack ?? pinePack(),
           }) {
    hub = pairedHub(this.iris, profile: profile);
    side = FakeDraft(local ?? pinePack());
    follow = ServerFollow(
      hub: hub,
      draft: ServerDraft(
        link ??
            ServerLink(
              server: fakeFingerprint,
              pack: 'pine-coast',
              base: <String, String>{
                for (final MapEntry<String, Uint8List> file
                    in pinePack().entries)
                  file.key: hashOf(file.value),
              },
            ),
      ),
      side: side,
      rest: const Duration(milliseconds: 1),
    )..start();
    addTearDown(() {
      follow.stop();
      hub.dispose();
    });
  }

  final MemoryIris iris;
  late final ServerHub hub;
  late final FakeDraft side;
  late final ServerFollow follow;

  Future<void> until(bool Function() done, [String what = '']) async => expect(
    await fake.until(done),
    isTrue,
    reason: what.isEmpty ? 'waited in vain' : what,
  );

  Future<void> rest() async {
    for (int i = 0; i < 40; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 1));
    }
  }

  Future<void> ready() => until(
    () =>
        follow.draft.revision == iris.revision('pine-coast') &&
        follow.draft.knows(side.files),
    'never read the pack',
  );

  Future<void> edited(String path, String? words) async {
    side.edit(path, words);
    follow.follow();
    await until(() => follow.draft.knows(side.files));
  }

  Map<String, Uint8List> get there => iris.packs['pine-coast']!;
  void write(String path, String? words, {bool named = true}) => iris.write(
    'pine-coast',
    <String, Uint8List?>{path: words == null ? null : text(words)},
    named: named,
  );
}

void main() {
  group('changes of the server', () {
    test('come in by themselves as one step', () async {
      final Desk desk = Desk();
      await desk.ready();
      desk.iris.write('pine-coast', <String, Uint8List?>{
        'biomes/plains.json': text('{"name":"Meadow"}'),
        'biomes/beach.json': null,
        'biomes/new.json': text('{"name":"New"}'),
      });
      await desk.until(() => desk.side.taken.isNotEmpty);
      await desk.ready();
      expect(desk.side.taken, hasLength(1));
      expect(desk.side.read('biomes/plains.json'), '{"name":"Meadow"}');
      expect(desk.side.read('biomes/beach.json'), isNull);
      expect(desk.side.read('biomes/new.json'), '{"name":"New"}');
      expect(desk.follow.plan.outgoing, isEmpty);
      await desk.until(
        () => ServerLink.read(desk.side.kept)?.base['biomes/new.json'] != null,
      );
    });

    test('come in when the event does not name the files', () async {
      final Desk desk = Desk();
      await desk.ready();
      desk.write('biomes/plains.json', '{"name":"Meadow"}', named: false);
      await desk.until(
        () => desk.side.read('biomes/plains.json') == '{"name":"Meadow"}',
      );
    });

    test('leave edits of other files alone', () async {
      final Desk desk = Desk();
      await desk.ready();
      await desk.edited('biomes/beach.json', '{"name":"Shore"}');
      desk.write('biomes/plains.json', '{"name":"Meadow"}');
      await desk.until(() => desk.side.taken.isNotEmpty);
      await desk.ready();
      expect(desk.side.read('biomes/beach.json'), '{"name":"Shore"}');
      expect(desk.follow.plan.outgoing.keys, <String>['biomes/beach.json']);
    });

    test('wait while the user is in the middle of something', () async {
      final Desk desk = Desk();
      await desk.ready();
      desk.side.midway = true;
      desk.write('biomes/plains.json', '{"name":"Meadow"}');
      await desk.rest();
      expect(desk.side.taken, isEmpty);
      desk.side.midway = false;
      await desk.until(() => desk.side.taken.isNotEmpty);
    });

    test('made while the server was away come in once it is back', () async {
      final Desk desk = Desk();
      await desk.ready();
      await desk.iris.network.serverLeaves();
      desk.write('biomes/plains.json', '{"name":"Meadow"}');
      await desk.rest();
      expect(desk.side.taken, isEmpty);
      desk.iris.network.serverReturns();
      desk.hub.wake();
      await desk.until(() => desk.side.taken.isNotEmpty);
      expect(desk.side.read('biomes/plains.json'), '{"name":"Meadow"}');
    });

    test('undone in the draft are a change of the draft', () async {
      final Desk desk = Desk();
      await desk.ready();
      final PackFiles before = desk.side.files;
      desk.write('biomes/plains.json', '{"name":"Meadow"}');
      await desk.until(() => desk.side.taken.isNotEmpty);
      await desk.ready();
      desk.side.files = before;
      desk.follow.follow();
      await desk.ready();
      expect(desk.follow.plan.incoming, isEmpty);
      expect(desk.follow.plan.outgoing.keys, <String>['biomes/plains.json']);
    });

    test('do not come from a pack without its dimension', () async {
      final Desk desk = Desk();
      await desk.ready();
      desk.write('dimensions/pine-coast.json', null);
      await desk.until(() => desk.follow.plan.paused);
      await desk.rest();
      expect(desk.side.taken, isEmpty);
    });
  });

  group('a conflict', () {
    Future<Desk> conflicted() async {
      final Desk desk = Desk();
      await desk.ready();
      await desk.edited('biomes/plains.json', '{"name":"Mine"}');
      desk.write('biomes/plains.json', '{"name":"Theirs"}');
      await desk.until(() => desk.follow.plan.conflicts.isNotEmpty);
      expect(desk.side.taken, isEmpty);
      expect(desk.follow.ready, isFalse);
      return desk;
    }

    test('takes the version of the server when it is chosen', () async {
      final Desk desk = await conflicted();
      final List<FolderConflict> conflicts = desk.follow.plan.conflicts;
      desk.follow.need('biomes/plains.json');
      await desk.until(
        () => desk.follow.draft.there('biomes/plains.json') != null,
      );
      expect(
        await desk.follow.settle(conflicts, <String>{
          'biomes/plains.json',
        }, desk.follow.draft.revision),
        isTrue,
      );
      await desk.ready();
      expect(desk.side.read('biomes/plains.json'), '{"name":"Theirs"}');
      expect(desk.follow.plan.conflicts, isEmpty);
      expect(desk.follow.plan.outgoing, isEmpty);
    });

    test('keeps the version of the draft, which can be applied', () async {
      final Desk desk = await conflicted();
      expect(
        await desk.follow.settle(
          desk.follow.plan.conflicts,
          const <String>{},
          desk.follow.draft.revision,
        ),
        isTrue,
      );
      await desk.until(() => desk.follow.ready);
      expect(desk.follow.plan.outgoing.keys, <String>['biomes/plains.json']);
    });

    test('is asked again when the server changes meanwhile', () async {
      final Desk desk = await conflicted();
      final List<FolderConflict> conflicts = desk.follow.plan.conflicts;
      final String? shown = desk.follow.draft.revision;
      desk.write('biomes/plains.json', '{"name":"Newer"}');
      expect(
        await desk.follow.settle(conflicts, const <String>{}, shown),
        isFalse,
      );
    });
  });

  group('apply', () {
    test('writes what changed and moves the common state', () async {
      final Desk desk = Desk();
      desk.iris.hotload = <String>[];
      await desk.ready();
      await desk.edited('biomes/plains.json', '{"name":"Mine"}');
      await desk.edited('biomes/beach.json', null);
      await desk.until(() => desk.follow.ready);
      await desk.follow.apply();
      expect(
        desk.follow.applied!.done,
        isTrue,
        reason: desk.follow.applied!.problem,
      );
      expect(desk.follow.applied!.status!.hotload, isEmpty);
      expect(utf8.decode(desk.there['biomes/plains.json']!), '{"name":"Mine"}');
      expect(desk.there, isNot(contains('biomes/beach.json')));
      await desk.ready();
      expect(desk.follow.plan.outgoing, isEmpty);
      expect(desk.follow.plan.conflicts, isEmpty);
      expect(desk.side.taken, isEmpty);
      await desk.until(() => ServerLink.read(desk.side.kept)?.change == null);
    });

    test('takes no edit back that was made meanwhile', () async {
      final Desk desk = Desk();
      await desk.ready();
      await desk.edited('biomes/plains.json', '{"name":"One"}');
      await desk.until(() => desk.follow.ready);
      final Future<void> applying = desk.follow.apply();
      desk.side.edit('biomes/plains.json', '{"name":"Two"}');
      desk.follow.follow();
      await applying;
      await desk.rest();
      expect(desk.side.read('biomes/plains.json'), '{"name":"Two"}');
      expect(desk.follow.plan.conflicts, isEmpty);
      expect(desk.follow.plan.outgoing.keys, <String>['biomes/plains.json']);
    });

    test('is written once whichever answer gets lost', () async {
      for (int at = 0; at < 6; at++) {
        final Desk desk = Desk();
        await desk.ready();
        await desk.edited('biomes/plains.json', '{"name":"Mine"}');
        await desk.until(() => desk.follow.ready);
        final FakeHandler whole = desk.iris.network.handler;
        int number = 0;
        desk.iris.network.handler = (ApiRequest request) async {
          final bool lost = request.path != '/v1/hello' && number++ == at;
          final ApiResponse answer = await whole(request);
          if (lost) {
            throw const TransportFailure(ConnectionPath.direct, 'unreachable');
          }
          return answer;
        };
        await desk.follow.apply();
        expect(desk.follow.applied!.done, isTrue, reason: '$at');
        expect(desk.iris.applied, 1, reason: '$at');
      }
    });

    test(
      'of a server that restarted afterwards is known from the pack',
      () async {
        final Desk desk = Desk();
        await desk.ready();
        await desk.edited('biomes/plains.json', '{"name":"Mine"}');
        await desk.until(() => desk.follow.ready);
        desk.iris.before = (int _, ApiRequest request) {
          if (request.path.startsWith('/v1/changes/') &&
              desk.iris.applied == 1) {
            desk.iris.forget();
          }
        };
        await desk.follow.apply();
        expect(
          desk.follow.applied!.done,
          isTrue,
          reason: desk.follow.applied!.problem,
        );
        expect(desk.iris.applied, 1);
      },
    );

    test('of a server that restarted before says that nothing came', () async {
      final Desk desk = Desk();
      await desk.ready();
      await desk.edited('biomes/plains.json', '{"name":"Mine"}');
      await desk.until(() => desk.follow.ready);
      desk.iris.before = (int _, ApiRequest request) {
        if (request.path.startsWith('/v1/changes/')) desk.iris.forget();
      };
      await desk.follow.apply();
      expect(desk.follow.applied!.problem, 'Nothing was written. Apply again.');
      desk.iris.before = null;
      await desk.until(() => desk.follow.ready);
      await desk.follow.apply();
      expect(desk.follow.applied!.done, isTrue);
    });

    test('sends the contents again that the server dropped', () async {
      final Desk desk = Desk();
      await desk.ready();
      await desk.edited('biomes/plains.json', '{"name":"Mine"}');
      await desk.until(() => desk.follow.ready);
      bool dropped = false;
      desk.iris.before = (int _, ApiRequest request) {
        if (dropped || !request.path.endsWith('/apply')) return;
        dropped = true;
        desk.iris.uploads.clear();
      };
      await desk.follow.apply();
      expect(
        desk.follow.applied!.done,
        isTrue,
        reason: desk.follow.applied!.problem,
      );
      expect(desk.iris.applied, 1);
    });

    test('refused by the validator names what does not load', () async {
      final Desk desk = Desk();
      await desk.ready();
      await desk.edited('biomes/plains.json', '{"name":"Mine"}');
      await desk.until(() => desk.follow.ready);
      desk.iris.refuse = <String, Object?>{
        'code': 'invalid-pack',
        'message': 'The pack does not load.',
        'problems': <String>['biomes/plains.json: unknown layer'],
      };
      await desk.follow.apply();
      final ServerApply run = desk.follow.applied!;
      expect(run.problem, 'The pack does not load.');
      expect(run.status!.named('problems'), hasLength(1));
      await desk.until(() => desk.follow.ready);
    });

    test('that met a change brings the change in', () async {
      final Desk desk = Desk();
      await desk.ready();
      await desk.edited('biomes/plains.json', '{"name":"Mine"}');
      await desk.until(() => desk.follow.ready);
      bool changed = false;
      desk.iris.before = (int _, ApiRequest request) {
        if (changed || !request.path.endsWith('/apply')) return;
        changed = true;
        desk.write('biomes/beach.json', '{"name":"Shore"}');
      };
      await desk.follow.apply();
      expect(desk.follow.applied!.problem, 'The pack changed on the server.');
      await desk.until(
        () => desk.side.read('biomes/beach.json') == '{"name":"Shore"}',
      );
      await desk.until(() => desk.follow.ready);
      await desk.follow.apply();
      expect(desk.follow.applied!.done, isTrue);
    });

    test('is off without its scope and on another version', () async {
      final MemoryIris iris = MemoryIris(<String, Map<String, Uint8List>>{
        'pine-coast': pinePack(),
      })..scopes = <String>['read', 'monitor'];
      final Desk desk = Desk(iris: iris);
      await desk.ready();
      await desk.edited('biomes/plains.json', '{"name":"Mine"}');
      expect(desk.follow.plan.outgoing, isNotEmpty);
      expect(desk.follow.ready, isFalse);
      expect(desk.follow.iris, irisVersion);
    });

    test('leaves files out that Iris does not read', () async {
      final Desk desk = Desk();
      await desk.ready();
      await desk.edited('README.md', 'words');
      await desk.edited('biomes/plains.json', '{"name":"Mine"}');
      expect(desk.follow.plan.outgoing.keys, <String>['biomes/plains.json']);
    });
  });

  group('another session', () {
    test('goes on from the stored link', () async {
      final Desk first = Desk();
      await first.ready();
      await first.edited('biomes/plains.json', '{"name":"Mine"}');
      await first.until(() => first.side.kept != null);
      final ServerLink link = ServerLink.read(first.side.kept)!;
      final MemoryIris iris = first.iris;
      first.follow.stop();
      iris.packs['pine-coast']!['biomes/beach.json'] = text('{"name":"Shore"}');
      final Desk second = Desk(
        iris: iris,
        link: link,
        local: Map<String, Uint8List>.of(first.side.files),
      );
      await second.until(() => second.side.taken.isNotEmpty);
      await second.ready();
      expect(second.side.read('biomes/beach.json'), '{"name":"Shore"}');
      expect(second.follow.plan.outgoing.keys, <String>['biomes/plains.json']);
    });

    test('learns how an open change ended', () async {
      final Desk first = Desk();
      await first.ready();
      await first.edited('biomes/plains.json', '{"name":"Mine"}');
      await first.until(() => first.follow.ready);
      first.iris.before = (int _, ApiRequest request) {
        // The page closes while the server works.
        if (request.path.startsWith('/v1/changes/')) first.follow.stop();
      };
      unawaited(first.follow.apply());
      await first.until(() => ServerLink.read(first.side.kept)?.change != null);
      await first.rest();
      first.iris.before = null;
      final Desk second = Desk(
        iris: first.iris,
        link: ServerLink.read(first.side.kept),
        local: Map<String, Uint8List>.of(first.side.files),
      );
      await second.until(() => second.follow.applied?.over ?? false);
      expect(second.follow.applied!.done, isTrue);
      expect(second.iris.applied, 1);
      await second.ready();
      expect(second.follow.plan.outgoing, isEmpty);
    });

    test('stores no link that is newer than its draft', () async {
      final Desk desk = Desk();
      desk.side.stored = false;
      await desk.ready();
      desk.write('biomes/plains.json', '{"name":"Meadow"}');
      await desk.until(() => desk.side.taken.isNotEmpty);
      await desk.rest();
      expect(desk.side.kept, isNull);
      desk.side.stored = true;
      desk.follow.follow();
      await desk.until(() => desk.side.kept != null);
    });
  });

  test('a pack that is gone says so and comes back', () async {
    final Desk desk = Desk();
    desk.iris.network.refusedPacks['pine-coast'] = const StreamRefused(
      404,
      'not-found',
    );
    await desk.until(() => desk.follow.gone != null);
    expect(desk.follow.gone!.code, 'not-found');
    desk.iris.network.refusedPacks.clear();
    desk.iris.network.lastStream.emit(<String, Object?>{
      'type': 'packs',
      'packs': desk.iris.packList,
    });
    await desk.ready();
    expect(desk.follow.gone, isNull);
  });

  test('a draft counts as edited until the server has it', () async {
    final Desk desk = Desk();
    await desk.ready();
    expect(desk.follow.draft.edited, isFalse);
    await desk.edited('.iris/schema/biomes.json', 'a file of Studio');
    expect(desk.follow.draft.edited, isFalse);
    await desk.edited('biomes/beach.json', 'mine');
    expect(desk.follow.draft.edited, isTrue);
    await desk.follow.apply();
    expect(desk.follow.applied!.done, isTrue);
    expect(desk.follow.draft.edited, isFalse);
  });

  test('a damaged link counts as none', () {
    final String link = const ServerLink(
      server: fakeFingerprint,
      pack: 'pine-coast',
      base: <String, String>{'a/b.json': '00'},
    ).encode();
    expect(ServerLink.read(link)!.base, <String, String>{'a/b.json': '00'});
    expect(ServerLink.read(link.replaceFirst('"00"', '"01"')), isNull);
    expect(ServerLink.read('{'), isNull);
    expect(ServerLink.read(null), isNull);
    expect(serverIdOf(fakeFingerprint), isNotEmpty);
    expect(packRevision(const <String, String>{}), hasLength(64));
  });
}
