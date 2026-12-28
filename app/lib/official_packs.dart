import 'dart:convert';
import 'dart:typed_data';

import 'folder_sync.dart' show inFolder;
import 'host.dart';
import 'pack.dart';
import 'pack_commit.dart';
import 'revisions.dart';
import 'zip.dart';

export 'pack_commit.dart';

/// Why GitHub gave nothing.
class GitHubProblem implements Exception {
  final String text;
  const GitHubProblem(this.text);
  @override
  String toString() => text;
}

extension OfficialSource on OfficialPack {
  static const int _largest = 256 << 20;

  /// What a browser downloads for the user. A page may not read it.
  Uri get archive => Uri.https('github.com', '/IrisDimensions/$name/archive/refs/heads/$branch.zip');

  /// The commit that GitHub has now.
  Future<PackCommit> newest(StudioHost host) async {
    final Uint8List answer = await _ask(
      host, Uri.https('api.github.com', '/repos/IrisDimensions/$name/commits/$branch'),
      accept: 'application/vnd.github.sha', limit: 1 << 10,
    );
    return PackCommit.read(this, latin1.decode(answer).trim()) ?? (throw const GitHubProblem('GitHub sent no commit.'));
  }

  Future<(Pack, PackCommit)> download(StudioHost host, {void Function(int bytes)? report}) async => read(
    host,
    await _ask(
      host, Uri.https('codeload.github.com', '/IrisDimensions/$name/zip/refs/heads/$branch'),
      limit: _largest, report: report,
    ),
  );

  /// The pack in a ZIP from GitHub, which has the commit as its comment.
  Future<(Pack, PackCommit)> read(StudioHost host, Uint8List zip) async {
    final PackCommit? commit = PackCommit.read(this, zipComment(zip));
    final String root = '$name-$branch/';
    final Map<String, Uint8List> files = <String, Uint8List>{
      if (commit != null)
        for (final MapEntry<String, Uint8List> file in (await host.readArchive(zip)).entries)
          if (file.key.startsWith(root) && inFolder(file.key.substring(root.length))) file.key.substring(root.length): file.value,
    };
    if (commit == null || !files.containsKey('dimensions/$name.json')) {
      throw FormatException('This is not the ZIP of $title from GitHub.');
    }
    return (Pack(name, files), commit);
  }

  static Future<Uint8List> _ask(
    StudioHost host, Uri address, {String? accept, required int limit, void Function(int bytes)? report,
  }) async {
    final (int status, Uint8List body) = await host
        .fetch(address, accept: accept, limit: limit, report: report)
        .onError((_, _) => throw const GitHubProblem('Could not reach GitHub.'));
    return switch (status) {
      200 => body,
      403 || 429 => throw const GitHubProblem('GitHub takes no more requests for now.'),
      _ => throw GitHubProblem('GitHub answered with $status.'),
    };
  }
}

/// What a newer commit does to a project that started from the commit in [base].
class PackUpdate {
  final Pack base, local, incoming;

  /// The files that the project changed.
  final List<String> own;

  /// Those of [own] that the newer commit changed in another way.
  final Set<String> both;
  final List<String> _news;

  PackUpdate(RevisionJournal journal, this.base, this.local, this.incoming)
    : own = journal.changed(base, local),
      _news = journal.changed(base, incoming),
      both = journal.changed(local, incoming).toSet() {
    both
      ..retainAll(own)
      ..retainAll(_news);
  }

  /// The newer commit with the changes of the project on top.
  Pack get kept {
    final Set<String> mine = own.toSet();
    return local.edit(<String, Uint8List?>{
      for (final String path in _news)
        if (!mine.contains(path)) path: incoming.files[path],
    });
  }
}
