part of 'region.dart';

/// Colors, shapes and faces of block states, shared by every area drawn with
/// the same atlas. Live terrain replaces its volume whenever chunks arrive.
class _Materials {
  static final Expando<_Materials> _shared = Expando<_Materials>();
  final Atlas atlas;
  final Map<String, _Material> _entries = <String, _Material>{};
  _Materials._(this.atlas);
  static _Materials of(Atlas atlas) =>
      _shared[atlas] ??= _Materials._(atlas);

  _Material operator [](String block) {
    // Six resolved faces take 6 KB, so this holds at most 24 MB.
    if (_entries.length >= 4096 && !_entries.containsKey(block)) {
      _entries.clear();
    }
    return _entries[block] ??= _Material(atlas, block);
  }
}

/// The average color of what a block shows of itself, as [Pixels] keep it.
int blockColor(Atlas atlas, String block) => _Materials.of(atlas)[block].color;

class _Material {
  final Atlas atlas;
  final String block, name;
  _Material(this.atlas, this.block)
    : name = block.split('[').first.split(':').last;

  late final VoxelShape? shape = atlas.shape(name, inlineStates(block));
  late final ({int color, int coverage}) _surface = _average();
  int get color => _surface.color;

  /// Share of the block's sprite that is opaque, out of 256.
  int get coverage => _surface.coverage;
  final List<Uint32List?> _faces = List<Uint32List?>.filled(6, null);

  /// Without a texture every texel is zero.
  Uint32List face(int side) => _faces[side] ??= (shape?.wet == true ? atlas.solidFace : atlas.face)(
    name,
    inlineStates(block),
    const <String>['up', 'down', 'east', 'west', 'south', 'north'][side],
  );

  ({int color, int coverage}) _average() {
    int r = 0, g = 0, b = 0, count = 0;
    if (atlas.knows(name)) {
      final Pixels tile = Model.blockSprite(atlas, block, 0);
      for (int i = 0; i < tile.rgba.length; i++) {
        // Prefer the lit top. Very low models such as lily pads sit
        // entirely below the midpoint, so sample their visible pixels too.
        if (i == tile.height ~/ 2 * tile.width && count != 0) break;
        final int p = tile.rgba[i];
        if (p >>> 24 == 0) continue;
        r += p & 255;
        g += p >> 8 & 255;
        b += p >> 16 & 255;
        count++;
      }
    }
    if (count == 0) {
      final int rgb = Model.materialColor(name);
      return (
        color: 0xff000000 | (rgb >> 16) | (rgb & 0xff00) | ((rgb & 255) << 16),
        coverage: 256,
      );
    }
    return (
      color: 0xff000000 |
          (r ~/ count) |
          ((g ~/ count) << 8) |
          ((b ~/ count) << 16),
      coverage: (count ~/ 6).clamp(0, 256),
    );
  }
}
