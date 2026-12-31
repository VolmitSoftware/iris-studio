part of 'studio.dart';

/// A saved object as blocks, with what stands beside it.
extension _ObjectPicture on _Studio {
  /// Takes the open object as the model. Returns what keeps it from being drawn.
  String? readObject([String? file]) {
    try {
      showFixedModel(file ?? path);
      return null;
    } on FormatException catch (error) {
      return error.message;
    }
  }

  Widget objectScene(double h, {List<Widget> tools = const <Widget>[], String? object}) {
    final String file = object ?? path;
    final List<Widget> controls = <Widget>[
      if (canSampleTools) action('Render model', generating ? null : generateModels, primary: true),
      ...tools,
    ];
    return inset(
      stack(<Widget>[
        if (controls.isNotEmpty) previewToolbar(controls),
        if (viewError.isNotEmpty) problemLine(viewError, viewProblem),
        objectViewport(
          doorUI.marked(this, file, models.first),
          math.max(174, h - (controls.isEmpty ? 24 : 66)),
          'Object preview',
          file,
          highlight: objectUI.material.isEmpty ? null : objectUI.material,
          plain: models.first,
          aim: doorAim(file),
        ),
      ], gap: 6),
    );
  }

  List<Widget> objectFacts() {
    final FixedObject fixed = objectUI.fixed(pack.files[path]!);
    return <Widget>[
      heading(nameOf(path).title),
      label('${fixed.width} × ${fixed.height} × ${fixed.depth} blocks', muted: true),
      hint(<String>[
        counted(models.first.voxels.length, 'visible block'),
        if (fixed.tiles > 0) counted(fixed.tiles, 'tile record'),
      ].join('  ·  ')),
    ];
  }
}
