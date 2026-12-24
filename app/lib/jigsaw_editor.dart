part of 'studio.dart';

typedef _PlanKey = (Pack, String file, int seed, int layoutSeed, double? decay);

/// Plans a layout when it is shown and after every change, once nothing changes any more.
class _AutoPlan extends StatefulWidget {
  final _PlanKey wanted;
  final bool ready;
  final void Function() plan;
  final Widget child;
  const _AutoPlan(this.wanted, this.plan, this.child, {required this.ready, super.key});
  @override
  State<_AutoPlan> createState() => _AutoPlanState();
}

class _AutoPlanState extends State<_AutoPlan> {
  static const Duration _pause = Duration(milliseconds: 600);
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    if (!widget.ready) _timer = Timer(Duration.zero, _plan);
  }

  @override
  void didUpdateWidget(_AutoPlan old) {
    super.didUpdateWidget(old);
    if (old.wanted == widget.wanted) return;
    _timer?.cancel();
    if (!widget.ready) _timer = Timer(_pause, _plan);
  }

  void _plan() {
    if (mounted && !widget.ready) widget.plan();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class _JigsawState {
  int layoutSeed = 1337, step = 0, selected = 0, member = 0;
  int? roof;

  /// The level underground that is cut open, or null for a look from outside.
  int? level = 0;

  /// How decayed the preview of a layout is. Null leaves it to the structure.
  double? decay;
  late final placement = _PlacementState();
  String root = '',
      file = '',
      tab = 'Structure',
      details = 'Connector',
      query = '';
  bool model = false, move = false;

  /// Whether the blocks are shown instead of the footprint. Null shows them for a layout.
  bool? textured;
  JigGraph? graph;
  Object? imageKey;

  /// What [replay] shows and what Iris was asked for last.
  _PlanKey? revision, asked;
  Pixels? image;
  Model? volume;
  JigReplay? replay;
  final previews = <Uint8List, Pixels>{};
  final templates = <String, Pixels>{};
  JigGraph prepare(Pack source, String path) {
    if (graph?.pack != source) {
      graph = JigGraph(source);
      previews.removeWhere((k, _) => !source.files.containsValue(k));
      revision = null;
    }
    if (path != file) {
      file = path;
      member = selected = 0;
      move = false;
      query = '';
    }
    if (path.startsWith('structures/') && root != path) {
      root = path;
      tab = 'Structure';
      roof = null;
      level = 0;
      decay = null;
      replay = null;
      revision = null;
    }
    return graph!;
  }

  void accept(JigReplay? value) {
    replay = value;
    step = math.max(0, (value?.steps.length ?? 0) - 1);
    roof = null;
  }

  Pixels sample(Uint8List bytes, Atlas atlas) => previews.putIfAbsent(
    bytes,
    () => FixedObject.read(bytes).model.render(atlas, pixels: 144),
  );
}

extension _JigsawEditor on _Studio {
  void createKit() {
    var name = jigsawTemplates.first;
    var id = 'dungeon';
    bool place = true, typed = false;
    String error = '';
    final ui = jigUI;
    panel('Structure templates', (w, h) {
      final valid =
          id.split('/').every(identifier.hasMatch) &&
          !pack.files.containsKey('structures/$id.json');
      Pixels artFor(String key) => ui.templates.putIfAbsent(key, () {
        const prefix = 'example';
        final example = Pack(prefix, {}).insertKit(prefix, key);
        final assembly = JigGraph(example)
            .sketch(example.read('structures/$prefix.json'), 1337);
        return assembly
            .model(
              example,
              assembly.steps.length - 1,
              roof: key == jigsawTemplates.last ? null : 1,
            )
            .render(widget.atlas, pixels: 260);
      });
      return scroll(
        stack([
          for (final (i, kind) in jigsawTemplates.indexed)
            rowItem(
              kind,
              () => setState(() {
                name = kind;
                error = '';
                if (!typed) id = ['dungeon', 'tunnels', 'settlement'][i];
              }),
              height: 86,
              active: kind == name,
              leading: _Drawn(
                (kind, widget.atlas),
                ui.templates[kind],
                () => artFor(kind),
                width: 118,
                height: 79,
                alt: '$kind example',
              ),
            ),
          TextInput(
            label: 'Structure key',
            value: id,
            placeholder: 'ruins/keep',
            size: ComponentSize.sm,
            onChanged: (s) => setState(() {
              typed = true;
              id = s;
              error = '';
            }),
          ),
          if (!valid)
            hint(
              'Choose an unused key. Use lowercase letters, numbers, hyphens, underscores or / between folders.',
            ),
          _switch(
            label: name == jigsawTemplates.last
                ? 'Place on the surface'
                : 'Place below ground',
            value: place,
            onChanged: (v) => setState(() => place = v),
          ),
          if (error.isNotEmpty) hint(error),
          bar([
            action(
              'Create structure',
              valid
                  ? () {
                      try {
                        final result = pack.insertKit(
                          id,
                          name,
                          parent: place ? pack.dimension : null,
                        );
                        closePanel();
                        change(() => history!.edit(result));
                        jigOpen('structures/$id.json');
                        if (host.hasEngine) sampleJigsaw();
                      } on FormatException catch (e) {
                        setState(() => error = e.message);
                      }
                    }
                  : null,
              primary: true,
            ),
            action('Cancel', closePanel),
          ]),
        ]),
        h,
      );
    });
  }

  void jigOpen(String file) {
    if (!pack.files.containsKey(file)) return;
    final bool layout = index.layouts.contains(file), structure = file.startsWith('structures/');
    final bool part = file.startsWith('procedural/') || file.startsWith('objects/');
    final bool listed = tab == 'Tool' && toolFiles.contains(file);
    if (!listed || structure && view == 'Jigsaw connections') {
      if (part || layout && tab != 'Tool') return openResource(file, section: 'Design');
      openTool(layout
          ? 'Procedural'
          : structure
          ? 'Jigsaw replay'
          : 'Jigsaw connections');
    }
    selectToolFile(file);
    jigUI.prepare(pack, file);
  }

  _PlanKey get _planKey => (pack, path, seed, jigUI.layoutSeed, jigUI.decay);

  /// Whether the open structure shows blocks that can move to a window of their own.
  bool get jigTextured => jigUI.textured ?? canSampleTools && index.layouts.contains(path);

  /// Without Iris a layout has no plan, only the objects it names.
  JigReplay? jigSketch(JigGraph graph, Json doc) =>
      doc['layout'] is Json ? null : graph.sketch(doc, jigUI.layoutSeed);

  void sampleJigsaw() {
    final ui = jigUI, resource = path, source = pack;
    if (!resource.startsWith('structures/')) return;
    final graph = ui.prepare(source, resource);
    final _PlanKey key = _planKey;
    if (!canSampleTools) {
      setState(() {
        ui.revision = key;
        ui.accept(jigSketch(graph, pack.read(resource)));
      });
      return;
    }
    ui.asked = key;
    final int value = ui.layoutSeed;
    final AssemblyTool request = AssemblyTool(seed, resource, value, decay: ui.decay);
    generateView<JigReplay>(
      (report) async => JigReplay.read(
        await renderTool(
          request,
          report,
          () => host.assemble(source, request.seed, resource, value, decay: request.decay, report: report),
        ),
      ),
      (v) {
        if (_planKey != key) return;
        ui.revision = key;
        ui.accept(v);
      },
    );
  }

  Widget jigToolLink(
    String file, {
    String? text,
    String? title,
    Widget? leading,
    Widget? trailing,
    bool active = false,
  }) {
    final exists = pack.files.containsKey(file);
    return rowItem(
      title ?? 'Inspect $file',
      exists ? () => jigOpen(file) : null,
      text: text ?? '${exists ? "" : "Missing  "}${loadKey(file)}',
      tip: file,
      leading: leading ?? fileIcon(file),
      trailing: trailing,
      active: active,
    );
  }

  Widget jigTabs(
    List<String> names,
    String active,
    void Function(String) choose,
  ) => bar([
    for (final name in names)
      tool(
        name,
        () => setState(() => choose(name)),
        active: name == active,
        tab: true,
        padding: 7,
      ),
  ], gap: 2);

  Widget jigPicture(
    String name,
    Pixels image,
    double h, {
    void Function(double, double)? select,
  }) {
    return LayoutBuilder(
      builder: (_, bounds) {
        final side = math.min(bounds.maxWidth, math.max(203.0, h));
        return TerrainFrame.still(image, side, name, (
          path,
          name,
        ), pick: select).widget();
      },
    );
  }

  Widget jigSave(String file, Pixels? image) => tool(
    'Save structure image',
    () => run(() async {
      final name = '${loadKey(path).split("/").last}-$file.png';
      if (image == null) {
        await toolModel.save(this, name);
      } else {
        await host.save(name, image.png());
      }
    }),
    icon: ArcaneIcon.download,
  );

  Widget jigReplayView(double w, double h, Json doc) {
    final ui = jigUI, graph = ui.prepare(pack, path);
    final bool layout = doc['layout'] is Json;
    if (!layout) ui.decay = null;
    final _PlanKey key = _planKey;
    // The last plan stays in sight until the next one arrives.
    final bool fresh = ui.revision == key && ui.replay != null;
    final bool planning = layout && canSampleTools && !fresh && (generating || ui.asked != key);
    if (!fresh && !planning) {
      ui.revision = key;
      ui.accept(jigSketch(graph, doc));
    }
    final trace = ui.replay;
    final bool textured = ui.textured ?? layout;
    final bool shown = tab == 'Tool' && view == 'Procedural';
    final steps = trace?.steps ?? const <JigStep>[];
    final last = steps.length - 1;
    final active = steps.isEmpty ? null : steps[ui.step];
    final monitor = toolModel;
    final bool underground = trace != null && trace.floors.isNotEmpty;
    final int? level = underground ? ui.level : null;
    final pictureKey = (trace, ui.step, textured, level);
    String modelError = '';
    if (trace != null && active != null && ui.imageKey != pictureKey) {
      ui.image = null;
      ui.volume = null;
      try {
        if (textured) {
          ui.volume = trace.model(pack, ui.step);
        } else {
          ui.image = trace.draw(ui.step, level: level);
        }
        ui.imageKey = pictureKey;
      } on FormatException catch (e) {
        modelError = e.message;
      }
    }
    if (textured && ui.volume != null && trace != null && active != null) {
      final target = path, step = ui.step, layoutSeed = ui.layoutSeed;
      final finalStep = step == last;
      monitor.bind(pack, seed, 'Assembled structure', ui.volume!, (source, _) {
        final next = JigGraph(source).sketch(source.read(target), layoutSeed);
        final end = next.steps.length - 1;
        return next.model(source, finalStep ? end : math.min(step, end));
      }, initial: level == null ? ui.roof ?? trace.extent.max.y : trace.cut(level));
    }
    void seek(int? n) {
      if (n != null) setState(() => ui.step = n.clamp(0, last));
    }

    final focus = active?.socket;
    final min = trace?.extent.min.y ?? 0, max = trace?.extent.max.y ?? 0;
    final scene = inset(
      stack([
        previewToolbar([
          if (!layout || canSampleTools) ...[
            action(
              'Assemble',
              generating ? null : sampleJigsaw,
              primary: canSampleTools,
            ),
            SizedBox(
              width: 188,
              child: inspectorField(
                'Assembly seed',
                ui.layoutSeed,
                (value) => setState(() => ui.layoutSeed = value),
              ),
            ),
            tool(
              'Next seed',
              () => setState(() => ui.layoutSeed++),
              icon: ArcaneIcon.plus,
            ),
          ],
          if (tab == 'Tool') editInPack(),
          if (!shown) action('Structure templates', createKit),
          if (active != null && (ui.image != null || ui.volume != null))
            jigSave('layout', ui.image),
        ], available: !layout || canSampleTools || graph.layoutObjects(doc['layout'] as Json).isNotEmpty),
        if (viewError.isNotEmpty) hint(viewError),
        if (modelError.isNotEmpty) hint(modelError),
        if (planning && trace == null)
          _RegionLoader(generating ? activity : 'Preparing preview', math.max(218, h - 300))
        else if (layout && trace == null)
          ...layoutSketch(graph, doc['layout'] as Json),
        if (trace != null) ...[
          if (planning)
            hint(generating ? activity : 'Preparing preview')
          else if (trace.exact)
            label('Iris   ·   ${trace.outcome}', bold: true, wrap: true)
          else
            hint('Sketch   ·   ${trace.placed.length} ${trace.placed.length == 1 ? 'piece' : 'pieces'}'),
          if (layout) layoutDecay(doc['layout'] as Json),
          for (final warning in trace.diagnostics) hint(warning),
          if (trace.omitted > 0) hint('${counted(trace.omitted, 'step')} omitted.'),
          if (active != null) ...[
            bar([
              jigTabs(
                ['Footprint', 'Textured model'],
                textured ? 'Textured model' : 'Footprint',
                (t) => ui.textured = t == 'Textured model',
              ),
              if (underground)
                jigTabs(
                  <String>['Outside', for (int i = 1; i <= trace.floors.length; i++) 'Level $i'],
                  level == null ? 'Outside' : 'Level ${math.min(level, trace.floors.length - 1) + 1}',
                  (String name) => ui.level = name == 'Outside' ? null : int.parse(name.split(' ').last) - 1,
                ),
              if (textured) ...[
                if (max > min && !underground)
                  tool(
                    'Cutaway',
                    () => setState(
                      () => ui.roof = ui.roof == null ? (min + max) ~/ 2 : null,
                    ),
                    active: ui.roof != null,
                  ),
              ] else
                hint('North ↑'),
            ]),
            if (textured && ui.volume != null) ...[
              if (!modelWindows.containsKey(modelKey))
                monitor.preview(this, math.max(218, h - 300)),
            ] else if (ui.image != null)
              jigPicture(
                'Jigsaw footprint',
                ui.image!,
                h - 300,
                select: (x, z) => seek(trace.pick(x, z, ui.step)),
              ),
            Row(
              spacing: 6,
              children: [
                tool(
                  'Previous',
                  ui.step > 0 ? () => seek(ui.step - 1) : null,
                  icon: ArcaneIcon.chevronLeft,
                ),
                if (last > 0)
                  Expanded(
                    child: Slider(
                      label: 'Assembly timeline',
                      value: ui.step.toDouble(),
                      min: 0,
                      max: last.toDouble(),
                      onChanged: (v) => seek(v.round()),
                    ),
                  )
                else
                  const Spacer(),
                tool(
                  'Next',
                  ui.step < last ? () => seek(ui.step + 1) : null,
                  icon: ArcaneIcon.chevronRight,
                ),
                label('${ui.step + 1} / ${steps.length}', size: 12, mono: true),
              ],
            ),
            bar([
              tool('Start', () => seek(0)),
              if (!layout) ...[
                tool('Next piece', () => seek(trace.seek(ui.step, 'PLACE'))),
                tool(
                  'Next rejection',
                  trace.seek(ui.step, 'REJECT') != null
                      ? () => seek(trace.seek(ui.step, 'REJECT'))
                      : null,
                ),
              ],
              tool('Final layout', () => seek(last)),
            ], gap: 3),
            if (active.path != null)
              jigToolLink(
                active.path!,
                title: 'Open step resource',
                text: '${active.action}   ${active.key}',
                trailing: ArcaneIcon.externalLink(size: IconSize.xs),
              )
            else
              label(
                active.placement?.drawn == true ? active.action : '${active.action}   ${active.key}',
                bold: true,
                wrap: true,
              ),
            if (active.reason.isNotEmpty) label(active.reason, wrap: true),
            if (focus != null)
              hint(
                '${focus["direction"]} at ${readPoint(focus).coords}   ·   ${focus["target"] ?? ""}   ·   ${focus["pool"] ?? ""}',
              ),
            if (active.bounds != null)
              label(active.bounds!.caption, mono: true, size: 12, wrap: true),
          ],
        ],
      ], gap: 6),
    );
    final Widget body = splitView(
      w,
      h,
      ui.tab == 'Placement' && !shown
          ? inset(
              placementField(
                pack,
                ui.placement,
                loadKey(path),
                math.max(200, h - 211),
              ),
            )
          : scene,
      shown ? null : jigStructure(doc, graph),
      width: 352,
      keepScene: modelWindows.containsKey(modelKey),
    );
    return layout && canSampleTools
        ? _AutoPlan(key, sampleJigsaw, body, ready: fresh, key: ValueKey<String>(path))
        : body;
  }

  Widget layoutDecay(Json layout) => decaySlider(
    recipeValue(layout['decay'], 0, fallback: ProceduralWear.decay),
    jigUI.decay,
    (double? next) => jigUI.decay = next,
  );

  List<Widget> layoutSketch(JigGraph graph, Json layout) {
    final _JigsawState ui = jigUI;
    final List<String> keys = graph.layoutObjects(layout);
    if (keys.isEmpty) {
      return <Widget>[
        if (!canSampleTools)
          SizedBox(
            height: 218,
            child: Center(
              child: previewLink == null
                  ? action('Pair desktop preview', busy ? null : pairPreview, primary: true)
                  : previewConnection(),
            ),
          ),
      ];
    }
    final double? decay =
        ui.decay ?? (layout['decay'] == null ? null : recipeValue(layout['decay'], 0, fallback: ProceduralWear.decay));
    final int layoutSeed = ui.layoutSeed;
    Widget object(String key) {
      final String? file = targetPath('objects', key);
      final bool exists = file != null && pack.files.containsKey(file);
      return _thumbnail(
        'Open $key',
        key.split('/').last,
        exists
            ? _Drawn(
                (key, pack, widget.atlas, layoutSeed, decay),
                null,
                () => graph.layoutModel(key, layoutSeed, decay: decay).render(widget.atlas, pixels: 144),
                alt: key,
                height: 78,
                keep: true,
              )
            : SizedBox(height: 78, child: Center(child: hint('Missing'))),
        exists ? () => jigOpen(file) : null,
        tip: key,
      );
    }

    return <Widget>[
      label('Sketch · ${keys.length} ${keys.length == 1 ? 'object' : 'objects'}', size: 12, bold: true),
      layoutDecay(layout),
      LayoutBuilder(
        builder: (_, BoxConstraints bounds) {
          final int across = math.max(2, bounds.maxWidth ~/ 120);
          return stack(<Widget>[
            for (int row = 0; row < keys.length; row += across)
              Row(
                spacing: 3,
                children: <Widget>[
                  for (int i = row; i < row + across; i++)
                    i < keys.length ? object(keys[i]) : const Expanded(child: SizedBox.shrink()),
                ],
              ),
          ], gap: 3);
        },
      ),
    ];
  }

  Widget jigStructure(Json doc, JigGraph graph) {
    final ui = jigUI,
        root = _Fields(this, doc),
        start = '${doc['startPool'] ?? IrisStructure.startPool}';
    final bool layout = doc['layout'] is Json;
    final themes = doc['themeSets'];
    final files = start.isEmpty ? <String>[] : graph.closure(start);
    final members = files
        .where((f) => f.contains(ui.query.trim().toLowerCase()))
        .toList();
    return stack([
      jigTabs(
        ['Structure', if (!layout) 'Graph', 'Placement', if (!layout) 'Themes'],
        ui.tab,
        (s) => ui.tab = s,
      ),
      if (ui.tab == 'Structure') structureSource(doc),
      if (ui.tab == 'Structure' && layout) ...[
        layoutSettings(doc),
        group('Structure'),
        root.number('maxSizeChunks', IrisStructure.maxSizeChunks, title: 'Radius in chunks'),
        bar([
          action('Block replacements', () => jigProperty(root, 'edit')),
          action('Loot', () => jigProperty(root, 'loot')),
        ]),
      ] else if (ui.tab == 'Structure') ...[
        root.reference('startPool', 'jigsaw-pools', optional: false),
        if (start.isNotEmpty)
          jigToolLink(
            'jigsaw-pools/$start.json',
            title: 'Edit start pool',
            text: 'Edit pool   $start',
            trailing: ArcaneIcon.chevronRight(size: IconSize.xs),
          ),
        group('Assembly limits'),
        root.number('maxDepth', IrisStructure.maxDepth, title: 'Maximum depth'),
        root.number(
          'maxSizeChunks',
          IrisStructure.maxSizeChunks,
          title: 'Radius in chunks',
        ),
        root.options('mode', IrisStructure.mode),
        root.options(
          'branchFailurePolicy',
          IrisStructure.branchFailurePolicy,
          title: 'Failed branch',
        ),
        root.toggle('requireCaps', IrisStructure.requireCaps),
        root.options('compatibility', IrisStructure.compatibility),
        root.options('placeMode', IrisStructure.placeMode),
        if (root.get('compatibility') == 'VANILLA_PORTABLE')
          hint(
            'Vanilla requires terminating branches, depth at most 20, radius at most 8 and portable pieces.',
          ),
        group('Workcell'),
        for (final (String axis, int empty, int most) in const [
          ('x', IrisPosition.x, PlanarJigsawWorkcellResolver.MAX_WIDTH),
          ('y', IrisPosition.y, PlanarJigsawWorkcellResolver.MAX_HEIGHT),
          ('z', IrisPosition.z, PlanarJigsawWorkcellResolver.MAX_DEPTH),
        ])
          root
              .whole('cellSize', IrisStructure.cellSize, prefix: 'Cell')
              .number(
                axis,
                doc['cellSize'] == null ? IrisStructure.cellSize[axis] : empty,
                min: 1,
                max: most,
                title: axis.toUpperCase(),
              ),
        if (root.get('mode') == 'PLANAR_JIGSAW')
          action('Planar workcells', () => jigProperty(root, 'planarWorkcells'))
        else
          root.text('spatialWorkcellDisplayName', title: 'Workcell label'),
        bar([
          action('Block replacements', () => jigProperty(root, 'edit')),
          action('Loot', () => jigProperty(root, 'loot')),
        ]),
      ] else if (ui.tab == 'Graph') ...[
        hint('${counted(files.length, 'resource')} reachable from $start'),
        searchBox(
          'Filter graph',
          ui.query,
          (text) => setState(() => ui.query = text),
        ),
        for (final type in ['jigsaw-pools', 'jigsaw-pieces']) ...[
          Row(
            children: [
              Expanded(
                child: group(type == 'jigsaw-pools' ? 'Pools' : 'Pieces'),
              ),
              tool(
                'New ${resourceName(type)}',
                () => newResource(type: type),
                icon: ArcaneIcon.plus,
              ),
            ],
          ),
          for (final file in members.where((f) => f.startsWith('$type/')))
            jigToolLink(file),
        ],
      ] else if (ui.tab == 'Themes') ...[
        if (themes is List)
          for (final (i, v) in themes.indexed)
            if (v is Json) ...[
              Row(
                children: [
                  Expanded(
                    child: root
                        .child('themeSets')
                        .child(i, prefix: 'Theme ${i + 1}')
                        .text('key', inline: true, title: 'Theme ${i + 1}'),
                  ),
                  tool(
                    'Remove theme ${i + 1}',
                    () => root.removeAt('themeSets', i),
                    icon: ArcaneIcon.x,
                  ),
                ],
              ),
              root
                  .child('themeSets')
                  .child(i, prefix: 'Theme ${i + 1}')
                  .number('weight', IrisJigsawThemeSet.weight),
            ],
        bar([
          action('Add theme', () {
            final taken = jigItems(themes).map((t) => t['key']).toSet();
            var i = 1;
            while (taken.contains('theme-$i')) {
              i++;
            }
            root.append('themeSets', {'key': 'theme-$i', 'weight': 1});
          }),
        ]),
      ] else
        jigPlacement(),
    ], gap: 6);
  }

  void jigProperty(_Fields f, String field) {
    if (f.get(field) == null) {
      f.set(
        field,
        widget.schemas.initial(f.schema(field), reference: index.firstKey),
      );
    }
    f.open(field);
  }

  Widget jigPlacement() {
    final key = loadKey(path);
    final placements = <({String from, int i})>{
      for (final link in index.usedBy[path] ?? const <Link>[])
        if (link.trail.length > 2 &&
            link.trail.first == 'structures' &&
            link.trail[1] is int)
          (from: link.from, i: link.trail[1] as int),
    };
    void place() => selectAsset(
      'Place $key',
      [
        for (final type in ['dimensions', 'regions', 'biomes'])
          ...?index.byType[type],
      ],
      '',
      (file) {
        try {
          final next = pack.placeKit(key, file);
          change(() => history!.edit(next));
        } on FormatException catch (e) {
          setState(() => message = e.message);
        }
      },
    );
    Widget placement(String file, int n) {
      final owner = _Fields(this, pack.read(file), file: file);
      final item = owner.child('structures').child(n, prefix: '$file ${n + 1}');
      final kind = item.get(
            'distribution',
            IrisStructurePlacement.distribution,
          ),
          anchor = '${item.get('anchor', IrisStructurePlacement.anchor)}';
      return stack([
        rule(),
        rowItem(
          'Edit placement in $file',
          () => item.open(),
          text: file,
          trailing: ArcaneIcon.pencil(size: IconSize.xs),
        ),
        item.text('placementId', title: 'Placement ID'),
        item.options('distribution', IrisStructurePlacement.distribution),
        if (kind == 'RANDOM_SPREAD') ...[
          item.number(
            'spacing',
            IrisStructurePlacement.spacing,
            title: 'Spacing in chunks',
          ),
          item.number(
            'separation',
            IrisStructurePlacement.separation,
            title: 'Separation',
          ),
          if (numberOr(item.get('spacing'), IrisStructurePlacement.spacing) <=
              numberOr(
                item.get('separation'),
                IrisStructurePlacement.separation,
              ))
            hint('Spacing must exceed separation.'),
        ],
        if (kind == 'DENSITY')
          item.number('density', IrisStructurePlacement.density),
        if (kind == 'CONCENTRIC_RINGS') ...[
          item.number('ringCount', IrisStructurePlacement.ringCount),
          item.number('ringDistance', IrisStructurePlacement.ringDistance),
          item.number('ringSpread', IrisStructurePlacement.ringSpread),
        ],
        item.number('salt', IrisStructurePlacement.salt),
        item.options('anchor', IrisStructurePlacement.anchor),
        if (anchor == 'LEGACY')
          item.toggle('underground', IrisStructurePlacement.underground),
        item.number('minHeight', IrisStructurePlacement.minHeight),
        item.number('maxHeight', IrisStructurePlacement.maxHeight),
        if (anchor.startsWith('CAVE_')) ...[
          item.references('caveBiomes', 'biomes'),
          item.number(
            'caveAnchorAttempts',
            IrisStructurePlacement.caveAnchorAttempts,
            title: 'Search attempts',
          ),
          item.number(
            'caveAnchorScanStep',
            IrisStructurePlacement.caveAnchorScanStep,
            title: 'Vertical step',
          ),
          item.number(
            'caveMinimumClearance',
            IrisStructurePlacement.caveMinimumClearance,
            title: 'Cave clearance',
          ),
        ],
        item
            .child('terrain', prefix: item.name('terrain'))
            .options('mode', IrisStructureTerrain.mode, title: 'Terrain'),
        item.toggle(
          'underwater',
          IrisStructurePlacement.underwater,
          'Allow submerged starts',
        ),
        item.toggle(
          'allowWater',
          IrisStructurePlacement.allowWater,
          'Allow river crossings',
        ),
        bar([
          action('Remove from ${loadKey(file)}', () {
            final list = item.get('structures');
            if (list is List &&
                list.length == 1 &&
                item.get('nativeStructures', []).isEmpty == true) {
              owner.removeAt('structures', n);
            } else if (list is List) {
              item.set('structures', [...list]..remove(key));
            }
          }),
        ]),
      ], gap: 5);
    }

    return stack([
      bar([action('Add placement', place, primary: true)]),
      for (final entry in placements) placement(entry.from, entry.i),
    ]);
  }

  Widget jigBack() {
    final ui = jigUI;
    final owners = <String>{
      for (final link in index.usedBy[path] ?? const <Link>[])
        if (link.from.startsWith('jigsaw-') ||
            link.from.startsWith('structures/'))
          link.from,
    };
    return bar([
      if (pack.files.containsKey(ui.root) && !index.layouts.contains(ui.root))
        action('Replay ${loadKey(ui.root)}', () => jigOpen(ui.root)),
      ?usedBy(owners),
      action('Structure templates', createKit),
    ], gap: 4);
  }

  /// Leads from a part to the structures and pools that take it.
  Widget? usedBy(Iterable<String> owners) => owners.isEmpty
      ? null
      : action(
          'Used by (${owners.length})',
          () => selectAsset('Used by ${loadKey(path)}', owners, '', jigOpen),
        );

  Widget? jigThumb(JigPiece? piece, {double size = 56}) {
    final Uint8List? bytes = pack.files['objects/${piece?.object}.iob'];
    if (piece == null || bytes == null) return null;
    return _Drawn(
      (bytes, widget.atlas),
      jigUI.previews[bytes],
      () => jigUI.sample(bytes, widget.atlas),
      width: size,
      height: size,
      alt: '${piece.object} model',
    );
  }

  Widget jigPoolView(double w, double h, Json doc) {
    final ui = jigUI, graph = ui.prepare(pack, path), root = _Fields(this, doc);
    final raw = doc['pieces'];
    final entries = raw is List ? raw : const [];
    ui.member = ui.member.clamp(0, math.max(0, entries.length - 1));
    final member = root
        .child('pieces')
        .child(ui.member, prefix: 'Member ${ui.member + 1}');
    final value = member.object;
    final current = graph.piece('${member.get("piece", "")}');
    final fallback = '${doc['fallback'] ?? IrisJigsawPool.fallback}';
    final scene = inset(
      stack([
        jigBack(),
        Row(
          children: [
            Expanded(child: heading('Pool entries')),
            tool('Add piece', () {
              ui.member = entries.length;
              root.addReference(
                'pieces',
                'jigsaw-pieces',
                unique: false,
                title: 'Add piece',
                wrap: (s) => {'piece': s, 'weight': 1, 'chance': 1},
              );
            }),
            tool('Empty end', () {
              ui.member = entries.length;
              root.append('pieces', {'empty': true, 'weight': 1, 'chance': 1});
            }),
          ],
        ),
        if (entries.isNotEmpty)
          ListView.builder(
            key: ValueKey('members-$path'),
            height: math.min(entries.length * 65.0, math.max(220.0, h - 190)),
            itemCount: entries.length,
            itemExtent: 65,
            itemBuilder: (_, i) {
              final data = entries[i];
              if (data is! Json) {
                return rowItem(
                  'Edit entry ${i + 1}',
                  () => root.open('pieces'),
                );
              }
              final name = '${data["piece"] ?? ""}',
                  empty = data['empty'] == true,
                  part = graph.piece(name);
              return rowItem(
                'Select member ${i + 1}',
                () => setState(() => ui.member = i),
                active: ui.member == i,
                height: 64,
                leading: jigThumb(part),
                text: empty
                    ? 'End branch'
                    : name.isEmpty
                    ? 'Missing piece'
                    : name,
                trailing: label(
                  '×${data['weight'] ?? IrisJigsawPieceEntry.weight}   ${jigPercent(data['chance'])}',
                  muted: true,
                  size: 12,
                ),
              );
            },
          ),
        if (jigThumb(current, size: 174) case final Widget model?)
          Center(child: model),
      ]),
    );
    final inspector = stack([
      group('Fallback'),
      root.reference('fallback', 'jigsaw-pools'),
      root.toggle('mandatoryFallback', IrisJigsawPool.mandatoryFallback),
      if (fallback == loadKey(path))
        hint('A pool cannot fall back to itself.')
      else if (fallback.isNotEmpty)
        jigToolLink(
          'jigsaw-pools/$fallback.json',
          title: 'Inspect fallback',
          text: 'Inspect $fallback',
        )
      else if (doc['mandatoryFallback'] == true)
        hint('Choose a fallback pool with a terminal piece.'),
      if (value is Json) ...[
        rule(),
        group('Member ${ui.member + 1}'),
        if (member.get('empty') == true)
          hint('Empty end')
        else ...[
          member.reference('piece', 'jigsaw-pieces', optional: false),
          if (current != null)
            jigToolLink(
              'jigsaw-pieces/${current.key}.json',
              title: 'Edit member piece',
              text: 'Edit ${current.key}',
              trailing: ArcaneIcon.chevronRight(size: IconSize.xs),
            ),
        ],
        member.number('weight', IrisJigsawPieceEntry.weight),
        member.number('chance', IrisJigsawPieceEntry.chance),
        bar([
          action('Duplicate member', () {
            ui.member = entries.length;
            root.append('pieces', value);
          }),
          action('Remove member', () => root.removeAt('pieces', ui.member)),
        ]),
      ],
    ], gap: 6);
    return splitView(w, h, scene, inspector);
  }

  String jigPercent(dynamic value) {
    final num share = numberOr(value, IrisJigsawPieceEntry.chance) * 100;
    return '${share.toStringAsFixed(share % 1 == 0 ? 0 : 1)}%';
  }

  Widget jigPieceView(double w, double h, Json doc) {
    final ui = jigUI, graph = ui.prepare(pack, path), root = _Fields(this, doc);
    final part = graph.piece(loadKey(path))!;
    final sockets = part.sockets;
    ui.selected = ui.selected.clamp(0, math.max(0, sockets.length - 1));
    final selected = sockets.isEmpty ? null : sockets[ui.selected];
    final size = part.size;
    final file = 'objects/${part.object}.iob';
    final monitor = toolModel;
    final key = (pack, path, ui.model, ui.model ? null : ui.selected);
    String error = '';
    if (ui.imageKey != key) {
      ui.image = null;
      ui.volume = null;
      if (size != origin && pack.files.containsKey(file)) {
        try {
          final model = objectUI.fixed(pack.files[file]!).model;
          if (ui.model) {
            ui.volume = model;
          } else {
            ui.image = part.outline(model, selected?.index ?? -1);
          }
          ui.imageKey = key;
        } on FormatException catch (e) {
          error = e.message;
        }
      }
    }
    if (ui.model && ui.volume != null) {
      final target = path;
      monitor.bind(pack, seed, '3D piece', ui.volume!, (source, _) {
        final piece = JigGraph(source).piece(loadKey(target));
        final bytes = source.files['objects/${piece?.object}.iob'];
        if (bytes == null) {
          throw const FormatException('Select a fixed object for this piece.');
        }
        return FixedObject.read(bytes).model;
      });
    }
    void select(int n) => setState(() {
      ui.selected = n;
      ui.details = 'Connector';
      ui.move = false;
    });
    void add() {
      final used = sockets.map((c) => c.face).toSet();
      final face =
          [
            for (int i = 0; i < 6; i++)
              if (!used.contains(i)) i,
          ].firstOrNull ??
          0;
      final pool = selected?.pool ?? index.firstKey('jigsaw-pools') ?? '';
      select(sockets.length);
      root.append(
        'connectors',
        jigsawSocket(size.x, size.y, size.z, face, pool),
      );
    }

    void point(double u, double v) {
      if (ui.move && selected != null) {
        final (x, z) = part.projection.point(u, v);
        final next = (x: x, y: selected.position.y, z: z);
        if (!size.contains(next)) return;
        root
            .child('connectors')
            .child(selected.index)
            .set('position', next.json);
        setState(() => ui.move = false);
      } else {
        final hit = part.hit(u, v);
        if (hit != null) select(sockets.indexWhere((c) => c.index == hit));
      }
    }

    final scene = inset(
      stack([
        jigBack(),
        bar([
          jigTabs(
            ['Connections', '3D piece'],
            ui.model ? '3D piece' : 'Connections',
            (s) {
              ui.model = s == '3D piece';
              ui.move = false;
            },
          ),
          if (!ui.model && selected != null)
            tool(
              'Move on grid',
              () => setState(() => ui.move = !ui.move),
              active: ui.move,
            ),
          if (ui.image != null || ui.volume != null) jigSave('piece', ui.image),
        ]),
        if (error.isNotEmpty) hint(error),
        if (ui.image != null || ui.volume != null) ...[
          if (ui.model) ...[
            if (!modelWindows.containsKey(modelKey))
              monitor.preview(this, math.max(190, h * .54)),
          ] else
            jigPicture('Piece connections', ui.image!, h * .54, select: point),
          hint(
            ui.move
                ? 'Click a cell to move the connector.'
                : ui.model
                ? '${part.object}   ·   ${size.x} × ${size.y} × ${size.z}'
                : 'North ↑',
          ),
        ] else
          hint('Select a fixed object for this piece in Piece.'),
        Row(
          children: [
            Expanded(child: heading('Connectors')),
            tool(
              'Add connector',
              size == origin ? null : add,
              icon: ArcaneIcon.plus,
            ),
          ],
        ),
        for (final (i, c) in sockets.indexed)
          rowItem(
            'Connector ${i + 1}',
            () => select(i),
            active: selected == c,
            text: c.label,
            trailing: Container(
              constraints: BoxConstraints(maxWidth: math.min(170.0, w * .22)),
              child: label(c.issue(size) ?? c.pool, size: 12, muted: true),
            ),
          ),
      ], gap: 5),
    );

    final panel = stack([
      jigTabs(
        ['Connector', 'Matches', 'Piece', 'Rules'],
        ui.details,
        (s) => ui.details = s,
      ),
      if (ui.details == 'Piece') ...[
        root.text('displayName'),
        choiceRow(
          'piece object',
          part.object,
          Choices(
            () => [
              for (final f in index.byType['objects'] ?? const <String>[])
                Choice(loadKey(f), '', f),
            ],
            known: (key) => pack.files.containsKey('objects/$key.iob'),
          ),
          (value) => root.set('object', value),
          title: 'Fixed object',
          placeholder: 'Choose',
        ),
        bar([
          if (pack.files.containsKey(file))
            action('Inspect model', () {
              openTool('Objects');
              selectToolFile(file);
            }),
          action(
            'Import .iob',
            () => newResource(
              type: 'objects',
              recipes: false,
              linked: (next, key) {
                final file = root.file;
                final result = next.write(
                  file,
                  next.read(file)..['object'] = key,
                );
                change(() => history!.edit(result));
              },
            ),
          ),
        ]),
        root.toggle('rotatable', IrisJigsawPiece.rotatable),
        root.toggle('collidable', IrisJigsawPiece.collidable),
        hint('${size.x} × ${size.y} × ${size.z} blocks'),
      ] else if (ui.details == 'Rules') ...[
        root.child('rules').toggle('terminal', IrisJigsawPieceRules.terminal),
        root
            .child('rules')
            .number('minimumDepth', IrisJigsawPieceRules.minimumDepth),
        root
            .child('rules')
            .number('maximumDepth', IrisJigsawPieceRules.maximumDepth),
        root
            .child('rules')
            .number(
              'minimumPlacements',
              IrisJigsawPieceRules.minimumPlacements,
            ),
        root
            .child('rules')
            .number(
              'maximumPlacements',
              IrisJigsawPieceRules.maximumPlacements,
            ),
        group('Allowed themes'),
        if (doc['themes'] is List)
          for (final (i, theme) in (doc['themes'] as List).indexed)
            rowItem(
              'Remove theme $theme',
              () => root.removeAt('themes', i),
              text: '$theme',
              trailing: ArcaneIcon.x(size: IconSize.xs),
            ),
        bar([
          action(
            'Choose theme',
            () => pickChoice(
              'Theme',
              '',
              choicesOf('jigsaw-pieces', <dynamic>['themes', 0]),
              (s) {
                if (doc['themes'] is! List || !doc['themes'].contains(s)) {
                  root.append('themes', s);
                }
              },
            ),
          ),
        ]),
      ] else if (selected == null) ...[
        hint('Choose a fixed object and add a connector to inspect matches.'),
        action('Piece settings', () => setState(() => ui.details = 'Piece')),
      ] else if (ui.details == 'Matches') ...[
        jigMatches(graph, part, selected),
      ] else
        jigConnector(root, part, selected),
    ], gap: 6);
    return splitView(
      w,
      h,
      scene,
      panel,
      width: 364,
      id: 'piece-$path-${ui.details}-${ui.selected}',
      keepScene: modelWindows.containsKey(modelKey),
    );
  }

  Widget jigConnector(_Fields root, JigPiece piece, JigSocket socket) {
    final ui = jigUI;
    final size = piece.size, loc = socket.position;
    final f = root
        .child('connectors')
        .child(socket.index, prefix: 'Connector ${socket.index + 1}');
    final p = f.child('position');
    final issue = socket.issue(size);
    return stack([
      if (issue != null) hint(issue),
      f.reference('pool', 'jigsaw-pools', optional: false),
      bar([
        action('Check matches', () => setState(() => ui.details = 'Matches')),
        if (pack.files.containsKey('jigsaw-pools/${socket.pool}.json'))
          action(
            'Edit pool',
            () => jigOpen('jigsaw-pools/${socket.pool}.json'),
          ),
      ]),
      f.options('direction', IrisJigsawConnector.direction),
      f.options('top', IrisJigsawConnector.top),
      f.options('joint', IrisJigsawConnector.joint),
      if (size != origin) ...[
        Row(
          spacing: 4,
          children: [
            for (final (key, n, dim) in [
              ('x', loc.x, size.x),
              ('y', loc.y, size.y),
              ('z', loc.z, size.z),
            ])
              Expanded(
                child: p.number(
                  key,
                  n,
                  min: 0,
                  max: dim - 1,
                  title: key.toUpperCase(),
                  width: 13,
                ),
              ),
          ],
        ),
        bar([
          action(
            'Snap to face',
            socket.face < 0
                ? null
                : () => f.update((d) {
                    d['position'] = facePosition(
                      size.x,
                      size.y,
                      size.z,
                      socket.face,
                    );
                    d['top'] = directions[socket.face < 4 ? 4 : 0];
                  }),
          ),
          action(
            'Remove connector',
            () => root.removeAt('connectors', socket.index),
          ),
        ]),
      ],
      f.text('name', inline: true, title: 'Name'),
      f.options(
        'targetName',
        IrisJigsawConnector.targetName,
        title: 'Target',
        optional: true,
      ),
      f.options(
        'channel',
        IrisJigsawConnector.channel,
        title: 'Channel',
        optional: true,
      ),
      if (socket.target.trim() != socket.target ||
          socket.channel.trim() != socket.channel)
        hint('Leading and trailing spaces affect matching.'),
      group('Final block'),
      f.block('finalState', IrisJigsawConnector.finalState),
      f.number('selectionPriority', IrisJigsawConnector.selectionPriority),
      f.number('placementPriority', IrisJigsawConnector.placementPriority),
    ], gap: 6);
  }

  Widget jigMatches(JigGraph graph, JigPiece owner, JigSocket socket) {
    final fits = graph.candidates(owner, socket).toList();
    return stack([
      group(counted(fits.where((m) => m.issue == null).length, 'physical match', 'physical matches')),
      hint('Target “${socket.target}”   ·   Channel “${socket.channel}”'),
      for (final (i, match) in fits.indexed) ...[
        if (i == 0 || fits[i - 1].pool != match.pool)
          jigToolLink(
            'jigsaw-pools/${match.pool}.json',
            title: 'Inspect pool ${match.pool}',
            text: '${i == 0 ? "Pool" : "Fallback"}   ${match.pool}',
          ),
        if (match.entry.isNotEmpty)
          rowItem(
            'Candidate ${i + 1}',
            match.piece == null
                ? null
                : () {
                    jigOpen('jigsaw-pieces/${match.piece!.key}.json');
                    jigUI.details = 'Connector';
                    jigUI.selected = match.piece!.sockets
                        .indexWhere((s) => s.index == match.socket)
                        .clamp(0, math.max(0, match.piece!.sockets.length - 1));
                  },
            text: match.piece?.key ?? '${match.entry["piece"] ?? "Empty"}',
            leading: jigThumb(match.piece),
            height: 60,
            trailing: label(
              '×${match.entry['weight'] ?? IrisJigsawPieceEntry.weight}  ${jigPercent(match.entry['chance'])}',
              size: 11,
              muted: true,
            ),
          ),
        label(
          match.description,
          color: match.issue == null ? paint.link : paint.muted,
          wrap: true,
          size: 12,
        ),
      ],
    ], gap: 5);
  }
}
