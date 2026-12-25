import 'dart:typed_data';

import 'pack_files.dart';

/// What another program changed in a linked folder. A null file is gone.
class FolderNews {
  final Map<String, Uint8List?> files;

  /// Every file that cannot be read now, with the reason. The last readable content still counts.
  final Map<String, String> unread;
  final bool missing;
  const FolderNews(this.files, {this.unread = const <String, String>{}, this.missing = false});
}

/// What came of writing files to a linked folder.
class FolderWrite {
  /// The files that could not be written, with the reason.
  final Map<String, String> failed;

  /// The files that another program changed first. They were left alone.
  final Set<String> stale;
  const FolderWrite({this.failed = const <String, String>{}, this.stale = const <String>{}});
}

/// A pack folder on this computer that a draft stays the same as.
abstract interface class LinkedFolder {
  String get path;
  String get name;

  /// Hears about changes from other programs, never about [write].
  abstract void Function(FolderNews news)? onNews;

  /// Writes the files that still have the content of the last news. A null deletes one.
  Future<FolderWrite> write(Map<String, Uint8List?> files);

  /// The files at [paths] that exist. They need not be part of the pack.
  Future<Map<String, Uint8List>> readProject(Iterable<String> paths);

  /// Writes editor settings and schemas, which are not part of the pack. Those in [present] must
  /// still be as [readProject] found them.
  Future<void> writeProject(Map<String, Uint8List> files, Map<String, Uint8List> present);

  /// The draft and the folder have the same content at [paths] now, or the draft goes first.
  void agree(Iterable<String> paths);

  /// Keeps what was agreed for the next time [draft] opens.
  Future<void> remember(String draft);

  /// Looks for changes in the whole folder. News come even when there are none.
  void look();
  void close();
}

/// A folder that a draft was linked to before.
class ReopenedFolder {
  final LinkedFolder folder;

  /// The files as both sides had them last.
  final PackFiles agreed;
  final FolderNews news;
  const ReopenedFolder(this.folder, this.agreed, this.news);
}

/// The linked folders of all drafts.
abstract interface class FolderLinks {
  /// Finishes the open link before the app ends.
  abstract Future<void> Function()? beforeExit;

  /// Lets the user choose a folder. Null when none was chosen.
  Future<String?> pick();

  /// The draft that is linked to the folder at [path].
  Future<String?> draftOf(String path);

  /// The path of the folder of each linked draft.
  Future<Map<String, String>> places();

  /// Reads a folder that holds a pack or nothing. Anything else is refused.
  Future<(LinkedFolder, PackFiles)> open(String path);

  /// Null when [draft] is not linked. [path] is where the folder is now.
  Future<ReopenedFolder?> reopen(String draft, PackFiles local, {String? path});
  Future<void> forget(String draft);
}
