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
  final Raster Function() draw;
  final String alt;
  final double? width;
  final double height;

  /// Shows the old picture until the new one is drawn.
  final bool keep;
  const _Drawn(this.subject, this.ready, this.draw,
      {required this.alt, required this.height, this.width, this.keep = false});
  @override
  State<_Drawn> createState() => _DrawnState();
}

class _DrawnState extends State<_Drawn> {
  Raster? _image;
  bool _unreadable = false;

  void _take() {
    _unreadable = false;
    _image = widget.ready ?? (widget.keep ? _image : null);
    if (widget.ready == null) _Drawings.add(this);
  }

  void _draw() => setState(() {
    try {
      _image = widget.draw();
    } on Exception {
      _image = null;
      _unreadable = true;
    }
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
          child: _unreadable ? const Center(child: Text('Unreadable')) : null,
        )
      : picture(
          _image!,
          alt: widget.alt,
          width: widget.width,
          height: widget.height,
          fillWidth: widget.width == null,
        );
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
  String comparison = '', material = '', materialQuery = '';
  int page = 0;
  void clear() {
    comparison = material = materialQuery = '';
    page = 0;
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
      {int variant = 0, String? highlight}) {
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
        save: (bytes) => run(() => host.save(
            '${loadKey(file).split("/").last}-$variant.png', bytes)),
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
      () => host.models(request.snapshot(pack), request.key, report: report),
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
    selectAsset('Place $key in a biome or region', choices, '', (owner) {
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
        for (final link in links.take(8))
          rowItem(
            link.from,
            () => openResource(
              link.from,
              trail: link.trail
                  .take(math.max(0, link.trail.length - 1))
                  .toList(),
            ),
            leading: fileIcon(link.from),
            tip: link.trail.join(' / '),
          ),
        if (links.length > 8)
          tool(
            'All references',
            () => openResource(path, section: 'References'),
          ),
      ],
    ], gap: 3);
  }

  Widget materialCounts(Model model) {
    final blocks = model.materials.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final q = objectUI.materialQuery.toLowerCase();
    final matches = blocks.where((e) => e.key.toLowerCase().contains(q));
    return stack([
      group('${blocks.length} block states'),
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
          text: normalizeBlock(e.key),
          active: objectUI.material == e.key,
          height: 34,
          tip: e.key,
          trailing: label('${e.value}', size: 11, muted: true),
        ),
      if (matches.length > 40)
        hint('Showing 40 of ${matches.length}. Filter by block or state.'),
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

  Widget fixedStrip(double w) {
    final list = toolFiles
        .where(
          (p) =>
              p.endsWith('.iob') &&
              p.toLowerCase().contains(query.toLowerCase()),
        )
        .toList();
    if (list.length <= 1) return const SizedBox.shrink();
    final perPage = (w / 126).floor().clamp(2, 6);
    final pages = (list.length / perPage).ceil();
    final current = objectUI.page.clamp(0, pages - 1);
    return stack([
      bar([
        heading('Models'),
        tool(
          'Previous models',
          current == 0
              ? null
              : () => setState(() => objectUI.page = current - 1),
          icon: ArcaneIcon.chevronLeft,
        ),
        hint('${current + 1} / $pages'),
        tool(
          'Next models',
          current + 1 >= pages
              ? null
              : () => setState(() => objectUI.page = current + 1),
          icon: ArcaneIcon.chevronRight,
        ),
      ]),
      bar([
        for (final file in list.skip(current * perPage).take(perPage))
          SizedBox(
            width: 110,
            child: _Press(
              'View $file',
              () => selectToolFile(file),
              tip: file,
              height: 111,
              active: file == path,
              fill: true,
              child: stack([
                objectThumb(pack.files[file]!, file, height: 80),
                label(loadKey(file).split('/').last, size: 11),
              ], gap: 2),
            ),
          ),
      ]),
    ], gap: 5);
  }

  Widget objectThumb(Uint8List bytes, String alt, {double? width, required double height}) {
    final (Uint8List, Atlas) key = (bytes, widget.atlas);
    return _Drawn(key, objectUI._icons[key], () => objectUI.icon(bytes, widget.atlas),
        alt: alt, width: width, height: height);
  }

  Widget fixedView(double w, double h) {
    try {
      showFixedModel(path);
    } on FormatException catch (error) {
      return inset(
        stack([
          heading('Cannot preview $path'),
          hint(error.message),
          bar([action('Replace object', replaceObject)]),
        ]),
      );
    }
    final fixed = objectUI.fixed(pack.files[path]!);
    final model = models.first;
    final scene = inset(
      stack([
        previewToolbar([
          if (canSampleTools)
            action(
              'Render model',
              generating ? null : generateModels,
              primary: true,
            ),
        ]),
        objectViewport(model, math.max(174, h - (tab == 'Tool' ? 226 : 66)),
            'Object preview', path, highlight: objectUI.material.isEmpty ? null : objectUI.material),
        if (viewError.isNotEmpty) hint(viewError),
        if (tab == 'Tool') fixedStrip(w > 650 ? w - 336 : w - 28),
      ], gap: 6),
    );
    final info = stack([
      heading(loadKey(path)),
      label(
        '${fixed.width} × ${fixed.height} × ${fixed.depth} blocks',
        muted: true,
      ),
      hint(
        '${model.voxels.length} visible blocks · ${fixed.tiles} tile records',
      ),
      bar([
        tool('Import .iob', () => newResource(type: 'objects')),
        tool('Replace object', replaceObject),
        tool(
          'Save file',
          () => run(() async {
            await host.save(path.split('/').last, pack.files[path]!);
          }),
        ),
      ]),
      objectPlacements(),
      rule(),
      materialCounts(model),
    ], gap: 7);
    return splitView(w, h, scene, info);
  }

  void replaceObject() => run(() async {
    final file = path;
    final next = await host.pick('iob');
    if (next == null || file != path) return;
    objectUI.fixed(next);
    change(() => history!.edit(pack.write(file, next)));
  });
}
