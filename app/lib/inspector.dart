part of 'studio.dart';

/// A design edits the same resource bytes, history and links as Settings.
/// Resolve the owner again for every edit, including delayed blur events.
extension _Inspector on _Studio {
  void mutate(void Function(Json document) apply, {String? resource}) {
    // A field that loses the keyboard can write after another side was opened.
    final String target = resource ?? packFile;
    if (history == null || !pack.files.containsKey(target)) return;
    try {
      final doc = pack.read(target);
      apply(doc);
      final next = pack.write(target, doc);
      change(() => history!.edit(next));
    } catch (error) {
      setState(() => message = problemText(error));
    }
  }

  Widget inspectorField(
    String name,
    dynamic value,
    void Function(dynamic) write, {
    String? title,
    bool decimal = false,
    num? min,
    num? max,
    double width = 98,
    bool inline = true,
    bool live = false,
  }) {
    final field = _Scalar(
      key: ValueKey('$path/$name'),
      name: name,
      placeholder: title,
      value: value,
      schema: {
        'type': decimal ? 'number' : Schemas.kind(value),
        'minimum': ?min,
        'maximum': ?max,
      },
      write: write,
      live: live,
    );
    final caption = label(title ?? name, size: 12, muted: true);
    if (!inline) return stack([caption, field], gap: 3);
    return Row(
      spacing: 6,
      children: [
        SizedBox(width: width, child: caption),
        Expanded(child: field),
      ],
    );
  }

  void selectAsset(
    String title,
    Iterable<String> choices,
    String selected,
    void Function(String) onSelect,
  ) => pickChoice(
    title,
    selected,
    fileChoices(choices, detail: (String file) => counted(index.usedBy[file]?.length ?? 0, 'reference')),
    onSelect,
  );

  /// Both hosts use the same inspector layout, stacking it below the
  /// preview on screens that cannot fit the two columns.
  Widget splitView(
    double w,
    double h,
    Widget scene,
    Widget? inspector, {
    double width = 326,
    String? id,
    double minScene = 320,
    bool keepScene = false,
  }) {
    final String key = id ?? '$tab-$path';
    final double maxSide = w - minScene;
    final double side = paneWidth('Design controls', math.min(width, w * .49), 302, maxSide);
    final Widget controls = inspector ?? const SizedBox.shrink();
    if (previewDetached && !keepScene) return scroll(inset(controls), h, id: 'inspector-$key');
    if (inspector == null) return scroll(scene, h, id: 'scene-$key');
    if (maxSide < 302) {
      return scroll(
        stack(<Widget>[
          scene,
          Container(color: paint.panel, child: inset(controls, x: 10, y: 10)),
        ], gap: 0),
        h,
        id: 'narrow-$key',
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Expanded(child: scroll(scene, h, id: 'scene-$key')),
        paneDivider('Design controls', side, h, 302, maxSide),
        Container(
          color: paint.panel,
          width: side - 6,
          height: h,
          child: scroll(inset(controls, x: 12, y: 10), h, id: 'inspector-$key'),
        ),
      ],
    );
  }

  /// Opens the setting at [trail] in the settings of the open file.
  void jump(List<dynamic> trail) => setState(() {
    revealBranch = true;
    crumbs
      ..clear()
      ..addAll(trail);
    filter = '';
    pane = 'Settings';
    selectedKey = '';
  });
}
