part of 'studio.dart';

/// Draw either edge of a radial profile. Commit the stroke as one recipe edit.
class _CrownEditor extends StatefulWidget {
  final Json colony;
  final Map<String, double> params;
  final void Function(List<List<num>>?) save;
  const _CrownEditor(this.colony, this.params, this.save, {super.key});

  @override
  State<_CrownEditor> createState() => _CrownEditorState();
}

class _CrownEditorState extends State<_CrownEditor> {
  static const count = 25;
  List<double>? stroke;
  int? previous;
  double get maximum => PartColony.profileRange.max.toDouble();
  List<double> profile() => List.generate(count, (i) => crownRadius(widget.colony, widget.params, i / (count - 1)).clamp(0, maximum));

  void trace(double x, double y, double width, double height) {
    final i = ((1 - y / height) * (count - 1)).round().clamp(0, count - 1);
    final r = ((x * 2 / width - 1).abs() * maximum).clamp(0.0, maximum);
    setState(() {
      final points = stroke ??= profile();
      final start = previous ?? i;
      final before = points[start];
      for (int j = math.min(i, start); j <= math.max(i, start); j++) {
        points[j] = i == start ? r : before + (r - before) * (j - start) / (i - start);
      }
      previous = i;
    });
  }

  void release(bool cancelled) {
    final points = stroke;
    setState(() {
      previous = null;
      stroke = null;
    });
    if (cancelled || points == null) return;
    widget.save([
      for (final (i, r) in points.indexed) [i / (count - 1), (r * 100).round() / 100],
    ]);
  }

  Pixels render(bool dark) {
    const w = 512, h = 264;
    final image = opaqueCanvas(w, h, dark ? 0x202125 : 0xfafbfc);
    final curve = stroke ?? profile();
    for (int y = 0; y < h; y++) {
      final u = (1 - y / (h - 1)) * (count - 1);
      final radius = curve[u.floor()] * (1 - u % 1) + curve[u.ceil()] * (u % 1);
      final half = (radius / maximum * 249).round();
      fillOpaque(image, 256 - half, y, 256 + half, y, dark ? 0x264b79 : 0xc6dafa);
      for (final x in [256 - half, 256 + half]) {
        fillOpaque(image, x - 2, y, x + 2, y, dark ? 0x85b4ff : 0x2555a0);
      }
    }
    for (final x in [128, 256, 384]) {
      for (int y = 0; y < h - 4; y += 9) {
        fillOpaque(image, x, y, x + 1, y + 3, dark ? 0x9fb2ce : 0x59739a);
      }
    }
    return Pixels.of(image);
  }

  @override
  Widget build(BuildContext context) => stack([
    Row(
      children: [
        Expanded(child: heading('Crown profile')),
        tool('Use crown shape', widget.colony['profile'] == null ? null : () => widget.save(null)),
      ],
    ),
    LayoutBuilder(
      builder: (_, bounds) {
        final w = bounds.maxWidth;
        const h = 150.0;
        void draw(double x, double y) => trace(x, y, w, h);
        return SizedBox(
          width: w,
          height: h,
          child: Surface(
            render(context.isDark),
            w,
            h,
            'Draw crown profile',
            cursor: SurfaceCursor.crosshair,
            pick: (x, y) {
              draw(x, y);
              release(false);
            },
            dragStart: draw,
            dragUpdate: draw,
            dragEnd: release,
          ).widget(),
        );
      },
    ),
    hint('Draw either edge from base to tip. The outer guides mark the set radius. Release to grow the tree.'),
  ], gap: 5);
}
