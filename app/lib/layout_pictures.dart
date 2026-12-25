part of 'studio.dart';

extension _LayoutPictures on _Studio {
  /// The wall, rooms and corridors a layout builds itself, or null when it has none.
  Widget? layoutPictures(Json layout) {
    final int seed = structureUI.layoutSeed;
    final List<(String, Model Function())> parts = layoutSketches(pack, layout, seed);
    if (parts.isEmpty) return null;
    Widget picture(int i) {
      final String name = words(parts[i].$1.toLowerCase());
      return _thumbnail(
        name,
        name,
        _Drawn(
          (i, parts[i].$1, pack, widget.atlas, seed),
          null,
          () => parts[i].$2().render(widget.atlas, pixels: 144),
          alt: name,
          height: 78,
          keep: true,
        ),
        null,
      );
    }

    return LayoutBuilder(
      builder: (_, BoxConstraints bounds) {
        final int across = math.max(2, bounds.maxWidth ~/ 120);
        return stack(<Widget>[
          for (int row = 0; row < parts.length; row += across)
            Row(
              spacing: 3,
              children: <Widget>[
                for (int i = row; i < row + across; i++)
                  i < parts.length ? picture(i) : const Expanded(child: SizedBox.shrink()),
              ],
            ),
        ], gap: 3);
      },
    );
  }
}
