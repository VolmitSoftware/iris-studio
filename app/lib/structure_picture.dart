part of 'studio.dart';

/// What a structure, a pool or a piece looks like. Changes come in from the editors.
extension _StructurePicture on _Studio {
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

  /// Opens a structure or a part of one on the side that shows the link.
  void jigOpen(String file) {
    if (!pack.files.containsKey(file)) return;
    follow(file);
    jigUI.prepare(pack, file);
  }

  Widget jigLink(String file, {String? title, String before = '', Widget? trailing}) {
    final bool exists = pack.files.containsKey(file);
    return rowItem(
      title ?? 'Open ${nameOf(file).full}',
      exists ? () => jigOpen(file) : null,
      text: '${exists ? '' : 'Missing  '}$before${nameOf(file).full}',
      leading: fileIcon(file),
      trailing: trailing,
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

  Widget jigSave(String file, Pixels image) => tool(
    'Save structure image',
    () => run(() async {
      await host.save('${loadKey(path).split("/").last}-$file.png', image.png());
    }),
    icon: ArcaneIcon.download,
  );

  /// A structure as Iris assembles it, or how often it appears.
  Widget structurePicture(double w, double h) {
    final Json doc = pack.read(path);
    final _JigsawState ui = jigUI;
    ui.prepare(pack, path);
    final bool placed = ui.tab == 'Placement';
    return autoPlan(
      doc,
      scroll(
        stack(<Widget>[
          inset(
            jigTabs(
              const <String>['Structure', 'Placement'],
              placed ? 'Placement' : 'Structure',
              (String name) => ui.tab = name,
            ),
            x: 10,
            y: 4,
          ),
          placed ? structurePlacements(h - 40) : structureScene(h - 40, doc),
        ], gap: 0),
        h,
        id: 'structure-$path',
      ),
    );
  }

  Widget structurePlacements(double h) =>
      inset(placementField(pack, jigUI.placement, loadKey(path), math.max(200, h - 211)));

  /// Has Iris plan the open layout again once [child] shows another one.
  Widget autoPlan(Json doc, Widget child) {
    if (doc['layout'] is! Json || !canSampleTools) return child;
    final _PlanKey key = _planKey;
    return _AutoPlan(
      key,
      sampleJigsaw,
      child,
      ready: jigUI.revision == key && jigUI.replay != null,
      key: ValueKey<String>(path),
    );
  }

  Widget structureScene(double h, Json doc, {List<Widget> tools = const <Widget>[]}) {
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
    final steps = trace?.steps ?? const <JigStep>[];
    final last = steps.length - 1;
    final active = steps.isEmpty ? null : steps[ui.step];
    final monitor = toolModel;
    // A plan that is placed at once has nothing to step through.
    final bool stepped = last > 0 || active != null && !active.placed;
    final double room = math.max(218, h - (layout ? 142 : 108) - (stepped ? 158 : active?.path == null ? 8 : 38));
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
      monitor.bind(pack, seed, 'Assembled structure', ui.volume!, (source, _) async {
        final next = JigGraph(source).sketch(source.read(target), layoutSeed);
        final end = next.steps.length - 1;
        return next.model(source, finalStep ? end : math.min(step, end));
      }, kind: 'layout', sketch: !trace.exact, initial: level == null ? ui.roof ?? trace.extent.max.y : trace.cut(level));
    }
    void seek(int? n) {
      if (n != null) setState(() => ui.step = n.clamp(0, last));
    }

    final focus = active?.socket;
    final min = trace?.extent.min.y ?? 0, max = trace?.extent.max.y ?? 0;
    return inset(
      stack([
        previewToolbar([
          if (!layout || canSampleTools) ...[
            action(
              'Assemble',
              generating ? null : sampleJigsaw,
              primary: canSampleTools,
            ),
            Container(
              width: 195,
              padding: const EdgeInsets.only(left: 9),
              child: inspectorField(
                'Assembly seed',
                ui.layoutSeed,
                (value) => setState(() => ui.layoutSeed = value),
                width: 96,
              ),
            ),
            tool(
              'Next seed',
              () => setState(() => ui.layoutSeed++),
              icon: ArcaneIcon.plus,
            ),
          ],
          ...tools,
          if (active != null)
            if (ui.image case final Pixels image) jigSave('layout', image),
        ]),
        if (viewError.isNotEmpty) hint(viewError),
        if (modelError.isNotEmpty) hint(modelError),
        if (planning && trace == null)
          _RegionLoader(generating ? activity : 'Preparing preview', room)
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
                monitor.preview(this, room),
            ] else if (ui.image != null)
              jigPicture(
                'Jigsaw footprint',
                ui.image!,
                room,
                select: (x, z) => seek(trace.pick(x, z, ui.step)),
              ),
            if (last > 0) ...[
              Row(
                spacing: 6,
                children: [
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
                      onChanged: (v) => seek(v.round()),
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
            ],
            if (active.path != null)
              jigLink(
                active.path!,
                title: 'Open step resource',
                before: stepped ? '${active.action}   ' : '',
                trailing: ArcaneIcon.externalLink(size: IconSize.xs),
              )
            else if (stepped)
              label(
                active.placement?.drawn == true ? active.action : '${active.action}   ${active.key}',
                bold: true,
                wrap: true,
              ),
            if (stepped && active.reason.isNotEmpty)
              label(
                doc['startPool'] is String
                    ? active.reason.replaceFirst(
                        '${doc['startPool']}',
                        nameOf('jigsaw-pools/${doc['startPool']}.json').title,
                      )
                    : active.reason,
                wrap: true,
              ),
            if (focus != null)
              hint(
                <String>[
                  '${focus["direction"]} at ${readPoint(focus).coords}',
                  if (focus['target'] case final String target) target,
                  if (focus['pool'] case final String pool) nameOf('jigsaw-pools/$pool.json').title,
                ].join('   ·   '),
              ),
            if (stepped && active.bounds != null)
              label(active.bounds!.caption, mono: true, size: 12, wrap: true),
          ],
        ],
      ], gap: 6),
    );
  }

  Widget layoutDecay(Json layout) => decaySlider(
    recipeValue(layout['decay'], 0, fallback: ProceduralWear.decay),
    jigUI.decay,
    (double? next) => jigUI.decay = next,
  );

  List<Widget> layoutSketch(JigGraph graph, Json layout) {
    final _JigsawState ui = jigUI;
    final List<String> keys = graph.layoutObjects(layout);
    final Widget? built = layoutPictures(layout);
    if (keys.isEmpty) {
      return <Widget>[
        ?built,
        if (built == null && !canSampleTools) SizedBox(height: 218, child: Center(child: hint('Needs Iris'))),
      ];
    }
    final double? decay =
        ui.decay ?? (layout['decay'] == null ? null : recipeValue(layout['decay'], 0, fallback: ProceduralWear.decay));
    final int layoutSeed = ui.layoutSeed;
    Widget object(String key) {
      final String? file = targetPath('objects', key);
      final bool exists = file != null && pack.files.containsKey(file);
      return _thumbnail(
        'Open ${nameOf(file ?? 'objects/$key.iob').full}',
        nameOf(file ?? 'objects/$key.iob').title,
        exists
            ? _Drawn(
                (key, pack, widget.atlas, layoutSeed, decay),
                null,
                () => graph.layoutModel(key, layoutSeed, decay: decay).render(widget.atlas, pixels: 144),
                alt: nameOf(file).full,
                height: 78,
                keep: true,
              )
            : SizedBox(height: 78, child: Center(child: hint('Missing'))),
        exists ? () => jigOpen(file) : null,
        tip: nameOf(file ?? 'objects/$key.iob').full,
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
      ?built,
    ];
  }

  Widget jigBack({List<Widget> tools = const <Widget>[]}) {
    final ui = jigUI;
    final owners = <String>{
      for (final link in index.usedBy[path] ?? const <Link>[])
        if (link.from.startsWith('jigsaw-') ||
            link.from.startsWith('structures/'))
          link.from,
    };
    return bar([
      if (pack.files.containsKey(ui.root) && !index.layouts.contains(ui.root))
        action('Replay ${nameOf(ui.root).title}', () => jigOpen(ui.root)),
      ?usedBy(owners),
      ...tools,
    ], gap: 4);
  }

  /// Leads from a part to the structures and pools that take it.
  Widget? usedBy(Iterable<String> owners) => owners.isEmpty
      ? null
      : action(
          'Used by (${owners.length})',
          () => selectAsset('Used by ${nameOf(path).title}', owners, '', jigOpen),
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
      alt: '${nameOf('objects/${piece.object}.iob').full} model',
    );
  }

  Widget poolPicture(double w, double h) {
    final Json doc = pack.read(path);
    final String fallback = '${doc['fallback'] ?? IrisJigsawPool.fallback}';
    return scroll(
      stack(<Widget>[
        poolScene(h, doc),
        if (fallback.isNotEmpty)
          inset(stack(<Widget>[
            group('Fallback'),
            jigLink('jigsaw-pools/$fallback.json', title: 'Inspect fallback'),
          ], gap: 4)),
      ], gap: 0),
      h,
      id: 'pool-$path',
    );
  }

  /// The pieces a pool chooses from, with a model of the chosen one.
  Widget poolScene(
    double h,
    Json doc, {
    List<Widget> tools = const <Widget>[],
    List<Widget> add = const <Widget>[],
    void Function()? repair,
  }) {
    final _JigsawState ui = jigUI;
    final JigGraph graph = ui.prepare(pack, path);
    final List<dynamic> entries = poolEntries(doc);
    ui.member = ui.member.clamp(0, math.max(0, entries.length - 1));
    final Object? chosen = entries.isEmpty ? null : entries[ui.member];
    final JigPiece? current = chosen is Json ? graph.piece('${chosen['piece'] ?? ''}') : null;
    return inset(
      stack([
        jigBack(tools: tools),
        Row(
          children: [
            Expanded(child: heading('Pool entries')),
            ...add,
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
                  repair,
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
                    : nameOf('jigsaw-pieces/$name.json').title,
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
        if (current != null)
          jigLink('jigsaw-pieces/${current.key}.json', trailing: ArcaneIcon.chevronRight(size: IconSize.xs)),
      ]),
    );
  }

  List<dynamic> poolEntries(Json doc) => doc['pieces'] is List ? doc['pieces'] as List<dynamic> : const <dynamic>[];

  String jigPercent(dynamic value) {
    final num share = numberOr(value, IrisJigsawPieceEntry.chance) * 100;
    return '${share.toStringAsFixed(share % 1 == 0 ? 0 : 1)}%';
  }

  Widget piecePicture(double w, double h) {
    final JigGraph graph = jigUI.prepare(pack, path);
    final JigPiece part = graph.piece(loadKey(path))!;
    final JigSocket? selected = shownSocket(part);
    return splitView(
      w,
      h,
      pieceScene(w, h, part),
      selected == null ? null : jigMatches(graph, part, selected),
      width: 364,
      id: 'piece-$path-${jigUI.selected}',
    );
  }

  JigSocket? shownSocket(JigPiece part) {
    if (part.sockets.isEmpty) return null;
    return part.sockets[jigUI.selected = jigUI.selected.clamp(0, part.sockets.length - 1)];
  }

  void selectSocket(int n) => setState(() {
    jigUI
      ..selected = n
      ..details = 'Connector'
      ..move = false;
  });

  /// The connectors of a piece on its floor plan, or its blocks. A press that [place] takes
  /// selects nothing.
  Widget pieceScene(
    double w,
    double h,
    JigPiece part, {
    List<Widget> tools = const <Widget>[],
    List<Widget> planTools = const <Widget>[],
    Widget? add,
    bool Function(double u, double v)? place,
  }) {
    final _JigsawState ui = jigUI;
    final List<JigSocket> sockets = part.sockets;
    final JigSocket? selected = shownSocket(part);
    final GridPoint size = part.size;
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
      monitor.bind(pack, seed, '3D piece', ui.volume!, (source, _) async {
        final piece = JigGraph(source).piece(loadKey(target));
        final bytes = source.files['objects/${piece?.object}.iob'];
        if (bytes == null) {
          throw const FormatException('Select a fixed object for this piece.');
        }
        return FixedObject.read(bytes).model;
      }, kind: 'piece', sketch: false);
    }
    void point(double u, double v) {
      if (place?.call(u, v) ?? false) return;
      final int? hit = part.hit(u, v);
      if (hit != null) selectSocket(sockets.indexWhere((JigSocket socket) => socket.index == hit));
    }

    return inset(
      stack([
        jigBack(tools: tools),
        bar([
          jigTabs(
            ['Connections', '3D piece'],
            ui.model ? '3D piece' : 'Connections',
            (s) {
              ui.model = s == '3D piece';
              ui.move = false;
            },
          ),
          if (!ui.model && selected != null) ...planTools,
          if (pack.files.containsKey(file)) action('Open model', () => jigOpen(file)),
          if (ui.image case final Pixels image) jigSave('piece', image),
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
                ? '${nameOf(file).title}   ·   ${size.x} × ${size.y} × ${size.z}'
                : 'North ↑',
          ),
        ] else
          hint('No object'),
        Row(
          children: [
            Expanded(child: heading('Connectors')),
            ?add,
          ],
        ),
        for (final (i, c) in sockets.indexed)
          rowItem(
            'Connector ${i + 1}',
            () => selectSocket(i),
            active: selected == c,
            text: c.label,
            trailing: Container(
              constraints: BoxConstraints(maxWidth: math.min(170.0, w * .22)),
              child: label(
                c.issue(size) ?? nameOf('jigsaw-pools/${c.pool}.json').title,
                size: 12,
                muted: true,
              ),
            ),
          ),
      ], gap: 5),
    );
  }

  Widget jigMatches(JigGraph graph, JigPiece owner, JigSocket socket) {
    final fits = graph.candidates(owner, socket).toList();
    return stack([
      group(counted(fits.where((m) => m.issue == null).length, 'physical match', 'physical matches')),
      hint(['Target “${socket.target}”', if (socket.channel.isNotEmpty) 'Channel “${socket.channel}”'].join('   ·   ')),
      for (final (i, match) in fits.indexed) ...[
        if (i == 0 || fits[i - 1].pool != match.pool)
          jigLink('jigsaw-pools/${match.pool}.json', before: i == 0 ? 'Pool   ' : 'Fallback   '),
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
            text: switch (match.piece?.key ?? match.entry['piece']) {
              final String key => nameOf('jigsaw-pieces/$key.json').title,
              _ => 'Empty',
            },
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
