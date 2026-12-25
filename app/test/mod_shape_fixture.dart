import 'dart:typed_data';

import 'package:iris_studio/mod_shape_blocks.dart';
import 'package:iris_studio/nbt.dart';

/// A template of [states], each block with its place in them and what it holds.
Uint8List templateFile(int width, int height, int depth, List<String> states, List<(int, int, int, int, Map<String, Nbt>?)> blocks) {
  Nbt whole(List<int> values) => Nbt.list(<Nbt>[for (final int value in values) Nbt.int32(value)]);
  final NbtWriter out = NbtWriter()
    ..open(NbtType.compound, '')
    ..add('size', whole(<int>[width, height, depth]))
    ..add('palette', Nbt.list(<Nbt>[
      for (final String state in states)
        Nbt.compound(<String, Nbt>{
          'Name': Nbt.text(idOf(state)),
          if (valuesOf(state).isNotEmpty)
            'Properties': Nbt.compound(<String, Nbt>{for (final MapEntry<String, String> value in valuesOf(state).entries) value.key: Nbt.text(value.value)}),
        }),
    ]))
    ..add('blocks', Nbt.list(<Nbt>[
      for (final (int x, int y, int z, int state, Map<String, Nbt>? tile) in blocks)
        Nbt.compound(<String, Nbt>{'pos': whole(<int>[x, y, z]), 'state': Nbt.int32(state), if (tile != null) 'nbt': Nbt.compound(tile)}),
    ]))
    ..add('entities', const Nbt.list(<Nbt>[]))
    ..close();
  return out.take();
}
