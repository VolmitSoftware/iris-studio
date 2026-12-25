part of 'recipes.dart';

extension _GrownDrawings on Growth {
  _Host _drawing(_Brush brush) {
    final Drawing drawing = Drawing(brush.shape);
    final _Footing box = brush.standing(drawing.width, drawing.depth, drawing.height);
    void draw({required bool clears}) {
      for (final (:int up, :int height, :int right, :int out, :List<String> rows) in drawing.layers) {
        for (final (int z, String row) in rows.indexed) {
          for (int x = 0; x < row.length; x++) {
            if (_full) return;
            final DrawnInk? ink = drawing.inks[row[x]];
            if (ink == null || flagOr(ink.symbol['clear'], DrawingSymbol.clear) != clears) continue;
            final int atX = box.minX + right + x, atZ = box.minZ + out + z;
            for (int y = up; y < up + height; y++) {
              clears ? brush.clear(atX, y, atZ) : _putPiece(brush, ink.symbol, atX, y, atZ, ink.quarters, stands: isUpright(ink.symbol));
            }
          }
        }
      }
    }

    // The other half of a bed may lie on a character that clears.
    draw(clears: true);
    draw(clears: false);
    return _stand(brush, box);
  }

  /// Places the fixture or the cut material of [piece], and gives the spot of a bed's other half.
  /// One that [stands] is not turned.
  (int, int)? _putPiece(_Brush brush, Json piece, int x, int y, int z, int quarters, {bool stands = false}) {
    final Object? fixture = snippetEntry(pack, 'snippet/procedural-fixture', piece['fixture']) ?? piece['fixture'];
    final String role = '${piece['role'] ?? FurnitureBlock.role}';
    final String? named = switch (fixture) {
      final Json held => '${held['block'] ?? ProceduralFixture.block}',
      final String name => name,
      _ => null,
    };
    final _Cut cut = _Cut(
      named == null ? '${piece['form'] ?? FurnitureBlock.form}' : FurnitureBlock.form,
      quarters,
      upper: flagOr(piece['upper'], FurnitureBlock.upper),
    );
    brush.put(x, y, z, as: role.isEmpty ? null : role, block: named, cut: stands ? null : cut);
    if (named == null || !_Hung(named).name.endsWith('_bed')) return null;
    final (int aside, int away) = Growth._turned(0, 1, quarters);
    brush.put(x + aside, y, z + away, block: named, cut: cut.foot);
    return (x + aside, z + away);
  }
}
