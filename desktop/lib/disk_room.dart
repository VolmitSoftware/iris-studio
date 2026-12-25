import 'dart:io';

/// Whether a write failed because the disk or the user's share of it is full.
bool noRoom(FileSystemException error) =>
    (Platform.isWindows ? const <int>[39, 112] : const <int>[28, 69, 122]).contains(error.osError?.errorCode);
