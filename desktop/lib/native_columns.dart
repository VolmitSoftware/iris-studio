import 'dart:ffi';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:iris_studio/region.dart';

/// The columns of volumes outside the Dart heap, where every thread reads them at the same address.
abstract final class NativeColumns {
  static final Expando<(int, int)> _known = Expando<(int, int)>();

  /// Zeros, freed with the list.
  static (Uint32List, int) allocate(int length) {
    final Pointer<Uint32> at = calloc<Uint32>(length);
    return (at.asTypedList(length, finalizer: calloc.nativeFree), at.address);
  }

  /// Memory for another thread to [own].
  static (Uint32List, int) lend(int length) {
    final Pointer<Uint32> at = calloc<Uint32>(length);
    return (at.asTypedList(length), at.address);
  }

  static Uint32List own(int address, int length) =>
      Pointer<Uint32>.fromAddress(address).asTypedList(length, finalizer: calloc.nativeFree);
  static Uint32List view(int address, int length) => Pointer<Uint32>.fromAddress(address).asTypedList(length);

  static void remember(RegionVolume volume, (int, int) addresses) => _known[volume] = addresses;

  /// Where [volume] keeps its runs and offsets. The first call moves them.
  static (int, int) of(RegionVolume volume) => _known[volume] ??= () {
    final List<int> addresses = <int>[];
    volume.move((Uint32List from) {
      final (Uint32List to, int address) = allocate(from.length);
      addresses.add(address);
      return to..setAll(0, from);
    });
    return (addresses.first, addresses.last);
  }();
}
