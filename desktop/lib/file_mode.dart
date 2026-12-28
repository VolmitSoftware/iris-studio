import 'dart:ffi';

import 'package:ffi/ffi.dart';

/// Sets who may use the file at [path]. Not for Windows.
void setFileMode(String path, int mode) {
  final Pointer<Utf8> name = path.toNativeUtf8();
  _chmod(name, mode);
  malloc.free(name);
}

final int Function(Pointer<Utf8>, int) _chmod = DynamicLibrary.process()
    .lookupFunction<Int32 Function(Pointer<Utf8>, Uint32), int Function(Pointer<Utf8>, int)>('chmod');
