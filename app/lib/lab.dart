part of 'studio.dart';

/// Pictures still to be drawn, as many per task as fit into 12 ms.
class _Drawings {
  static final Set<_DrawnState> _waiting = <_DrawnState>{};
  static Timer? _timer;

  static void add(_DrawnState picture) {
    _waiting.add(picture);
    _timer ??= Timer(Duration.zero, _run);
  }

  static void remove(_DrawnState picture) {
    _waiting.remove(picture);
    if (_waiting.isNotEmpty) return;
    _timer?.cancel();
    _timer = null;
  }

  static void _run() {
    final Stopwatch clock = Stopwatch()..start();
    try {
      while (_waiting.isNotEmpty && clock.elapsedMilliseconds < 12) {
        final _DrawnState next = _waiting.first;
        _waiting.remove(next);
        next._draw();
      }
    } finally {
      _timer = _waiting.isEmpty ? null : Timer(Duration.zero, _run);
    }
  }
}

/// A small picture that is drawn after the page around it is shown.
class _Drawn extends StatefulWidget {
  /// Identifies the picture. The widget draws again when it changes.
  final Object subject;

  /// Null before [draw] made it.
  final Raster? ready;

  /// Null when there is no picture of the subject.
  final Raster? Function() draw;
  final String alt;
  final double? width;
  final double height;

  /// Shows the old picture until the new one is drawn.
  final bool keep;

  /// Stands in for a picture that does not exist.
  final Widget? missing;
  const _Drawn(this.subject, this.ready, this.draw,
      {required this.alt, required this.height, this.width, this.keep = false, this.missing});
  @override
  State<_Drawn> createState() => _DrawnState();
}

class _DrawnState extends State<_Drawn> {
  Raster? _image;
  bool _absent = false;

  void _take() {
    _absent = false;
    _image = widget.ready ?? (widget.keep ? _image : null);
    if (widget.ready == null) _Drawings.add(this);
  }

  void _draw() => setState(() {
    try {
      _image = widget.draw();
    } on Exception {
      _image = null;
    }
    _absent = _image == null;
  });

  @override
  void initState() {
    super.initState();
    _take();
  }

  @override
  void didUpdateWidget(_Drawn old) {
    super.didUpdateWidget(old);
    if (old.subject != widget.subject) _take();
  }

  @override
  void dispose() {
    _Drawings.remove(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _image == null
      ? SizedBox(
          width: widget.width,
          height: widget.height,
          child: _absent ? Center(child: widget.missing ?? const Text('Unreadable')) : null,
        )
      : picture(
          _image!,
          alt: widget.alt,
          width: widget.width,
          height: widget.height,
          fillWidth: widget.width == null,
        );
}

/// A picture that a sketch makes once it is on the screen.
class _Sketched extends StatefulWidget {
  final PictureQueue queue;

  /// What the picture depends on.
  final Object subject;

  /// The last picture stays for the same one until the next is there.
  final Object thing;

  /// The picture where it is known.
  final Raster? ready;
  final SketchJob<Raster?> Function() draw;
  final double width, height;
  final String alt;

  /// Stand in for a picture that is not there yet, and for one that cannot be drawn.
  final Widget? blank, missing;
  const _Sketched(this.queue, this.subject, this.thing, this.draw,
      {required this.width, required this.height, this.ready, this.alt = '', this.blank, this.missing});
  @override
  State<_Sketched> createState() => _SketchedState();
}

class _SketchedState extends State<_Sketched> {
  Raster? _image;
  bool _missing = false;

  void _take() {
    _missing = false;
    final Raster? ready = widget.ready ?? widget.queue.shelf?.take(widget.subject);
    if (ready != null) {
      widget.queue.drop(this);
      _image = ready;
      return;
    }
    widget.queue.ask(this, widget.subject, widget.draw, (Raster? picture) {
      if (!mounted) return;
      setState(() {
        _image = picture;
        _missing = picture == null;
      });
    });
  }

  @override
  void initState() {
    super.initState();
    _take();
  }

  @override
  void didUpdateWidget(_Sketched old) {
    super.didUpdateWidget(old);
    if (old.queue != widget.queue) old.queue.drop(this);
    if (old.subject == widget.subject) return;
    if (old.thing != widget.thing) _image = null;
    _take();
  }

  @override
  void dispose() {
    widget.queue.drop(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => switch (_image) {
    final Raster image? => picture(image, alt: widget.alt, width: widget.width, height: widget.height),
    _ => SizedBox(width: widget.width, height: widget.height, child: _missing ? widget.missing ?? widget.blank : widget.blank),
  };
}

/// A picture that can be pressed, with its name under it.
Widget _thumbnail(
  String name,
  String caption,
  Widget image,
  void Function()? open, {
  bool active = false,
  String? tip,
}) => Expanded(
  child: _Press(
    name,
    open,
    fill: true,
    height: 108,
    active: active,
    padding: 3,
    tip: tip,
    child: stack([image, Center(child: label(caption, size: 11, muted: !active))], gap: 1),
  ),
);

class _ObjectState {
  final _objects = <Uint8List, FixedObject>{};
  final Map<(Uint8List, Atlas), Pixels> _icons = <(Uint8List, Atlas), Pixels>{};
  String material = '', materialQuery = '';
  void clear() {
    material = materialQuery = '';
    _objects.clear();
    _icons.clear();
  }

  FixedObject fixed(Uint8List bytes) {
    if (_objects.containsKey(bytes)) return _objects[bytes]!;
    if (_objects.length >= 12) _objects.remove(_objects.keys.first);
    return _objects[bytes] = FixedObject.read(bytes);
  }

  Pixels icon(Uint8List bytes, Atlas atlas) {
    final (Uint8List, Atlas) key = (bytes, atlas);
    if (_icons.length >= 96 && !_icons.containsKey(key)) {
      _icons.remove(_icons.keys.first);
    }
    return _icons.putIfAbsent(
      key,
      () => fixed(bytes).model.render(atlas, pixels: 140),
    );
  }
}

extension _Lab on _Studio {
  void showFixedModel(String file) {
    final bytes = pack.files[file]!;
    final model = objectUI.fixed(bytes).model;
    if (galleryPath == file && models.isNotEmpty) return;
    models = [model];
    galleryPath = file;
    modelIndex = 0;
    objectUI.material = '';
  }

  Widget objectViewport(Model model, double height, String name, String file,
      {int variant = 0, String? highlight, Model? plain, _Aiming? aim}) {
    if (model.voxels.isEmpty) {
      return SizedBox(height: height, child: Center(child: hint('No visible blocks in this model.')));
    }
    return scene(
      _TerrainView(
        key: ValueKey((file, name)),
        model: model,
        atlas: widget.atlas,
        highlight: highlight,
        height: height,
        example: false,
        caption: name,
        plain: plain,
        aim: aim,
        save: saveAs('${loadKey(file).split("/").last}-$variant'),
      ),
      height,
    );
  }

  Future<List<Model>> sampleModels(
    String resource,
    Report report, {
    int? previewSeed,
    double? decay,
  }) {
    final request = ModelTool(resource, previewSeed, decay: decay);
    return renderTool(
      request,
      report,
      () => host.models(pack, request.key, seed: previewSeed, decay: decay, report: report),
    );
  }

  void generateModels({int? previewSeed, double? decay}) {
    final resource = path;
    final procedural = fileType == 'procedural';
    generateView<List<Model>>(
      (report) => sampleModels(resource, report, previewSeed: previewSeed, decay: decay),
      (result) {
        if (path != resource ||
            result.isEmpty ||
            procedural &&
                (designer.previewSeed != previewSeed || designer.decay != decay || designer.isolated)) {
          return;
        }
        galleryPath = resource;
        models = result;
        if (procedural) {
          designer.exact = true;
          designer.icons.clear();
        }
        modelIndex = modelIndex.clamp(0, result.length - 1);
      },
    );
  }

  void placeObject({bool single = false}) {
    final selected = path;
    final key =
        referenceKey('objects', selected) + (single ? '#$modelIndex' : '');
    final choices = [...?index.byType['biomes'], ...?index.byType['regions']];
    selectAsset('Place ${nameOf(selected).title}${single ? ' #$modelIndex' : ''}', choices, '', (owner) {
      final model = models.isEmpty ? null : models[modelIndex];
      panel('Object placement', (w, h) => _ObjectTrial(
        this, owner, key, model, w, h, key: ValueKey((owner, key)),
      ));
    });
  }

  Widget objectPlacements() {
    final links = index.usedBy[path] ?? [];
    return stack([
      bar([
        action('Place object', () => placeObject(), primary: true),
        if (fileType == 'procedural' && models.isNotEmpty)
          action('Place #$modelIndex', () => placeObject(single: true)),
      ]),
      if (links.isNotEmpty) ...[
        group('Used by ${links.length}'),
        for (final Link link in links.take(8)) linkRow(link),
        if (links.length > 8)
          tool(
            'All references',
            () => openResource(path, section: 'Uses'),
          ),
      ],
    ], gap: 3);
  }

  Widget materialCounts(Model model) {
    final blocks = model.materials.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final q = objectUI.materialQuery.toLowerCase();
    final matches = blocks.where((e) => e.key.toLowerCase().contains(q));
    final Map<String, String> states = stateDifferences(model.materials.keys);
    return stack([
      group(counted(blocks.length, 'block state')),
      if (blocks.length > 8)
        searchBox(
          'Filter materials',
          objectUI.materialQuery,
          (s) => setState(() => objectUI.materialQuery = s),
        ),
      for (final e in matches.take(40))
        rowItem(
          'Highlight ${e.key}',
          () => setState(() {
            objectUI.material = objectUI.material == e.key ? '' : e.key;
          }),
          leading: blockIcon(e.key, 30),
          text: <String>[blockName(e.key), ?states[e.key]].join('  ·  '),
          active: objectUI.material == e.key,
          height: 34,
          tip: e.key,
          trailing: label('${e.value}', size: 11, muted: true),
        ),
      if (matches.length > 40)
        hint('Showing 40 of ${matches.length}'),
      if (objectUI.material.isNotEmpty) ...[
        label(objectUI.material, mono: true, wrap: true, size: 11),
        bar([
          tool('Inspect block', () => inspectBlock(objectUI.material)),
          tool(
            'Clear highlight',
            () => setState(() {
              objectUI.material = '';
            }),
          ),
        ]),
      ],
    ], gap: 2);
  }

  Widget objectThumb(Uint8List bytes, String alt, {double? width, required double height}) {
    final (Uint8List, Atlas) key = (bytes, widget.atlas);
    return _Drawn(key, objectUI._icons[key], () => objectUI.icon(bytes, widget.atlas),
        alt: alt, width: width, height: height);
  }

  Widget objectDesign(double w, double h) {
    final String? problem = readObject();
    if (problem != null) {
      return inset(stack(<Widget>[
        heading('Cannot preview ${nameOf(path).title}'),
        hint(problem),
        bar(<Widget>[action('Replace object', replaceObject)]),
      ]));
    }
    return splitView(
      w,
      h,
      objectScene(h, tools: doorTools(path)),
      stack(<Widget>[
        ...objectFacts(),
        bar(<Widget>[
          tool('Import objects', importObjects),
          tool('Replace object', replaceObject),
          if (models.first.materials.keys.any(isLeaf)) tool('Fix leaves', () => showLeaves(<String>[path])),
        ]),
        doorList(path, edits: true),
        objectPlacements(),
        rule(),
        materialCounts(models.first),
      ], gap: 7),
    );
  }

  void replaceObject() => run(() async {
    final file = path;
    final ObjectBuild? next = await pickObject();
    if (next == null || file != path) return;
    change(() => history!.edit(pack.write(file, next.object)));
    tellUnknown(next);
  });
}
