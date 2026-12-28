import 'dart:convert';
import 'dart:typed_data';

import 'package:iris_studio/host.dart';
import 'package:iris_studio/official_packs.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/revisions.dart';
import 'package:test/test.dart';

import 'github_zip.dart';

Uint8List _json(String name) => utf8.encode('{"name":"$name"}');

class _GitHub extends StudioHost {
  final List<Uri> asked = <Uri>[];
  final List<String?> accepted = <String?>[];
  Object answer = (200, Uint8List(0));
  @override
  Future<(int, Uint8List)> fetch(Uri address, {String? accept, required int limit, void Function(int bytes)? report}) async {
    asked.add(address);
    accepted.add(accept);
    return switch (answer) {
      final (int, Uint8List) answer => answer,
      final Object error => throw error,
    };
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  const OfficialPack overworld = OfficialPack.overworld;
  final Map<String, Uint8List> files = <String, Uint8List>{
    'dimensions/overworld.json': _json('Overworld'),
    'dimensions/cave_test.json': _json('Test'),
    'biomes/plains.json': _json('Plains'),
    'README.md': utf8.encode('Overworld'),
    '.github/workflows/check.yml': utf8.encode('on: push'),
    '.gitignore': utf8.encode('*.tmp'),
  };

  test('a download is the pack with the commit that GitHub wrote into it', () async {
    final _GitHub host = _GitHub()..answer = (200, githubZip(files));
    final (Pack pack, PackCommit commit) = await overworld.download(host);
    expect(host.asked.single.toString(), 'https://codeload.github.com/IrisDimensions/overworld/zip/refs/heads/master');
    expect(pack.key, 'overworld');
    expect(pack.files.keys, unorderedEquals(<String>[
      'dimensions/overworld.json', 'dimensions/cave_test.json', 'biomes/plains.json', 'README.md', //
    ]));
    expect(commit, const PackCommit(overworld, firstSha));
    expect(commit.title, 'Overworld 7a4c9b4');
  });

  test('every pack comes from the branch that its repository has', () async {
    for (final (OfficialPack pack, String branch) in <(OfficialPack, String)>[
      (OfficialPack.overworld, 'master'), (OfficialPack.underworld, 'master'), (OfficialPack.end, 'main'), //
    ]) {
      final String name = pack.name;
      final _GitHub host = _GitHub()
        ..answer = (200, githubZip(<String, Uint8List>{'dimensions/$name.json': _json(pack.title)}, root: '$name-$branch'));
      final (Pack opened, PackCommit commit) = await pack.download(host);
      expect((opened.key, opened.files.keys.single, commit), (name, 'dimensions/$name.json', PackCommit(pack, firstSha)));
      host.answer = (200, utf8.encode(firstSha));
      expect(await pack.newest(host), PackCommit(pack, firstSha));
      expect(<String>['${pack.archive}', for (final Uri asked in host.asked) '$asked'], <String>[
        'https://github.com/IrisDimensions/$name/archive/refs/heads/$branch.zip',
        'https://codeload.github.com/IrisDimensions/$name/zip/refs/heads/$branch',
        'https://api.github.com/repos/IrisDimensions/$name/commits/$branch',
      ]);
    }
    expect(OfficialPack.values, hasLength(3));
  });

  test('another ZIP is refused', () async {
    final _GitHub host = _GitHub();
    Future<void> refuses(Uint8List zip) => expectLater(
      overworld.read(host, zip),
      throwsA(isA<FormatException>().having((FormatException e) => e.message, 'message', 'This is not the ZIP of Overworld from GitHub.')),
    );
    await refuses(githubZip(files, comment: ''));
    await refuses(githubZip(files, comment: 'made by hand'));
    await refuses(githubZip(<String, Uint8List>{'dimensions/underworld.json': _json('Underworld')}, root: 'underworld-master'));
    await refuses(githubZip(files, root: 'my-overworld'));
  });

  test('the newest commit is asked for in a few bytes', () async {
    final _GitHub host = _GitHub()..answer = (200, utf8.encode(firstSha));
    expect(await OfficialPack.underworld.newest(host), const PackCommit(OfficialPack.underworld, firstSha));
    expect(host.asked.single.toString(), 'https://api.github.com/repos/IrisDimensions/underworld/commits/master');
    expect(host.accepted.single, 'application/vnd.github.sha');
  });

  test('a failure says what is wrong', () async {
    final _GitHub host = _GitHub();
    Future<void> says(Object answer, String text) async {
      host.answer = answer;
      for (final Future<Object?> Function() ask in <Future<Object?> Function()>[
        () => overworld.newest(host), () => overworld.download(host), //
      ]) {
        await expectLater(ask(), throwsA(isA<GitHubProblem>().having((GitHubProblem e) => '$e', 'text', text)));
      }
    }

    await says(Exception('Failed host lookup: secret.example'), 'Could not reach GitHub.');
    await says((404, Uint8List(0)), 'GitHub answered with 404.');
    await says((503, Uint8List(0)), 'GitHub answered with 503.');
    await says((403, Uint8List(0)), 'GitHub takes no more requests for now.');
    await says((429, Uint8List(0)), 'GitHub takes no more requests for now.');
    host.answer = (200, utf8.encode('<html>'));
    await expectLater(overworld.newest(host), throwsA(isA<GitHubProblem>()));
  });

  test('a newer commit keeps the changes of the project or replaces them', () {
    final RevisionJournal journal = RevisionJournal();
    final Pack base = Pack('overworld', <String, Uint8List>{
      'dimensions/overworld.json': _json('Overworld'),
      for (final String name in <String>['kept', 'both', 'same', 'gone', 'mine']) 'biomes/$name.json': _json(name),
    });
    final Pack local = base.edit(<String, Uint8List?>{
      'biomes/both.json': _json('Own'), 'biomes/same.json': _json('Equal'), 'biomes/mine.json': null, 'biomes/extra.json': _json('Extra'), //
    });
    final Pack incoming = base.edit(<String, Uint8List?>{
      'biomes/both.json': _json('New'), 'biomes/same.json': _json('Equal'), 'biomes/gone.json': null, 'biomes/kept.json': _json('Newer'),
      'biomes/fresh.json': _json('Fresh'), //
    });
    final PackUpdate update = PackUpdate(journal, base, local, incoming);
    expect(update.own, <String>['biomes/both.json', 'biomes/extra.json', 'biomes/mine.json', 'biomes/same.json']);
    expect(update.both, <String>{'biomes/both.json'});
    expect(update.kept.files, base.edit(<String, Uint8List?>{
      'biomes/both.json': _json('Own'), 'biomes/same.json': _json('Equal'), 'biomes/mine.json': null, 'biomes/extra.json': _json('Extra'),
      'biomes/gone.json': null, 'biomes/kept.json': _json('Newer'), 'biomes/fresh.json': _json('Fresh'), //
    }).files);
    expect(PackUpdate(journal, base, base, incoming).own, isEmpty);
    // A renamed dimension is a change of its own and keeps its name.
    final Pack renamed = Pack('mine', base.files).edit(<String, Uint8List?>{
      'dimensions/overworld.json': null, 'dimensions/mine.json': _json('Mine'), //
    });
    expect(PackUpdate(journal, base, renamed, incoming).kept.dimension, 'dimensions/mine.json');
  });
}
