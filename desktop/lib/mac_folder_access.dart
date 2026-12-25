import 'package:flutter/services.dart';

import 'folder_access.dart';

/// The bookmarks that let a sandboxed app open a folder without asking again.
class MacFolderAccess implements FolderAccess {
  static const MethodChannel _channel = MethodChannel('iris.studio/folders');
  const MacFolderAccess();

  @override
  Future<String?> keep(String path) => _channel.invokeMethod<String>('keep', path);

  @override
  Future<(String, String)?> enter(String bookmark) async =>
      switch (await _channel.invokeListMethod<String>('enter', bookmark)) {
        [final String path, final String next] => (path, next),
        _ => null,
      };

  @override
  Future<void> leave(String path) => _channel.invokeMethod<void>('leave', path);
}
