import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:iris_studio/folder_link.dart';
import 'package:iris_studio/folder_sync.dart';
import 'package:iris_studio/pack_files.dart';

import 'folder_access.dart';
import 'folder_look.dart';
import 'folder_store.dart';
import 'packed_files.dart';

/// The linked folders of all drafts, with one folder in [store] for the notes of each link.
class PackFolders implements FolderLinks {
  final Directory store;
  final Future<String?> Function() choose;
  final FolderAccess access;

  /// Hears where the bytes of each file came from.
  final void Function(Uint8List bytes, String path)? read;
  PackFolder? _open;
  @override
  Future<void> Function()? beforeExit;
  PackFolders(this.store, {required this.choose, this.access = const FreeAccess(), this.read});

  _LinkNotes _notes(String draft) => _LinkNotes(Directory('${store.path}/$draft'));

  @override
  Future<String?> pick() => choose();

  @override
  Future<String?> draftOf(String path) async {
    if (!await store.exists()) return null;
    await for (final FileSystemEntity item in store.list()) {
      if (item is! Directory) continue;
      final String? known = (await _LinkNotes(item).place())?.path;
      if (known == path || known != null && await _same(known, path)) {
        return _nameOf(item);
      }
    }
    return null;
  }

  @override
  Future<Map<String, String>> places() async {
    final Map<String, String> places = <String, String>{};
    if (!await store.exists()) return places;
    await for (final FileSystemEntity item in store.list()) {
      if (item is! Directory) continue;
      try {
        if (await _LinkNotes(item).place() case final _Place place?) places[_nameOf(item)] = place.path;
      } on FormatException {
        continue;
      }
    }
    return places;
  }

  static String _nameOf(FileSystemEntity item) =>
      item.path.substring(item.path.lastIndexOf(Platform.pathSeparator) + 1);

  static Future<bool> _same(String a, String b) async {
    try {
      return await FileSystemEntity.identical(a, b);
    } on FileSystemException {
      return false;
    }
  }

  @override
  Future<(LinkedFolder, PackFiles)> open(String path) async {
    final PackFolder folder = PackFolder._(this, _Place(path, await access.keep(path)));
    await folder._enter();
    try {
      final FolderLook found = await _first(folder._root);
      folder._take(found);
      return (folder, PackFiles(found.files.cast<String, Uint8List>()));
    } catch (_) {
      folder.close();
      rethrow;
    }
  }

  @override
  Future<ReopenedFolder?> reopen(String draft, PackFiles local, {String? path}) async {
    final _LinkNotes notes = _notes(draft);
    final _Place? last = await notes.place();
    if (last == null) return null;
    final (:Map<String, String> files, :Map<String, String?> writing) = await notes.files();
    final PackFolder folder = path == null
        ? PackFolder._(this, last, draft: draft)
        : PackFolder._(this, _Place(path, await access.keep(path)));
    final bool there = await folder._enter();
    final (Map<String, String> mine, Map<String, String> agreed) = await _compare(
      PackedFiles(local), files, there ? writing : const <String, String?>{}, folder._root,
    );
    folder._agreed.addAll(agreed);
    agreed.forEach((String path, String hash) => folder._marks[path] = FileMark.hash(hash));
    folder._take(await folder._look());
    return ReopenedFolder(folder, agreedFiles(local, mine, agreed), folder._news ?? const FolderNews(<String, Uint8List?>{}));
  }

  /// Reads a folder that Studio has no notes of.
  static Future<FolderLook> _first(String root) => Isolate.run(() {
    final Directory dimensions = Directory('$root/dimensions');
    final bool pack =
        dimensions.existsSync() && dimensions.listSync().any((FileSystemEntity file) => file.path.endsWith('.json'));
    // Without this check a wrong choice reads everything in it.
    if (!pack && Directory(root).listSync().any((FileSystemEntity item) => inFolder(_nameOf(item)))) {
      throw const FormatException('Choose a pack folder with dimensions/<key>.json');
    }
    final FolderLook found = lookAt(root, const <String, FileMark>{}, first: true);
    if (found.unread.entries.firstOrNull case final MapEntry<String, String> file?) {
      throw FormatException('${file.value}: ${file.key}');
    }
    return found;
  });

  static Future<(Map<String, String>, Map<String, String>)> _compare(
    PackedFiles local, Map<String, String> last, Map<String, String?> writing, String root,
  ) => Isolate.run(() {
    final Map<String, String> mine = local.open().map(
      (String path, Uint8List? bytes) => MapEntry<String, String>(path, contentHash(bytes!)),
    );
    final Map<String, String?> disk = <String, String?>{};
    for (final String path in writing.keys) {
      final File file = File('$root/$path');
      try {
        disk[path] = file.existsSync() ? contentHash(file.readAsBytesSync()) : null;
      } on FileSystemException {
        disk[path] = last[path];
      }
    }
    return (mine, agreedHashes(mine: mine, last: last, writing: writing, disk: disk));
  });

  @override
  Future<void> forget(String draft) => _notes(draft).remove();

  /// Looks at the open folder again. Network drives do not always report changes.
  void look() => _open?.look();
}

class _Place {
  final String path;
  final String? bookmark;
  const _Place(this.path, this.bookmark);
}

/// What a link has to remember: the place of its folder and the hash of each file that the draft
/// and the folder had in common.
class _LinkNotes {
  final Directory folder;
  const _LinkNotes(this.folder);
  File get _place => File('${folder.path}/folder.json');
  File get _files => File('${folder.path}/files.json');
  File get _writing => File('${folder.path}/writing.json');

  Future<_Place?> place() async => switch (await _read(_place)) {
    {'path': final String path, 'bookmark': final String? bookmark} => _Place(path, bookmark),
    _ => null,
  };

  Future<({Map<String, String> files, Map<String, String?> writing})> files() async => (
    files: (await _read(_files) ?? const <String, dynamic>{}).cast<String, String>(),
    writing: (await _read(_writing) ?? const <String, dynamic>{}).cast<String, String?>(),
  );

  static Future<Map<String, dynamic>?> _read(File file) async {
    try {
      return jsonDecode(await file.readAsString()) as Map<String, dynamic>;
    } on PathNotFoundException {
      return null;
    }
  }

  Future<void> begin(Map<String, String?> writing) => _write(_writing, writing);

  /// Goes last, because without it there is no link.
  Future<void> keep(_Place place, Map<String, String> files) async {
    await folder.create(recursive: true);
    await _write(_files, files);
    await _write(_place, <String, String?>{'path': place.path, 'bookmark': place.bookmark});
    if (await _writing.exists()) await _writing.delete();
  }

  static Future<void> _write(File file, Map<String, String?> values) {
    final String path = file.path;
    return Isolate.run(() {
      File('$path.new')
        ..writeAsStringSync(jsonEncode(values), flush: true)
        ..renameSync(path);
    });
  }

  Future<void> remove() async {
    if (await folder.exists()) await folder.delete(recursive: true);
  }
}

/// One pack folder on disk. All work on it runs in order and away from the interface.
class PackFolder implements LinkedFolder {
  static const Duration _quiet = Duration(milliseconds: 300), _longest = Duration(seconds: 2);
  static const int _manyChanges = 512;
  final PackFolders _links;
  @override
  String path;
  @override
  String get name => PackFolders._nameOf(Directory(path));
  String? _bookmark;
  final Map<String, String> _agreed = <String, String>{};
  final Map<String, FileMark> _marks = <String, FileMark>{};
  // Without links on the way, as the system names it when it reports changes.
  String _root;
  // The path that the system has let Studio into.
  String? _entered;
  String? _draft;
  Map<String, String> _unread = const <String, String>{};
  bool _missing = false, _closed = false, _asked = false, _noted;

  Future<void> _turn = Future<void>.value();
  final Map<String, StreamSubscription<FileSystemEvent>> _watches = <String, StreamSubscription<FileSystemEvent>>{};
  // The paths to look at, or null for the whole folder.
  Set<String>? _touched;
  Timer? _soon, _health, _again;
  DateTime? _since;
  bool _polls = false;

  // What [_take] found and nobody has heard yet.
  FolderNews? _news;

  PackFolder._(this._links, _Place place, {String? draft})
    : path = place.path,
      _root = place.path,
      _bookmark = place.bookmark,
      _draft = draft,
      _noted = draft != null;

  void Function(FolderNews news)? _onNews;
  @override
  void Function(FolderNews news)? get onNews => _onNews;
  @override
  set onNews(void Function(FolderNews news)? listener) {
    _onNews = listener;
    if (listener == null || _closed) return;
    _links._open = this;
    _follow(const <String>{''});
    _health ??= Timer.periodic(const Duration(seconds: 3), (_) => unawaited(_check()));
    _lookAtAll(Duration.zero);
  }

  /// Finds the folder, which may have moved since the last session.
  Future<bool> _enter() async {
    if (_bookmark case final String bookmark?) {
      if (await _links.access.enter(bookmark) case (final String now, final String next)) {
        if (_entered case final String before?) await _links.access.leave(before);
        _entered = now;
        if (path != now || bookmark != next) _noted = false;
        path = now;
        _bookmark = next;
      }
    }
    try {
      final String root = await Directory(path).resolveSymbolicLinks();
      if (root != _root) _drop();
      _root = root;
      return true;
    } on FileSystemException {
      return false;
    }
  }

  Future<T> _alone<T>(Future<T> Function() work) {
    final Future<T> result = _turn.then((_) => work());
    _turn = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  Future<FolderLook> _look() {
    final Set<String>? touched = _touched;
    _touched = <String>{};
    _since = null;
    return _inspect(_root, _marks, touched == null || touched.length > _manyChanges ? null : touched, _unread);
  }

  /// Nothing may happen between this and the news, because [agree] relies on both sides knowing the same files.
  void _take(FolderLook found) {
    found.marks.forEach((String file, FileMark? mark) => mark == null ? _marks.remove(file) : _marks[file] = mark);
    if (_links.read case final void Function(Uint8List, String) read?) {
      found.files.forEach((String file, Uint8List? bytes) {
        if (bytes != null) read(bytes, '$_root/$file'.replaceAll('/', Platform.pathSeparator));
      });
    }
    final bool noted = _sameNotes(_unread, found.unread);
    _news = found.files.isEmpty && _missing == found.missing && noted
        ? null
        : FolderNews(found.files, unread: found.unread, missing: found.missing);
    // Events do not cross the time without a folder.
    if (_missing != found.missing) _drop();
    _missing = found.missing;
    _unread = found.unread;
    if (!_missing) _follow(found.folders);
    if (_unread.isEmpty || noted) return;
    _again?.cancel();
    _again = Timer(const Duration(seconds: 1), () => _touch(_unread.keys));
  }

  static Future<FolderLook> _inspect(
    String root, Map<String, FileMark> known, Set<String>? touched, Map<String, String> unread,
  ) => Isolate.run(() => lookAt(root, known, touched: touched, unread: unread));

  static bool _sameNotes(Map<String, String> a, Map<String, String> b) =>
      a.length == b.length && a.entries.every((MapEntry<String, String> note) => b[note.key] == note.value);

  @override
  void look() {
    _asked = true;
    _lookAtAll(Duration.zero);
  }

  void _lookAtAll(Duration wait) {
    _touched = null;
    _lookSoon(wait);
  }

  void _touch(Iterable<String> paths) {
    final Iterable<String> files = paths.where(inFolder);
    if (files.isEmpty) return;
    _touched?.addAll(files);
    _lookSoon(_quiet);
  }

  /// Waits until the changes end, but not for ever.
  void _lookSoon(Duration wait) {
    if (_closed) return;
    final DateTime now = DateTime.now(), since = _since ??= now;
    if (_soon?.isActive == true && now.difference(since) + wait > _longest) return;
    _soon?.cancel();
    _soon = Timer(wait, () => unawaited(_alone(() async {
      if (_closed || (_touched?.isEmpty ?? false)) return;
      final FolderLook found = await _look();
      if (_closed) return;
      _take(found);
      final FolderNews? news =
          _news ?? (_asked ? FolderNews(const <String, Uint8List?>{}, unread: _unread, missing: _missing) : null);
      _asked = false;
      if (news != null) _onNews?.call(news);
    })));
  }

  Future<void> _check() async {
    final bool there = _missing ? await _enter() : await FileSystemEntity.isDirectory(_root);
    if (!_closed && (there == _missing || _polls && there)) _lookAtAll(Duration.zero);
  }

  /// Watches [folders]. Only Linux needs each folder on its own.
  void _follow(Set<String> folders) {
    if (_closed || _onNews == null || _polls) return;
    for (final String folder in Platform.isLinux ? folders : const <String>{''}) {
      if (_watches.containsKey(folder)) continue;
      try {
        _watches[folder] = Directory(folder.isEmpty ? _root : '$_root/$folder')
            .watch(recursive: !Platform.isLinux)
            .listen(_event, onError: (Object _) {
              // Linux reports that it cannot watch any more folders. Windows only lost some events.
              _polls = Platform.isLinux;
              _lost(folder);
            }, onDone: () => _lost(folder));
      } on FileSystemException {
        _polls = true;
        return;
      }
    }
  }

  /// Events may be missing from here on, so the next look reads the whole folder and watches again.
  void _lost(String folder) {
    unawaited(_watches.remove(folder)?.cancel());
    if (_closed) return;
    _lookAtAll(_quiet);
  }

  void _drop() {
    for (final StreamSubscription<FileSystemEvent> watch in _watches.values) {
      unawaited(watch.cancel());
    }
    _watches.clear();
  }

  void _event(FileSystemEvent event) {
    final List<String> paths = <String>[
      event.path,
      if (event is FileSystemMoveEvent) ?event.destination,
    ];
    for (final String place in paths) {
      if (place.length > _root.length + 1 && place.startsWith(_root)) {
        _touch(<String>[place.substring(_root.length + 1).replaceAll(Platform.pathSeparator, '/')]);
      } else {
        _lookAtAll(_quiet);
      }
    }
  }

  @override
  Future<FolderWrite> write(Map<String, Uint8List?> files) {
    // A file that changes on disk from now on is not the one that the caller knows.
    final Map<String, String?> expected = <String, String?>{for (final String file in files.keys) file: _marks[file]?.hash};
    return _alone(() async {
      if (_draft case final String draft?) await _links._notes(draft).begin(await _hashes(PackedFiles(files)));
      final FolderStore? done = await _store(_root, PackedFiles(files), expected);
      if (done == null) {
        _lookAtAll(Duration.zero);
        return FolderWrite(stale: files.keys.toSet());
      }
      done.marks.forEach((String file, FileMark? mark) {
        if (mark == null) {
          _marks.remove(file);
          _agreed.remove(file);
        } else {
          _marks[file] = mark;
          _agreed[file] = mark.hash;
        }
        _noted = false;
      });
      _touch(done.stale);
      return FolderWrite(failed: done.failed, stale: done.stale);
    });
  }

  static Future<Map<String, String?>> _hashes(PackedFiles files) => Isolate.run(
    () => files.open().map((String path, Uint8List? bytes) => MapEntry<String, String?>(path, bytes == null ? null : contentHash(bytes))),
  );

  /// Null when the folder is gone.
  static Future<FolderStore?> _store(String root, PackedFiles files, Map<String, String?> expected, {bool force = false}) =>
      Isolate.run(() => Directory(root).existsSync() ? storeFiles(root, files.open(), expected, force: force) : null);

  @override
  Future<Map<String, Uint8List>> readProject(Iterable<String> paths) => _alone(() => _read(_root, paths.toList()));

  static Future<Map<String, Uint8List>> _read(String root, List<String> paths) => Isolate.run(() => <String, Uint8List>{
    for (final String path in paths)
      if (FileSystemEntity.typeSync('$root/$path', followLinks: false) == FileSystemEntityType.file)
        path: File('$root/$path').readAsBytesSync(),
  });

  @override
  Future<void> writeProject(Map<String, Uint8List> files, Map<String, Uint8List> present) => _alone(() async {
    final Map<String, String?> expected = <String, String?>{
      for (final MapEntry<String, Uint8List> file in present.entries) file.key: contentHash(file.value),
    };
    final FolderStore? settings = await _store(_root, PackedFiles(<String, Uint8List?>{
      for (final MapEntry<String, Uint8List> file in files.entries)
        if (present.containsKey(file.key)) file.key: file.value,
    }), expected);
    final FolderStore? others = await _store(_root, PackedFiles(<String, Uint8List?>{
      for (final MapEntry<String, Uint8List> file in files.entries)
        if (!present.containsKey(file.key)) file.key: file.value,
    }), const <String, String?>{}, force: true);
    if (settings == null || others == null) throw FormatException('$path is not there');
    final Map<String, String> failed = <String, String>{
      ...settings.failed,
      ...others.failed,
      for (final String file in settings.stale) file: 'Another program changed this file',
    };
    if (failed.entries.firstOrNull case final MapEntry<String, String> file?) {
      throw FormatException('${file.value}: ${file.key}');
    }
  });

  @override
  void agree(Iterable<String> paths) {
    for (final String file in paths) {
      final String? hash = _marks[file]?.hash;
      if (_agreed[file] == hash) continue;
      hash == null ? _agreed.remove(file) : _agreed[file] = hash;
      _noted = false;
    }
  }

  @override
  Future<void> remember(String draft) async {
    if (_noted && draft == _draft) return;
    _noted = true;
    final Map<String, String> files = Map<String, String>.of(_agreed);
    if (draft != _draft) {
      for (String? other = await _links.draftOf(path); other != null && other != draft; other = await _links.draftOf(path)) {
        await _links.forget(other);
      }
      _draft = draft;
    }
    await _alone(() => _links._notes(draft).keep(_Place(path, _bookmark), files));
  }

  @override
  void close() {
    _closed = true;
    if (identical(_links._open, this)) _links._open = null;
    _soon?.cancel();
    _again?.cancel();
    _health?.cancel();
    _drop();
    if (_entered case final String place?) unawaited(_turn.whenComplete(() => _links.access.leave(place)));
  }
}
