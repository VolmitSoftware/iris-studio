part of 'studio.dart';

/// The way from a picture to the editor of what it shows, and back.
extension _EditInPack on _Studio {
  /// The thing on screen in a view, and the part of its design that shows there.
  ({String file, String part})? get onScreen {
    if (side != Side.views) return null;
    if (onMap || inRegion || view == regionView) return (file: worldThing, part: worldPart);
    if (!pack.files.containsKey(path)) return null;
    return (file: path, part: view == 'Materials' ? 'Materials' : '');
  }

  Widget editInPack(String file, {String part = ''}) =>
      _Press('Edit in Pack', () => _openInPack(file, part), outlined: true, tip: 'Edit in Pack (E)');

  void _openInPack(String file, String part) {
    if (onMap && rivers && file == pack.dimension) return editWaterAt(file);
    final int variant = modelIndex;
    openResource(file, section: 'Design', part: part);
    if (file.startsWith('procedural/')) setState(() => showVariant(file, variant));
  }

  /// The way back, for a [file] that a view can show.
  Widget? showInViews(String file, {bool compact = false}) => viewOf(file) == null
      ? null
      : _Press(
          'Show in Views',
          () => showFile(file),
          outlined: true,
          tip: 'Show in Views (V)',
          padding: compact ? 6 : 8,
          child: compact ? ArcaneIcon.eye(size: IconSize.sm) : null,
        );

  /// The same place and look in every view: what it is on the left, then the way into Pack.
  /// The name of the thing takes up to [room], where [left] does not have it already.
  Widget viewHeader(List<Widget> left, {double room = 0, String? window, Widget? close}) {
    final ({String file, String part})? thing = onScreen;
    return Container(
      height: _editorHeader,
      color: paint.editor,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Row(spacing: 6, children: <Widget>[
        ...left,
        if (thing != null) ...<Widget>[
          if (room > 0) ...<Widget>[
            fileIcon(thing.file),
            Container(constraints: BoxConstraints(maxWidth: room), child: label(nameOf(thing.file).full, bold: true)),
          ],
          editInPack(thing.file, part: thing.part),
        ],
        if (window != null)
          if (windows.containsKey(window))
            tool('Dock', () => dock(window), icon: ArcaneIcon.panelRight)
          else if (!narrow)
            detachTool(_windowTitle(window), region: window),
        ?close,
      ]),
    );
  }

  /// Whether the noise atlas shows a picture beside its wall.
  bool get noiseOpen => tab == 'Tool' && view == noiseView && (path.isNotEmpty || (viewPictures.atlas?.style ?? '').isNotEmpty);

  void closeNoise() => setState(() {
    if (generating) cancelGeneration();
    path = '';
    viewPictures.atlas?.style = '';
  });

  /// E in a view, V in Pack.
  bool crossOver(String key) {
    if (key == 'E') {
      final ({String file, String part})? thing = onScreen;
      if (thing == null && !wallShown) return false;
      thing == null ? editObjects() : _openInPack(thing.file, thing.part);
      return true;
    }
    if (key == 'V' && tab == 'Objects') {
      showView(objectsView);
      return true;
    }
    if (key == 'V' && tab == 'Resources' && viewOf(path) != null) {
      showFile(path);
      return true;
    }
    return false;
  }
}
