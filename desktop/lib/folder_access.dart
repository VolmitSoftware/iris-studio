/// Lets Studio back into a folder that the user chose in an earlier session.
abstract interface class FolderAccess {
  /// What [enter] needs later, or null where a path is enough.
  Future<String?> keep(String path);

  /// Where the folder is now, with the bookmark for the next time. Null when the system does not
  /// find it or does not let Studio in.
  Future<(String path, String bookmark)?> enter(String bookmark);
  Future<void> leave(String path);
}

/// For systems that do not lock an app out of a path it knows.
class FreeAccess implements FolderAccess {
  const FreeAccess();
  @override
  Future<String?> keep(String path) async => null;
  @override
  Future<(String, String)?> enter(String bookmark) async => null;
  @override
  Future<void> leave(String path) async {}
}
