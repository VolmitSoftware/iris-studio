part of 'region.dart';

/// Atlas faces are oriented and scaled once per material and zoom tier.
class _Sprites {
  static final Expando<_Sprites> _shared = Expando<_Sprites>();
  static _Sprites of(Atlas atlas) => _shared[atlas] ??= _Sprites._(atlas);
  final Atlas atlas;
  _Sprites._(this.atlas);

  // Sprites unused since the recent half last filled up are dropped, so a
  // full cache never starts over in the middle of a frame.
  static const int _half = 16000000;
  Map<(String, int, int), Uint32List> _recent = <(String, int, int), Uint32List>{},
      _older = <(String, int, int), Uint32List>{};

  // Project the pack's tinted top diamond onto either visible face. The
  // four variants keep the expensive texture sampling out of the draw loop.
  List<Uint32List> grassFaces(Uint32List tile, int scale) {
    final int edge = scale * 2;
    final List<Uint32List> faces = <Uint32List>[
      tile,
      for (int i = 1; i <= 3; i++) Uint32List.fromList(tile),
    ];
    for (int x = 0; x < edge; x++) {
      final bool right = x >= scale;
      final int u = right ? x - scale : x;
      final int start = scale - ((x + .5 - scale).abs() / 2).round();
      for (int v = 0; v < scale; v++) {
        final int p = (start + v) * edge + x;
        final int top = ((u + v) ~/ 2) * edge + scale + u - v - (u > v ? 1 : 0);
        final int color = RegionRenderer._shade(tile[top], right ? 179 : 220);
        faces[right ? 2 : 1][p] = faces[3][p] = color;
      }
    }
    return faces;
  }

  int _bytes = 0;
  Uint32List tile(String block, int turn, int edge) {
    final (String, int, int) key = (block, turn & 3, edge);
    if (_recent[key] case final Uint32List tile?) return tile;
    final Uint32List tile = _older[key] ?? _draw(block, turn, edge);
    _bytes += edge * edge * 4;
    if (_bytes > _half) {
      _older = _recent;
      _recent = <(String, int, int), Uint32List>{};
      _bytes = edge * edge * 4;
    }
    return _recent[key] = tile;
  }

  Uint32List _draw(String block, int turn, int edge) {
    final int density = (edge ~/ 64).clamp(1, 8);
    final im.Image sprite = Model.blockSprite(atlas, block, turn, fallback: true, density: density);
    final Uint32List pixels = Uint32List(edge * edge);
    final int size = sprite.width == 68 * density ? 64 * density : sprite.width;
    final int margin = (sprite.width - size) ~/ 2;
    final String material = block.split('[').first.split(':').last;
    final bool fluid = edge <= 8 && _waterKind(block) != 0;
    final bool leaves =
        material.endsWith('_leaves') && size > edge && size % edge == 0;
    final Uint8List texels = sprite.toUint8List();
    final int stride = sprite.width;
    for (int i = 0; i < pixels.length; i++) {
      final int x = margin + ((i % edge + .5) * size / edge).floor();
      final int y = margin + ((i ~/ edge + .5) * size / edge).floor();
      final int at = (y * stride + x) * 4;
      if (leaves) {
        // Integrate alpha over the texel footprint. Point sampling repeats
        // the same oversized holes on every distant leaf block.
        final int step = size ~/ edge;
        int red = 0, green = 0, blue = 0, alpha = 0;
        for (int v = y - step ~/ 2; v < y - step ~/ 2 + step; v++) {
          for (int u = x - step ~/ 2; u < x - step ~/ 2 + step; u++) {
            final int k = (v * stride + u) * 4, a = texels[k + 3];
            alpha += a;
            red += texels[k] * a;
            green += texels[k + 1] * a;
            blue += texels[k + 2] * a;
          }
        }
        if (alpha != 0) {
          pixels[i] =
              red ~/ alpha |
              (green ~/ alpha) << 8 |
              (blue ~/ alpha) << 16 |
              (alpha ~/ (step * step)) << 24;
        }
        continue;
      }
      if (fluid && texels[at + 3] > 0) {
        // A single bright texel repeated on every water block reads as
        // a dot grid. Average the covered texels, keeping the silhouette
        // and translucency of the original water model.
        final int radius = size ~/ edge ~/ 2;
        int red = 0, green = 0, blue = 0, count = 0;
        for (int v = y - radius; v < y + radius; v++) {
          for (int u = x - radius; u < x + radius; u++) {
            final int k = (v * stride + u) * 4;
            if (texels[k + 3] == 0) continue;
            red += texels[k];
            green += texels[k + 1];
            blue += texels[k + 2];
            count++;
          }
        }
        pixels[i] =
            red ~/ count |
            (green ~/ count) << 8 |
            (blue ~/ count) << 16 |
            texels[at + 3] << 24;
        continue;
      }
      pixels[i] =
          texels[at] |
          texels[at + 1] << 8 |
          texels[at + 2] << 16 |
          texels[at + 3] << 24;
    }
    return pixels;
  }
}

extension on Pixels {
  void blit(Uint32List sprite, int edge, int left, int top, {int light = 256}) {
    final Uint32List pixels = rgba;
    final int x0 = math.max(0, -left), x1 = math.min(edge, width - left);
    final int y0 = math.max(0, -top), y1 = math.min(edge, height - top);
    for (int y = y0; y < y1; y++) {
      int pos = (top + y) * width + left + x0;
      int i = y * edge + x0;
      for (int x = x0; x < x1; x++, i++, pos++) {
        final int sample = sprite[i], alpha = sample >>> 24;
        if (alpha == 0) continue;
        final int pixel = light == 256
            ? sample
            : (alpha << 24) | (RegionRenderer._shade(sample, light) & 0xffffff);
        if (alpha == 255) {
          pixels[pos] = pixel;
          continue;
        }
        final int back = pixels[pos];
        if (back == 0) {
          pixels[pos] = pixel;
          continue;
        }
        final int behind = (back >>> 24) * (255 - alpha) ~/ 255;
        final int total = alpha + behind;
        pixels[pos] =
            ((pixel & 255) * alpha + (back & 255) * behind) ~/ total |
            (((pixel >>> 8) & 255) * alpha + ((back >>> 8) & 255) * behind) ~/
                total <<
                8 |
            (((pixel >>> 16) & 255) * alpha + ((back >>> 16) & 255) * behind) ~/
                total <<
                16 |
            total << 24;
      }
    }
  }
}
