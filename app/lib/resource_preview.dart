part of 'studio.dart';

extension _PreviewPane on _Studio {
  /// The picture of the open file. The [small] one beside its settings leads to the one in Design.
  Widget resourcePreview(double height, {bool small = false}) =>
      part((
        pack, path, seed, height, small, previewDetached, grid, widget.atlas, widget.schemas,
      ), () => _ResourcePreview(
        this,
        pack,
        path,
        seed,
        height,
        small,
      ), key: ValueKey('preview/$path/$small'));
}

class _ResourcePreview extends StatefulWidget {
  final _Studio app;
  final Pack source;
  final String path;
  final int seed;
  final double height;
  final bool small;
  final bool detached;
  final String? previewRegion;
  const _ResourcePreview(
    this.app,
    this.source,
    this.path,
    this.seed,
    this.height,
    this.small, {
    this.detached = false,
    this.previewRegion,
    super.key,
  });
  @override
  State<_ResourcePreview> createState() =>
      path.startsWith('dimensions/') || path.startsWith('regions/') || path.startsWith('biomes/')
      ? _GeographyPreviewState()
      : _ResourcePreviewState();
}

class _ResourcePreviewState extends State<_ResourcePreview> {
  Timer? pending;
  ResourceImage? image;
  SketchJob<Object>? _job;
  String? problem;
  bool alternate = false;
  int turn = 0, fit = 0, variation = 0;
  _FieldArea? area;

  /// Whether the file is a cave without a room or a tunnel yet.
  bool emptyCave = false;

  /// Samples a noise that needs Iris.
  LiveNoise? noise;
  NoiseInputs? inputs;
  int generation = 0;
  Atlas? _drawn;
  PreviewInputs? reads;

  @override
  void initState() {
    super.initState();
    queue();
  }

  @override
  void didUpdateWidget(_ResourcePreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.source != widget.source && noise?.error != null) inputs = null;
    if (oldWidget.source != widget.source &&
            inputs?.matches(widget.source, widget.path) != true &&
            reads?.matches(widget.source) != true ||
        _drawn != widget.app.widget.atlas ||
        oldWidget.seed != widget.seed ||
        oldWidget.path != widget.path) {
      queue(delay: 180);
    }
  }

  @override
  void dispose() {
    pending?.cancel();
    _job?.cancel();
    noise?.dispose();
    super.dispose();
  }

  void queue({int delay = 0}) {
    pending?.cancel();
    _job?.cancel();
    final revision = ++generation;
    _drawn = widget.app.widget.atlas;
    bool active() => mounted && generation == revision;
    final path = widget.path;
    reads = null;
    if ((path.startsWith('generators/') || path.startsWith('expressions/')) &&
        widget.source.files.containsKey(path)) {
      if (inputs?.matches(widget.source, path) != true) {
        inputs = NoiseInputs(widget.app.inspector.index(widget.source), path);
      }
      if (!inputs!.needsIris) {
        noise?.dispose();
        noise = null;
      } else if (noise == null) {
        final NoiseWorker? worker = widget.app.host.createNoiseWorker();
        if (worker != null) noise = LiveNoise(worker, () => queue());
      }
      noise?.follow(widget.source, widget.seed + variation, NoiseRequest(
        path, size: widget.small ? 224 : 512,
        x: area?.x ?? 0, z: area?.z ?? 0, span: area?.span ?? 512,
      ), inputs: inputs);
    } else {
      inputs = null;
      noise?.dispose();
      noise = null;
    }
    pending = Timer(Duration(milliseconds: delay), () async {
      if (!active()) return;
      try {
        final app = widget.app;
        if (!widget.source.files.containsKey(widget.path)) {
          throw const FormatException(
            'Resource removed. Undo the deletion to restore this preview.',
          );
        }
        emptyCave = Schemas.forPath(path) == 'caves' && isEmptyCave(designOf(widget.source, path));
        if (emptyCave) {
          setState(() => image = problem = null);
          return;
        }
        if (noise?.pending == true) return;
        if (noise != null) app.heard('Preview $path', widget.source, noise!.error);
        if (noise?.error case final String error?) throw FormatException(error);
        final ResourceIndex index = app.inspector.index(widget.source);
        final SketchJob<ResourceImage> job = _job = ResourceRenderer(
          widget.source,
          app.widget.atlas,
          app.sketches,
          widget.seed + variation,
          turn: turn,
          alternate: alternate,
          small: widget.small,
          interactiveObjects: true,
          area: area,
          samples: noise?.grid,
          home: biomesUsing(index, path).map((String biome) => homeOf(index, biome)).firstOrNull,
        ).render(path);
        final ResourceImage result = await job.result;
        if (!active()) return;
        image = result;
        reads = inputs == null ? job.inputs : null;
        problem = null;
      } on SketchCancelled {
        return;
      } on SketchStopped catch (e) {
        problem = '$e';
      } on AssetsUnavailable catch (e) {
        problem = '$e';
      } on FormatException catch (e) {
        problem = e.message;
      } catch (_) {
        problem = 'Check the values and linked files for this resource.';
      }
      if (!active()) return;
      if (problem != null) {
        image = null;
        reads = null;
      }
      setState(() {});
    });
  }

  @override
  Widget build(BuildContext context) {
    final app = widget.app, current = image, small = widget.small;
    final detached = widget.detached;
    final height = math.max(1.0, widget.height - (detached ? 35 : 76));
    final paint = StudioColors(context.isDark);
    final String name = 'Preview of ${app.called(widget.path)}';
    return stack([
      Container(
        height: detached ? 34 : 38,
        color: paint.panel,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Row(
          children: [
            Expanded(
              child: label(
                detached
                    ? app.nameOf(widget.path).full
                    : current?.title ?? 'Preview',
                bold: true,
                size: 12,
              ),
            ),
            if (!small) ...[
              if (current?.alternate case final mode?)
                tool(mode, () {
                  alternate = !alternate;
                  queue();
                }),
              if (current != null && _varies(widget.path))
                tool('Next sample', () {
                  variation++;
                  queue();
                }, icon: ArcaneIcon.repeat),
              if (current?.table == null)
                tool(
                  'Fit preview',
                  () {
                    app.resourceCameras.remove(widget.path);
                    setState(() => fit++);
                    if (area != null) {
                      area = null;
                      queue();
                    }
                  },
                  icon: ArcaneIcon.maximize,
                  tip:
                      'Fit preview · Scroll to zoom · Left drag or arrows to pan${current?.object != null || current?.volume != null ? " · Right drag to rotate" : ""}',
                ),
              if (current != null && current.object == null && current.volume == null)
                tool(
                  'Download',
                  () => app.run(() => app.host.save('${loadKey(widget.path).split("/").last}-preview.png', current.image.png())),
                  icon: ArcaneIcon.download,
                ),
            ] else ...[
              tool(
                'Expand preview',
                () => app.setState(() => app.pane = 'Design'),
                icon: ArcaneIcon.maximize2,
              ),
            ],
            if (detached)
              tool(
                'Dock Preview',
                () => app.dock(widget.path),
                icon: ArcaneIcon.panelRight,
              ),
          ],
        ),
      ),
      if (detached) app.rule(),
      Container(
        height: height,
        margin: EdgeInsets.symmetric(horizontal: detached ? 0 : 10),
        decoration: BoxDecoration(color: paint.editor, borderRadius: Radius.xs),
        child: noise?.error != null && problem != null && !small
            ? Center(child: inset(app.problemLine(problem!, null, room: height - 16)))
            : emptyCave
            ? app.emptyCave(widget.path, height)
            : current == null
            ? _RegionLoader(
                problem ?? 'Rendering…',
                height,
                failed: problem != null,
              )
            : current.table != null && widget.path.startsWith('loot/')
            ? app.lootRules(widget.source, widget.path, current.table!, height, small: small)
            : current.table != null
            ? app.ruleTable(current.table!, height)
            : current.object != null || current.volume != null
            ? _TerrainView(
                area: current.volume,
                initial: current.cut,
                savedCamera: app.resourceCameras[widget.path],
                saveCamera: (camera) =>
                    app.resourceCameras[widget.path] = camera,
                key: ValueKey((widget.path, fit, alternate)),
                model: current.object,
                atlas: app.widget.atlas,
                height: height,
                caption: name,
                example: false,
                minimal: true,
                sketch: current.volume != null,
                save: app.saveAs('${loadKey(widget.path).split("/").last}-preview'),
              )
            : current.field != null
            ? LayoutBuilder(
                builder: (_, bounds) => _FieldView(
                  current.image,
                  name,
                  bounds.maxWidth,
                  height,
                  current.field!,
                  (next) {
                    area = next;
                    queue();
                  },
                  overscan: 1.3,
                  key: ValueKey(fit),
                ),
              )
            : TerrainFrame.still(
                current.image,
                height,
                name,
                (widget.path, fit),
                rotate: current.rotate
                    ? (d) {
                        turn = (turn + d) % 4;
                        queue();
                      }
                    : null,
              ).widget(),
      ),
      if (current != null && current.table == null && !detached)
        inset(
          Tooltip(
            message: current.caption,
            child: label(
              '${current.caption}${!small && _varies(widget.path) ? "   ·   Seed ${widget.seed + variation}" : ""}',
              muted: true,
              size: 12,
            ),
          ),
        ),
    ], gap: 0);
  }
}

bool _varies(String path) => isSampled(Schemas.forPath(path)) || const {
  'generators',
  'procedural',
  'structures',
  'caves',
  'snippet/generator',
  'snippet/generator-layer',
  'snippet/style',
  'snippet/decorator',
  'snippet/terrain-3d',
  'snippet/object-placer',
  'snippet/procedural-objects',
}.contains(Schemas.forPath(path));
