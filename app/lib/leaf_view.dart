part of 'studio.dart';

/// Where leaves are fixed from.
extension _LeafView on _Studio {
  /// Null for recipes, which grow their leaves anew each time.
  Widget? leafTool(List<WallObject> objects) {
    bool isFile(WallObject object) => object.variant == null;
    if (objects.isNotEmpty && !objects.any(isFile)) return null;
    return tool(
      'Fix leaves',
      objects.isEmpty ? null : () => showLeaves(<String>[for (final WallObject each in objects.where(isFile)) each.path]),
      icon: narrow ? ArcaneIcon.leaf : null,
    );
  }

  void showLeaves(List<String> files) =>
      panel('Fix leaves', (double w, double h) => loadPart(_LaterPart.leaves, h, () => leaf_desk.drawLeaves(this, files, w, h)));
}
