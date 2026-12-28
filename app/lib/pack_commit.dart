/// The packs of the IrisDimensions project on GitHub.
enum OfficialPack {
  overworld('Overworld', 'master'),
  underworld('Underworld', 'master'),
  end('End', 'main');

  final String title;

  /// The branch of its repository that Studio reads.
  final String branch;
  const OfficialPack(this.title, this.branch);
}

/// One commit of an official pack.
class PackCommit {
  static final RegExp _sha = RegExp(r'^[0-9a-f]{40}$');
  final OfficialPack pack;
  final String sha;
  const PackCommit(this.pack, this.sha);

  /// Null when [sha] is not the name of a commit.
  static PackCommit? read(OfficialPack pack, String sha) => _sha.hasMatch(sha) ? PackCommit(pack, sha) : null;

  String get short => sha.substring(0, 7);
  String get title => '${pack.title} $short';

  @override
  bool operator ==(Object other) => other is PackCommit && other.pack == pack && other.sha == sha;
  @override
  int get hashCode => Object.hash(pack, sha);
}
