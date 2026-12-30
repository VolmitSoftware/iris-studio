part of 'studio.dart';

/// The inspector is rebuilt below the graph when the window narrows.
class _StencilMode {
  bool open = false, erase = false;
}

/// Paint on the incoming shape. One stroke creates a single undo step.
class _StencilEditor extends StatefulWidget {
  final Json mask;
  final _StencilMode mode;
  final Object source;
  final ({int columns, int rows, Set<(int, int)> cells}) Function(bool, int, int) silhouette;
  final void Function(String, Object?) save;
  const _StencilEditor({
    super.key,
    required this.mask,
    required this.mode,
    required this.source,
    required this.silhouette,
    required this.save,
  });

  @override
  State<_StencilEditor> createState() => _StencilEditorState();
}

class _StencilEditorState extends State<_StencilEditor> {
  bool get open => widget.mode.open;
  bool get erase => widget.mode.erase;
  bool get overhead => flagOr(widget.mask['overhead'], WarpMask.overhead);
  List<String> get rows => (widget.mask['stencil'] as List<dynamic>? ?? const []).cast<String>();
  int columns = 1, lines = 1;
  (int, int)? last;
  Set<(int, int)>? stroke;
  Object? cached;
  Set<(int, int)> shape = {};

  Set<(int, int)> painted() {
    final grid = rows;
    return {
      for (int y = 0; y < grid.length; y++)
        for (int x = 0; x < grid[y].length; x++)
          if (grid[y][x] == '1') (x, y),
    };
  }

  void trace(double u, double v) {
    final x = (u * columns).floor().clamp(0, columns - 1);
    final y = (v * lines).floor().clamp(0, lines - 1);
    final (a, b) = last ?? (x, y);
    final steps = math.max(1, math.max((x - a).abs(), (y - b).abs()));
    final dots = stroke ??= painted();
    for (int i = 0; i <= steps; i++) {
      final cx = (a + (x - a) * i / steps).round(), cy = (b + (y - b) * i / steps).round();
      final rx = columns ~/ 28, ry = lines ~/ 28;
      for (int dx = -rx; dx <= rx; dx++) {
        for (int dy = -ry; dy <= ry; dy++) {
          if (erase) {
            dots.remove((cx + dx, cy + dy));
          } else {
            dots.add((cx + dx, cy + dy));
          }
        }
      }
    }
    setState(() => last = (x, y));
  }

  void finish(bool cancelled) {
    final dots = stroke;
    setState(() {
      last = null;
      stroke = null;
    });
    if (!cancelled && dots != null) {
      widget.save('stencil', [
        for (int y = 0; y < lines; y++) List.generate(columns, (x) => dots.contains((x, y)) ? '1' : '0').join(),
      ]);
    }
  }

  Pixels render(bool dark) {
    final width = rows.isEmpty ? 0 : rows.first.length;
    final key = (widget.source, overhead, width, rows.length);
    if (cached != key) {
      final projection = widget.silhouette(overhead, width, rows.length);
      shape = projection.cells;
      columns = projection.columns;
      lines = projection.rows;
      cached = key;
    }
    final ink = stroke ?? painted();
    const side = 512;
    final image = opaqueCanvas(side, side, dark ? 0x202125 : 0xfafbfc);
    for (final (x, y) in {...shape, ...ink}) {
      if (x < 0 || x >= columns || y < 0 || y >= lines) continue;
      final color = ink.contains((x, y))
          ? shape.contains((x, y))
                ? (dark ? 0x82b9ff : 0x1756ac)
                : (dark ? 0x264b79 : 0xc6dafa)
          : (dark ? 0x80828a : 0xa3a6af);
      fillOpaque(
        image,
        x * side ~/ columns,
        y * side ~/ lines,
        (x + 1) * side ~/ columns - 1,
        (y + 1) * side ~/ lines - 1,
        color,
      );
    }
    return Pixels.of(image);
  }

  @override
  Widget build(BuildContext context) {
    if (!Recipe.validStencil(widget.mask['stencil'])) {
      return tool('Remove paint', () => widget.save('stencil', null));
    }
    return stack([
      bar([
        tool(open ? 'Close brush' : 'Paint mask', () => setState(() => widget.mode.open = !open), active: open),
        if (rows.isNotEmpty) tool('Remove paint', () => widget.save('stencil', null)),
      ]),
      if (open) ...[
        bar([
          tool('Front', () => widget.save('overhead', false), active: !overhead),
          tool('Above', () => widget.save('overhead', true), active: overhead),
          tool('Erase', () => setState(() => widget.mode.erase = !erase), active: erase),
        ]),
        LayoutBuilder(
          builder: (_, box) {
            final side = math.min(box.maxWidth, 224.0);
            void draw(double x, double y) => trace(x / side, y / side);
            return Center(
              child: SizedBox(
                width: side,
                height: side,
                child: Surface(
                  render(context.isDark),
                  side,
                  side,
                  'Paint the silhouette',
                  cursor: SurfaceCursor.crosshair,
                  pick: (x, y) {
                    draw(x, y);
                    finish(false);
                  },
                  dragStart: draw,
                  dragUpdate: draw,
                  dragEnd: finish,
                ).widget(),
              ),
            );
          },
        ),
        hint('Draw through the gray shape. Blue marks the selected area before the other mask rules.'),
      ],
    ], gap: 5);
  }
}
