part of 'studio.dart';

/// What a structure looks like. Changes come in from the editors.
extension _StructurePicture on _Studio {
  _PlanKey get _planKey => (pack, path, seed, structureUI.layoutSeed, structureUI.decay, canSampleTools);

  /// Whether the open structure shows blocks that can move to a window of their own.
  bool get structureTextured =>
      structureUI.textured && index.layouts.contains(path) && (canSampleTools || structureUI.file == path && structureUI.replay != null);

  /// Whether [layout] can be shown. Without Iris only the objects that it names can.
  bool _plans(LayoutObjects objects, Json layout) => canSampleTools || objects.shown(layout).isNotEmpty;

  void planStructure() {
    final _StructureState ui = structureUI;
    final String resource = path;
    final Pack source = pack;
    final _PlanKey key = _planKey;
    ui.asked = key;
    final int value = ui.layoutSeed;
    final AssemblyTool request = AssemblyTool(seed, resource, value, decay: ui.decay);
    generateView<StructureReplay>(
      (Report report) async => canSampleTools
          ? StructureReplay.read(
              await renderTool(
                request,
                report,
                () => host.assemble(source, request.seed, resource, value, decay: request.decay, report: report),
              ),
            )
          : await _sketchStructure(key),
      (StructureReplay plan) {
        if (_planKey != key) return;
        ui.revision = key;
        ui.accept(plan);
      },
    );
  }

  /// The objects of the open layout without Iris, drawn one after another so the page stays at work.
  Future<StructureReplay> _sketchStructure(_PlanKey key) async {
    final (Pack source, String file, _, int layoutSeed, double? decay, _) = key;
    final LayoutObjects objects = structureUI.objects!;
    final Json layout = source.read(file)['layout'] as Json;
    final Model? Function(String object) draw = objects.drawer(layout, layoutSeed, decay: decay);
    for (final String object in objects.shown(layout)) {
      await nextTurn();
      if (!mounted || _planKey != key) throw const PreviewCancelled();
      draw(object);
    }
    try {
      return objects.sketch(layout, layoutSeed, decay: decay);
    } catch (error) {
      // Only what Iris says counts as an issue of the pack.
      return StructureReplay(const <StructureStep>[], 'Could not sketch this structure. ${problemText(error)}');
    }
  }

  Widget partLink(String file, {String? title, Widget? trailing}) {
    final bool exists = pack.files.containsKey(file);
    return rowItem(
      title ?? 'Open ${nameOf(file).full}',
      exists ? () => openResource(file) : null,
      text: '${exists ? '' : 'Missing  '}${nameOf(file).full}',
      leading: fileIcon(file),
      trailing: trailing,
    );
  }

  Widget tabRow(List<String> names, String active, void Function(String) choose) => bar(<Widget>[
    for (final String name in names)
      tool(
        name,
        () => setState(() => choose(name)),
        active: name == active,
        tab: true,
        padding: 7,
      ),
  ], gap: 2);

  Widget footprint(Pixels image, double h, void Function(double, double) select, {String name = 'Structure footprint'}) => LayoutBuilder(
    builder: (_, BoxConstraints bounds) {
      final double side = math.min(bounds.maxWidth, math.max(203, h));
      return TerrainFrame.still(image, side, name, (path, name), pick: select).widget();
    },
  );

  Widget saveFootprint(Pixels image) => tool(
    'Save structure image',
    () => run(() async {
      await host.save('${loadKey(path).split("/").last}-layout.png', image.png());
    }),
    icon: ArcaneIcon.download,
  );

  Widget structurePlacements(double h) =>
      inset(placementField(pack, structureUI.placement, loadKey(path), math.max(200, h - 211)));

  /// Plans the open layout again once [child] shows another one.
  Widget autoPlan(Json doc, Widget child) {
    final Object? layout = doc['layout'];
    if (layout is! Json || !_plans(structureUI.objects!, layout)) return child;
    final _PlanKey key = _planKey;
    return _AutoPlan(
      key,
      planStructure,
      child,
      ready: structureUI.revision == key && structureUI.replay != null,
      key: ValueKey<String>(path),
    );
  }

  Widget structureScene(double h, Json doc) {
    final _StructureState ui = structureUI;
    final LayoutObjects objects = ui.prepare(pack, path);
    final Object? layout = doc['layout'];
    if (layout is! Json) return inset(hint('No layout'));
    final _PlanKey key = _planKey;
    // The last plan stays in sight until the next one arrives.
    final bool fresh = ui.revision == key && ui.replay != null;
    final bool planning = !fresh && _plans(objects, layout) && (generating || ui.asked != key);
    if (!fresh && !planning) ui.accept(null);
    final StructureReplay? plan = ui.replay;
    final List<StructureStep> steps = plan?.steps ?? const <StructureStep>[];
    final int last = steps.length - 1;
    final StructureStep? active = steps.isEmpty ? null : steps[ui.step];
    final _ModelMonitor monitor = toolModel;
    final double room = math.max(218, h - 142 - (last > 0 ? 158 : active?.path == null ? 8 : 38) - refusedHeight(plan));
    final bool underground = plan != null && plan.floors.isNotEmpty;
    final int? level = underground ? ui.level : null;
    // From the south one would only see what a dungeon holds, not its walls.
    final bool sided = (plan?.tiered ?? false) && (!underground || layout['assembly'] != null), south = ui.south && sided;
    final Object pictureKey = (plan, ui.step, ui.textured, south, level, ui.refused);
    if (plan != null && active != null && ui.imageKey != pictureKey) {
      ui.image = ui.textured ? null : plan.draw(ui.step, level: south ? null : level, south: south, refused: ui.refused);
      ui.volume = ui.textured ? plan.model(ui.step, refused: ui.refused) : null;
      ui.imageKey = pictureKey;
    }
    if (ui.textured && plan != null && active != null) {
      final String target = path;
      final int step = ui.step, layoutSeed = ui.layoutSeed;
      final double? decay = ui.decay;
      final bool finalStep = step == last;
      monitor.bind(pack, seed, 'Assembled structure', ui.volume!, (Pack source, _) async {
        final Object? edited = source.read(target)['layout'];
        if (edited is! Json) throw const FormatException('No layout');
        final StructureReplay next = LayoutObjects(source).sketch(edited, layoutSeed, decay: decay);
        final int end = next.steps.length - 1;
        return next.model(finalStep ? end : math.min(step, end));
      }, kind: 'layout', sketch: !canSampleTools, initial: level == null ? ui.roof ?? plan.extent.max.y : plan.cut(level));
    }
    void seek(int n) => setState(() => ui.show(n.clamp(0, last)));

    final int min = plan?.extent.min.y ?? 0, max = plan?.extent.max.y ?? 0;
    return inset(
      stack(<Widget>[
        previewToolbar(<Widget>[
          if (canSampleTools) action('Assemble', generating ? null : planStructure, primary: true),
          Container(
            width: 195,
            padding: const EdgeInsets.only(left: 9),
            child: inspectorField(
              'Assembly seed',
              ui.layoutSeed,
              (dynamic value) => setState(() => ui.layoutSeed = value as int),
              width: 96,
            ),
          ),
          tool(
            'Next seed',
            () => setState(() => ui.layoutSeed++),
            icon: ArcaneIcon.plus,
          ),
          if (active != null && !ui.textured) saveFootprint(ui.image!),
        ]),
        if (viewError.isNotEmpty) problemLine(viewError, viewProblem),
        if (plan == null)
          if (planning)
            _RegionLoader(generating ? activity : 'Preparing preview', room)
          else if (!canSampleTools)
            ...layoutParts(objects, layout)
          else
            const SizedBox.shrink()
        else ...<Widget>[
          if (planning)
            hint(generating ? activity : 'Preparing preview')
          else
            label(canSampleTools ? 'Iris   ·   ${plan.outcome}' : plan.outcome, bold: true, wrap: true),
          layoutDecay(layout),
          if (active != null) ...<Widget>[
            bar(<Widget>[
              tabRow(
                <String>['Footprint', if (sided) 'Side', 'Textured model'],
                ui.textured ? 'Textured model' : south ? 'Side' : 'Footprint',
                (String name) => ui
                  ..textured = name == 'Textured model'
                  ..south = name == 'Side',
              ),
              if (underground && !south)
                tabRow(
                  <String>['Outside', for (int i = 1; i <= plan.floors.length; i++) 'Level $i'],
                  level == null ? 'Outside' : 'Level ${math.min(level, plan.floors.length - 1) + 1}',
                  (String name) => ui.level = name == 'Outside' ? null : int.parse(name.split(' ').last) - 1,
                ),
              if (!ui.textured)
                hint(south ? 'East →' : 'North ↑')
              else if (max > min && !underground)
                tool(
                  'Cutaway',
                  () => setState(
                    () => ui.roof = ui.roof == null ? (min + max) ~/ 2 : null,
                  ),
                  active: ui.roof != null,
                ),
            ]),
            if (!ui.textured)
              footprint(ui.image!, room, (double u, double v) {
                if (plan.pick(u, v, ui.step, south: south) case final int hit) seek(hit);
              }, name: south ? 'Structure from the south' : 'Structure footprint')
            else if (!modelWindows.containsKey(modelKey))
              monitor.preview(this, room),
            if (last > 0) ...<Widget>[
              Row(
                spacing: 6,
                children: <Widget>[
                  tool(
                    'Previous',
                    ui.step > 0 ? () => seek(ui.step - 1) : null,
                    icon: ArcaneIcon.chevronLeft,
                  ),
                  Expanded(
                    child: Slider(
                      label: 'Assembly timeline',
                      value: ui.step.toDouble(),
                      min: 0,
                      max: last.toDouble(),
                      onChanged: (double v) => seek(v.round()),
                    ),
                  ),
                  tool(
                    'Next',
                    ui.step < last ? () => seek(ui.step + 1) : null,
                    icon: ArcaneIcon.chevronRight,
                  ),
                  label('${ui.step + 1} / ${steps.length}', size: 12, mono: true),
                ],
              ),
              bar(<Widget>[
                tool('Start', () => seek(0)),
                tool('Final layout', () => seek(last)),
              ], gap: 3),
            ],
            if (active.path case final String file)
              partLink(
                file,
                title: 'Open step resource',
                trailing: ArcaneIcon.externalLink(size: IconSize.xs),
              ),
            if (last > 0) label(active.bounds.caption, mono: true, size: 12, wrap: true),
          ],
          ?refusedList(plan),
          if (!canSampleTools) ...layoutParts(objects, layout),
        ],
      ], gap: 6),
    );
  }

  Widget layoutDecay(Json layout) => decaySlider(
    recipeValue(layout['decay'], 0, fallback: ProceduralWear.decay),
    structureUI.decay,
    (double? next) => structureUI.decay = next,
  );

  /// The objects that [layout] names and what it builds itself. Iris shows them in their places.
  List<Widget> layoutParts(LayoutObjects objects, Json layout) {
    final _StructureState ui = structureUI;
    final List<String> keys = objects.keys(layout);
    final Widget? built = layoutPictures(layout);
    if (keys.isEmpty) return <Widget>[built ?? SizedBox(height: 218, child: Center(child: hint('Needs Iris')))];
    final double? decay = ui.decay;
    final int layoutSeed = ui.layoutSeed;
    Widget object(String key) {
      final String file = targetPath('objects', key) ?? 'objects/$key.iob';
      final bool exists = pack.files.containsKey(file);
      return _thumbnail(
        'Open ${nameOf(file).full}',
        nameOf(file).title,
        exists
            ? _Drawn(
                (key, path, pack, widget.atlas, layoutSeed, decay),
                null,
                () => objects.drawer(layout, layoutSeed, decay: decay)(key)?.render(widget.atlas, pixels: 144),
                alt: nameOf(file).full,
                height: 78,
                keep: true,
              )
            : SizedBox(height: 78, child: Center(child: hint('Missing'))),
        exists ? () => openResource(file) : null,
        tip: nameOf(file).full,
      );
    }

    return <Widget>[
      group('Objects'),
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
      if (built != null) ...<Widget>[group('Built by the layout'), built],
    ];
  }
}
