part of 'studio.dart';

class _RecipeLayout {
  double x = 0, y = 0, zoom = 1;
  bool fit = true, overview = false;
  String structure = '';
  (double, double)? size;
  final Map<String, Spot> places = {};
  void reset() {
    fit = true;
    overview = false;
    size = null;
    structure = '';
    places.clear();
  }

  void frame(ObjectGraph graph, double width, double height, String selected) {
    fitTo('${graph.links}${graph.byName}', graph.places, width, height, selected);
  }

  void fitTo(String next, Map<String, Spot> initial, double width, double height, String selected) {
    if (next != structure) {
      final showAll = overview;
      reset();
      overview = showAll;
      structure = next;
      places.addAll(initial);
    }
    if (!fit || size == (width, height) && !overview) return;
    size = (width, height);
    final double left = places.values.map((p) => p.x).reduce(math.min), top = places.values.map((p) => p.y).reduce(math.min);
    final double right = places.values.map((p) => p.x).reduce(math.max) + ObjectGraph.width;
    final double bottom = places.values.map((p) => p.y).reduce(math.max) + ObjectGraph.height;
    zoom = math.min((width - 36) / (right - left), (height - 36) / (bottom - top)).clamp(overview ? .12 : .84, 1.2);
    x = (width - (left + right) * zoom) / 2;
    y = (height - (top + bottom) * zoom) / 2;
    if (places[selected] case final Spot place when !overview) {
      double position(double origin, double start, double end, double room, double focus) {
        if ((end - start) * zoom <= room - 36) return origin;
        return (room / 2 - focus * zoom).clamp(room - 18 - end * zoom, 18 - start * zoom);
      }

      x = position(x, left, right, width, place.x + ObjectGraph.width / 2);
      y = position(y, top, bottom, height, place.y + ObjectGraph.height / 2);
    }
  }

  Spot world(double u, double v) => (x: (u - x) / zoom, y: (v - y) / zoom);
  void scale(double u, double v, double factor) {
    final Spot target = world(u, v);
    fit = false;
    zoom = (zoom * factor).clamp(.12, 2);
    x = u - target.x * zoom;
    y = v - target.y * zoom;
  }
}

class _RecipeCanvas extends StatefulWidget {
  final _Studio app;
  final ObjectGraph graph;
  final double width, height;
  const _RecipeCanvas(this.app, this.graph, this.width, this.height);
  @override
  State<_RecipeCanvas> createState() => _RecipeCanvasState();
}

class _RecipeCanvasState extends State<_RecipeCanvas> {
  _RecipeLayout get sheet => widget.app.designer.layout;
  ObjectGraph get graph => widget.graph;
  String? drag, wire, hot;
  Spot grip = (x: 0, y: 0), tip = (x: 0, y: 0);
  Spot out(String key) => (x: sheet.places[key]!.x + ObjectGraph.width, y: sheet.places[key]!.y + ObjectGraph.height / 2);
  // Leave space for a value, a noise pattern and the incoming model on one modifier.
  static const double valueIn = -18, noiseIn = 0, modelIn = 18;
  Spot into(String key, String from) {
    final Spot at = sheet.places[key]!;
    final double offset = switch (graph.nodes[from]?.kind) {
      ObjectNodeKind.param => valueIn,
      ObjectNodeKind.noise => noiseIn,
      _ => graph.nodes[key]?.kind == ObjectNodeKind.warp ? modelIn : 0,
    };
    return (x: at.x, y: at.y + ObjectGraph.height / 2 + offset);
  }

  String? hit(Spot point) {
    final double reach = (10 / sheet.zoom).clamp(8, 20);
    for (final key in sheet.places.keys.toList().reversed) {
      final Spot p = sheet.places[key]!;
      if (point.x >= p.x - reach && point.x <= p.x + ObjectGraph.width + reach && point.y >= p.y && point.y <= p.y + ObjectGraph.height) {
        return key;
      }
    }
    return null;
  }

  void pan(double dx, double dy) => setState(() {
    sheet
      ..fit = false
      ..x += dx
      ..y += dy;
  });
  void start(double x, double y) {
    final Spot at = sheet.world(x, y);
    final String? key = hit(at);
    setState(() {
      tip = at;
      if (key == null) {
        grip = (x: x, y: y);
        return;
      }
      if (graph.nodes[key]!.kind != ObjectNodeKind.assembly &&
          graph.nodes[key]!.kind != ObjectNodeKind.material &&
          (graph.links.containsKey(key) || graph.nodes[key]!.kind == ObjectNodeKind.param) &&
          (at.x - out(key).x).abs() * sheet.zoom < 14 &&
          (at.y - out(key).y).abs() * sheet.zoom < 14) {
        wire = key;
        return;
      }
      drag = key;
      grip = (x: at.x - sheet.places[key]!.x, y: at.y - sheet.places[key]!.y);
    });
    if (key != null) widget.app._chooseObjectNode(graph.nodes[key]!);
  }

  void move(double x, double y) {
    final Spot at = sheet.world(x, y);
    if (drag == null && wire == null) {
      pan(x - grip.x, y - grip.y);
      grip = (x: x, y: y);
      return;
    }
    setState(() {
      tip = at;
      hot = hit(at);
      if (drag case final String key) {
        sheet.fit = false;
        sheet.places[key] = (x: at.x - grip.x, y: at.y - grip.y);
      }
    });
  }

  void end(bool cancelled) {
    final String? from = wire, to = hit(tip);
    setState(() {
      wire = drag = hot = null;
    });
    if (cancelled || from == null || to == null || from == to || graph.links[from] == to) {
      return;
    }
    final _Studio app = widget.app;
    if (graph.refusal(from, to) case final String why) {
      app.setState(() => app.message = why);
      return;
    }
    if (graph.nodes[from]!.kind == ObjectNodeKind.param) {
      app._linkValue(graph, from, to);
      return;
    }
    app.recipeEdit((recipe) {
      final String next = ObjectGraph(recipe).connect(from, to);
      if (graph.nodes[from]!.kind == ObjectNodeKind.part) {
        app.designer
          ..node = next
          ..stage = '';
      } else {
        app.designer.stage = next;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final _Studio app = widget.app;
    final StudioColors colors = StudioColors(context.isDark);
    final String selected = app.designer.stage.isEmpty ? app.designer.node : app.designer.stage;
    sheet.frame(graph, widget.width, widget.height, selected);
    final boxes = <Box>[
      for (final place in sheet.places.values)
        (left: place.x, top: place.y, right: place.x + ObjectGraph.width, bottom: place.y + ObjectGraph.height),
    ];
    final List<SheetLine> lines = [];
    for (final entry in graph.links.entries) {
      final bool marked = selected == entry.key || selected == entry.value;
      final Spot start = out(entry.key), finish = wire == entry.key ? tip : into(entry.value, entry.key);
      lines.add((
        points: route(start, finish, drag == null && wire == null ? boxes : const <Box>[]),
        color: marked ? colors.link : colors.muted,
        width: marked ? 2.5 : 1.5,
      ));
    }
    for (final (from, to) in graph.values) {
      final bool marked = selected == from || selected == to;
      if (!marked && graph.values.length > 20) continue;
      lines.add((
        points: route(out(from), into(to, from), drag == null && wire == null ? boxes : const <Box>[]),
        color: marked ? colors.link : colors.muted,
        width: marked ? 2.5 : 1.25,
      ));
    }
    if (wire != null && graph.nodes[wire]?.kind == ObjectNodeKind.param) {
      lines.add((points: route(out(wire!), tip, const <Box>[]), color: colors.link, width: 2.5));
    }
    Widget node(ObjectNode n) {
      final bool chosen = selected == n.key;
      final Pixels? field = n.kind == ObjectNodeKind.noise
          ? app.designer.fields.swatch(graph.warps[n.index], app.designer.previewSeed ?? graph.recipe.seed)
          : n.kind == ObjectNodeKind.rule && graph.ruleAt(n)['field'] != null
          ? app.designer.fields.swatch({'noise': graph.ruleAt(n)['field']}, app.designer.previewSeed ?? graph.recipe.seed)
          : null;
      final bool target = hot == n.key && wire != null && graph.refusal(wire!, n.key) == null;
      final IconData icon = switch (n.kind) {
        ObjectNodeKind.param => ArcaneIcon.slidersHorizontal,
        ObjectNodeKind.part => partIcon(graph.recipe.byKey(n.key).kind),
        ObjectNodeKind.assembly => ArcaneIcon.boxes,
        ObjectNodeKind.material => ArcaneIcon.palette,
        ObjectNodeKind.rule => ArcaneIcon.slidersHorizontal,
        ObjectNodeKind.warp => ArcaneIcon.shuffle,
        ObjectNodeKind.noise => ArcaneIcon.waves,
        ObjectNodeKind.result => ArcaneIcon.box,
      };
      Widget dot(double x, double offset) => Positioned(
        left: x - 5,
        top: ObjectGraph.height / 2 + offset - 5,
        width: 10,
        height: 10,
        child: Container(
          decoration: BoxDecoration(color: chosen || target ? colors.link : colors.muted, borderRadius: Radius.md),
        ),
      );
      return Stack(
        clipOverflow: false,
        children: [
          Container(
            width: ObjectGraph.width,
            height: ObjectGraph.height,
            decoration: BoxDecoration(
              color: chosen ? colors.selected : colors.panel,
              border: Border.all(color: chosen || target ? colors.link : colors.border),
              borderRadius: Radius.sm,
            ),
            child: _Press(
              'Select ${n.title} ${n.key}',
              () => app._chooseObjectNode(n),
              fill: true,
              flat: true,
              height: ObjectGraph.height - 2,
              padding: 0,
              child: inset(
                stack([
                  Row(
                    spacing: 4,
                    children: [
                      if (field == null) icon(size: IconSize.sm) else picture(field, alt: '', live: true, width: 22, height: 22),
                      Expanded(child: label(n.title, bold: true, size: 14)),
                    ],
                  ),
                  label(n.subtitle, size: 12, muted: true),
                ], gap: 4),
                x: 10,
                y: 8,
              ),
            ),
          ),
          if (n.kind == ObjectNodeKind.warp) ...[
            if (graph.nodes.containsKey('noise${n.index}')) dot(0, noiseIn),
            dot(0, modelIn),
          ] else if (n.kind != ObjectNodeKind.noise && n.kind != ObjectNodeKind.param)
            dot(0, 0),
          if (graph.values.any((link) => link.$2 == n.key) ||
              wire != null && graph.nodes[wire]?.kind == ObjectNodeKind.param && graph.refusal(wire!, n.key) == null)
            dot(0, valueIn),
          if (n.kind != ObjectNodeKind.result) dot(ObjectGraph.width, 0),
        ],
      );
    }

    return SizedBox(
      width: widget.width,
      height: widget.height,
      child: Stack(
        clipOverflow: true,
        children: [
          Container(width: widget.width, height: widget.height, color: colors.inset),
          Positioned(
            left: 0,
            top: 0,
            width: widget.width,
            height: widget.height,
            child: PlatformSlot(
              noiseSheetSlot,
              NoiseSheet(
                sheet.x,
                sheet.y,
                sheet.zoom,
                lines,
                Stack(
                  clipOverflow: false,
                  children: [
                    for (final entry in sheet.places.entries)
                      Positioned(
                        key: ValueKey(entry.key),
                        left: entry.value.x,
                        top: entry.value.y,
                        width: ObjectGraph.width,
                        height: ObjectGraph.height,
                        child: node(graph.nodes[entry.key]!),
                      ),
                  ],
                ),
              ),
              fallback: const SizedBox.shrink(),
            ),
          ),
          Positioned(
            left: 0,
            top: 0,
            width: widget.width,
            height: widget.height,
            child: Surface(
              null,
              widget.width,
              widget.height,
              'Object graph',
              cursor: wire != null
                  ? SurfaceCursor.crosshair
                  : drag != null
                  ? SurfaceCursor.grabbing
                  : hot != null
                  ? SurfaceCursor.pointer
                  : SurfaceCursor.grab,
              pick: (x, y) {
                if (hit(sheet.world(x, y)) case final String key) {
                  app._chooseObjectNode(graph.nodes[key]!);
                }
              },
              hover: (x, y) {
                final at = hit(sheet.world(x, y));
                if (at != hot) setState(() => hot = at);
              },
              dragStart: start,
              dragUpdate: move,
              dragEnd: end,
              pan: pan,
              wheelAt: (x, y, delta) => setState(() => sheet.scale(x, y, math.exp(-delta / 500))),
            ).widget(),
          ),
        ],
      ),
    );
  }
}

extension _ObjectGraphEditor on _Studio {
  void _chooseObjectNode(ObjectNode n) => setState(() {
    final ui = designer;
    ui.section = 'Parts';
    ui.picked = null;
    ui.painting = null;
    if (n.kind == ObjectNodeKind.part) {
      ui
        ..node = n.key
        ..stage = ''
        ..digit = -1;
    } else {
      ui
        ..stage = n.key
        ..isolated = false;
    }
  });

  void _editStages(String Function(ObjectGraph) edit) => recipeEdit((recipe) {
    designer.painting = null;
    designer.brushes.clear();
    designer
      ..through = null
      ..stage = edit(ObjectGraph(recipe))
      ..section = 'Parts'
      ..isolated = false;
  });

  void _reroll(Json settings, int initial) {
    settings['salt'] = ((settings['salt'] as int? ?? initial) + 1) & 0x7fffffff;
  }

  void _linkValue(ObjectGraph graph, String from, String to) {
    final options = graph.inputs(widget.schemas, to);
    if (options.isEmpty) {
      setState(() => message = 'This node has no numeric inputs.');
      return;
    }
    pickChoice(
      'Connect ${graph.nodes[from]!.title}',
      '',
      Choices.of([for (final name in options.keys) Choice(name, graph.nodes[to]!.title, null, name.split('.').map(words).join(' › '))]),
      (field) => recipeEdit((r) => ObjectGraph(r).bind(widget.schemas, from, to, field)),
    );
  }

  Choices _operations(Recipe recipe, List<dynamic> trail, List<String> items) {
    final schemas = widget.schemas;
    final info = schemas.resolve(schemas.at('procedural', recipe.doc, trail)).details;
    return Choices.of([for (final name in items) Choice(name, info[name] ?? '', null, words(name.toLowerCase()))]);
  }

  void _modePicker(ObjectGraph graph, int? i) {
    final current = i == null ? '' : graph.warps[i]['mode'] ?? ProceduralWarp.mode;
    pickChoice(
      i == null ? 'Add modifier' : 'Change modifier',
      current,
      _operations(graph.recipe, ['warps', i ?? 0, 'mode'], IrisEnums.WarpMode),
      (mode) {
        if (i == null) {
          _editStages((g) => g.addWarp(mode));
        } else {
          recipeEdit((r) => r.warps[i]['mode'] = mode);
        }
      },
    );
  }

  void _addValue(ObjectGraph graph) {
    final names = graph.byName.keys.toSet();
    namePanel(
      'Add value',
      'Name',
      Recipe.unusedName(names, 'size'),
      names,
      (name) => pickChoice(
        'Calculation',
        '',
        _operations(graph.recipe, ['params', 0, 'formula', 'operation'], IrisEnums.ParamOperation),
        (op) => _editStages((g) => g.addValue(name, op)),
      ),
    );
  }

  Widget _valueControls(ObjectGraph graph, ObjectNode node) {
    final i = node.index, recipe = graph.recipe;
    final param = graph.params[i];
    final Json f = param['formula'] as Json? ?? const {};
    final op = f['operation'] as String? ?? ProceduralFormula.operation;
    final enabled = f['enabled'] ?? ProceduralFormula.enabled;
    final trail = ['params', i];
    final formula = [...trail, 'formula'];
    final description = widget.schemas.resolve(widget.schemas.at('procedural', recipe.doc, [...formula, 'operation'])).details[op];
    void edit(void Function(Json) write) => recipeEdit((r) => write(r.params[i].putIfAbsent('formula', () => <String, dynamic>{})));
    final targets = graph.nodes.values.where((target) => graph.refusal(node.key, target.key) == null);
    final used = graph.values.any((link) => link.$1 == node.key);
    return stack([
      Row(
        children: [
          Expanded(child: heading(node.title)),
          tool(
            'Rename value',
            () => namePanel(
              'Rename value',
              'Name',
              node.title,
              graph.byName.keys.toSet(),
              (name) => recipeEdit((r) => r.renameParam(node.title, name)),
            ),
            icon: ArcaneIcon.pencil,
          ),
          tool(
            'Remove value',
            used
                ? null
                : () => _editStages((g) {
                    final List<dynamic> list = g.recipe.doc['params'];
                    list.removeAt(i);
                    if (list.isEmpty) g.recipe.doc.remove('params');
                    return ObjectGraph.assembly;
                  }),
            icon: ArcaneIcon.trash2,
          ),
        ],
      ),
      if (designer.values[modelIndex]?[node.title] case final double number when !designer.exact)
        label('Variant #$modelIndex  ·  ${plain(double.parse(number.toStringAsFixed(4)))}', mono: true),
      rowItem(
        'Calculation',
        () => pickChoice(
          'Calculation',
          op,
          _operations(recipe, [...formula, 'operation'], IrisEnums.ParamOperation),
          (name) => edit((formula) => formula['operation'] = name),
        ),
        text: words(op.toLowerCase()),
        trailing: ArcaneIcon.chevronDown(size: IconSize.xs),
      ),
      if (description != null) hint(description),
      bar([
        if (op != ParamOperation.VALUE.name)
          tool(enabled ? 'Bypass formula' : 'Enable formula', () => edit((f) => f['enabled'] = !enabled), active: !enabled),
        tool('Reroll value', () => edit((f) => _reroll(f, ProceduralFormula.salt))),
        action(
          'Connect to',
          () => pickChoice(
            'Connect to',
            '',
            Choices.of([for (final n in targets) Choice(n.key, n.key, null, n.title)]),
            (key) => _linkValue(graph, node.key, key),
          ),
        ),
      ]),
      settingForm(recipe.doc, trail, names: ['value', 'whole']),
      if (param['formula'] is Json)
        settingForm(
          recipe.doc,
          formula,
          names: [
            if (op != ParamOperation.VALUE.name) 'b',
            if (ObjectGraph.takesC(op)) 'c',
            if (op == ParamOperation.SWITCH.name || op == ParamOperation.REMAP.name || op == ParamOperation.PICK.name) 'low',
            if (op == ParamOperation.REMAP.name || op == ParamOperation.PICK.name) 'high',
            'salt',
          ],
        ),
      if (used) ...[
        group('Used by'),
        for (final (from, to) in graph.values)
          if (from == node.key) rowItem('Inspect $to', () => _chooseObjectNode(graph.nodes[to]!), text: graph.nodes[to]!.title),
      ] else
        hint('Drag the right socket onto a part, modifier or later value. Choose the input to drive.'),
    ], gap: 6);
  }

  Widget _stageScrubber(ObjectGraph graph) {
    final count = graph.warps.length;
    final i = designer.through!.clamp(0, count);
    final node = graph.nodes[i == 0 ? ObjectGraph.assembly : 'warp${i - 1}']!;
    void visit(int at) => setState(() => designer.through = at);
    return Row(
      spacing: 5,
      children: [
        tool('Previous stage', i > 0 ? () => visit(i - 1) : null, icon: ArcaneIcon.chevronLeft),
        label('$i/$count · ${node.title}', size: 12, bold: true),
        Expanded(child: Slider(
          label: 'Preview stage', value: i.toDouble(), min: 0, max: count.toDouble(),
          onChanged: (value) { if (value.round() != i) visit(value.round()); },
        )),
        tool('Next stage', i < count ? () => visit(i + 1) : null, icon: ArcaneIcon.chevronRight),
      ],
    );
  }

  Widget _stagePreview(int stage) => tool(
    designer.through == stage ? 'Show final result' : 'Preview to here',
    () => setState(() {
      designer
        ..isolated = false
        ..through = designer.through == stage ? null : stage;
    }),
    active: designer.through == stage,
  );

  Widget _warpControls(ObjectGraph graph, ObjectNode node) {
    final i = node.index, warp = graph.warps[i];
    final enabled = (warp['enabled'] ?? ProceduralWarp.enabled) == true;
    final Object source = warp['noise'] ?? ProceduralWarp.noise;
    final Json? noise = source is Json ? source : null;
    final trail = <dynamic>['warps', i];
    void update(void Function(Json) edit) => recipeEdit((r) => edit(r.warps[i]));
    void pattern(void Function(Json) edit) => update((w) {
      if (w['noise'] is! Json) w['noise'] = Schemas.copy(ProceduralWarp.noise);
      edit(w['noise']);
    });
    void choose() => chooseNoise(
      '${noise?['style'] ?? IrisGeneratorStyle.style}',
      (style) => pattern((n) {
        n
          ..remove('expression')
          ..remove('imageMap')
          ..['style'] = style;
      }),
    );
    final String? expression = noise?['expression']?.toString();
    final image = designer.fields.swatch(warp, designer.previewSeed ?? graph.recipe.seed);
    final bool field = node.kind == ObjectNodeKind.noise;
    final mode = WarpMode.values.byName(warp['mode'] ?? ProceduralWarp.mode);
    final description = widget.schemas.resolve(widget.schemas.at('procedural', graph.recipe.doc, [...trail, 'mode'])).details[mode.name];
    final inputs = ObjectGraph.warpInputs(warp);
    final mask = warp['mask'] as Json?;
    final List<dynamic> roles = mask?['on'] ?? const [];
    final usesNoise = graph.nodes.containsKey('noise$i');
    final showSpan = inputs.contains('span');
    final title = words(mode.name.toLowerCase());
    final offers = widget.schemas.values.resource('expressions', index);
    return stack([
      Row(
        children: [
          Expanded(child: heading('$title · ${i + 1}')),
          tool('Move warp earlier', i > 0 ? () => _editStages((g) => g.reorder(i, i - 1)) : null, icon: ArcaneIcon.arrowLeft),
          tool(
            'Move warp later',
            i + 1 < graph.warps.length ? () => _editStages((g) => g.reorder(i, i + 1)) : null,
            icon: ArcaneIcon.arrowRight,
          ),
          tool('Remove warp', () => _editStages((g) => g.removeWarp(i)), icon: ArcaneIcon.trash2),
        ],
      ),
      bar([
        tool(mode == WarpMode.NOISE ? 'Displacement' : 'Shape', () => _chooseObjectNode(graph.nodes['warp$i']!), active: !field),
        if (usesNoise) tool('Noise', () => _chooseObjectNode(graph.nodes['noise$i']!), active: field),
        tool(enabled ? 'Bypass warp' : 'Enable warp', () => update((w) => w['enabled'] = !enabled), active: !enabled),
      ]),
      bar([_stagePreview(i + 1), tool('Reroll stage', () => update((w) => _reroll(w, ProceduralWarp.salt)))]),
      if (field) ...[
        if (image != null)
          Row(
            spacing: 12,
            children: [
              picture(image, alt: 'Warp noise', live: true, width: 88, height: 88),
              Expanded(child: hint('Light moves toward positive X, Y and Z. Dark moves the other way. Lower Zoom for tighter bends.')),
            ],
          ),
        if (source is String) rowItem('Open warp style', () => openResource('$source.json'), text: source),
        rowItem(
          'Choose noise style',
          choose,
          text: expression != null || noise?['imageMap'] != null || source is String
              ? 'Replace with a noise style'
              : '${noise?['style'] ?? IrisGeneratorStyle.style}',
          trailing: ArcaneIcon.chevronDown(size: IconSize.xs),
        ),
        bar([
          if (offers.items.isNotEmpty)
            action(
              'Noise design',
              () => pickChoice(
                'Noise design',
                expression ?? '',
                offers,
                (name) => pattern((n) {
                  n
                    ..remove('imageMap')
                    ..['expression'] = name;
                }),
              ),
            ),
          if (expression != null)
            tool('Edit noise design', () => openResource('expressions/$expression.json', section: 'Design'))
          else
            tool('New noise design', () => newResource(kind: PackKind.noise)),
        ]),
        if (expression != null) hint('Using $expression. Choose a style to replace it.'),
        if (offers.items.isEmpty) hint('Create a design, then return here to choose it.'),
        if (warp['noise'] is Json)
          settingForm(graph.recipe.doc, [...trail, 'noise'], without: {'style', 'expression'})
        else
          settingForm(graph.recipe.doc, trail, names: ['noise']),
      ] else ...[
        rowItem(
          'Change modifier',
          () => _modePicker(graph, i),
          text: title,
          trailing: ArcaneIcon.chevronDown(size: IconSize.xs),
        ),
        if (mode == WarpMode.NOISE)
          hint('Move rows sideways with X and Z. Y lifts columns. Fade keeps the base steady.')
        else if (description != null)
          hint(description),
        for (final (name, key, value, limit) in [
          if (inputs.contains('x')) ('Shift X', 'x', ProceduralWarp.x, ProceduralWarp.xRange),
          if (inputs.contains('y')) ('Shift Y', 'y', ProceduralWarp.y, ProceduralWarp.yRange),
          if (inputs.contains('z')) ('Shift Z', 'z', ProceduralWarp.z, ProceduralWarp.zRange),
          if (inputs.contains('fade')) ('Base fade', 'fade', ProceduralWarp.fade, ProceduralWarp.fadeRange),
          if (inputs.contains('amount'))
            (
              switch (mode) {
                WarpMode.TWIST => 'Degrees',
                WarpMode.TAPER || WarpMode.INFLATE => 'Percent',
                WarpMode.REPEAT => 'Copies',
                WarpMode.EXPLODE || WarpMode.SUBDIVIDE || WarpMode.FRACTURE => 'Gap',
                _ => 'Amount',
              },
              'amount',
              ProceduralWarp.amount,
              ProceduralWarp.amountRange,
            ),
          if (showSpan) ('Span', 'span', ProceduralWarp.span, ProceduralWarp.spanRange),
        ])
          if ((warp[key] ?? value) case final num current)
            Row(
              spacing: 6,
              children: [
                SizedBox(width: 68, child: label(name, size: 12)),
                Expanded(
                  child: Slider(
                    label: name,
                    min: limit.min.toDouble(),
                    max: limit.max.toDouble(),
                    value: current.clamp(limit.min, limit.max).toDouble(),
                    onChanged: (next) {
                      final value = (next * 10).round() / 10;
                      if (current != value && history != null) {
                        change(() => designer.sliders.apply(history!, path, i, key, value));
                      }
                    },
                  ),
                ),
                SizedBox(width: 40, child: label(current.toStringAsFixed(1), mono: true, size: 12)),
              ],
            ),
        if (usesNoise) action('Edit warp noise', () => _chooseObjectNode(graph.nodes['noise$i']!)),
        group('Mask'),
        if (mask == null)
          action('Add mask', () => update((w) => w['mask'] = <String, dynamic>{}))
        else ...[
          hint(roles.isEmpty ? 'All roles. Select a role to limit the change.' : 'Only selected roles are included before inversion.'),
          bar([
            for (final role in {...graph.recipe.roles, ...graph.recipe.builtRoles})
              tool(
                words(role),
                () => update((w) {
                  final changed = roles.toList();
                  if (!changed.remove(role)) changed.add(role);
                  if (changed.isEmpty) {
                    w['mask'].remove('on');
                  } else {
                    w['mask']['on'] = changed;
                  }
                }),
                active: roles.contains(role),
              ),
          ]),
          tool(
            designer.painting == i ? 'Finish painting' : 'Paint in 3D',
            () => setState(() {
              designer
                ..painting = designer.painting == i ? null : i
                ..through = null
                ..picked = null
                ..isolated = false
                ..exact = false
                ..signature = null;
            }),
            active: designer.painting == i,
          ),
          _StencilEditor(
            key: ValueKey((path,i)),
            mask: mask,
            mode: designer.brushes.putIfAbsent(i, _StencilMode.new),
            source: (models, modelIndex),
            silhouette: (overhead, width, height) {
              final ui = designer;
              final growth = Growth(pack, graph.recipe, ui.previewSeed ?? graph.recipe.seed, modelIndex,
                  through: i, decay: ui.decay, warpField: ui.fields.reader(this, ui));
              return growth.silhouette(overhead, width, height);
            },
            save: (name, value) => update((w) {
              if (value == null) {
                w['mask'].remove(name);
              } else {
                w['mask'][name] = value;
              }
            }),
          ),
          settingForm(graph.recipe.doc, [...trail, 'mask'], without: {'on','stencil','overhead'}),
          tool('Clear mask', () {
            designer.brushes.remove(i);
            update((w) => w.remove('mask'));
          }),
        ],
        group('Ranges and params'),
        settingForm(
          graph.recipe.doc,
          trail,
          names: [
            ...inputs,
            if (mode != WarpMode.NOISE || mask != null) ...['pivotX', 'pivotY', 'pivotZ'],
            'when',
            'salt',
          ],
        ),
      ],
    ], gap: 8);
  }

  Widget _graphWorkspace(ObjectGraph graph, RecipePart? part, Widget inspector, double w, double h) {
    final ui = designer, recipe = graph.recipe;
    final bool narrow = w < 680;
    final double side = narrow ? 0 : paneWidth('Recipe settings', 390, 302, w - 360);
    final double width = w - side;
    final double height = narrow ? (h * .26).clamp(150, 205) : paneWidth('Object nodes', (h * .38).clamp(180, 370), 150, math.max(180, h - 250));
    final bool canAdd =
        graph.warps.length < PackLimits.MAX_PROCEDURAL_WARPS &&
        (recipe.doc['warps'] == null || recipe.doc['warps'] is List && recipe.doc['warps'].length == graph.warps.length);
    final bool ready = recipe.issues.isEmpty && models.isNotEmpty;
    final sub = part != null && ui.stage.isEmpty;
    final canvas = stack([
      inset(
        tabLine([
          tool(
            'Hierarchy',
            () => setState(() {
              ui.graph = false;
              ui.through = null;
              ui.stage = '';
            }),
            icon: width < 500 ? ArcaneIcon.boxes : null,
          ),
          tool('Add root', () => insertPart(null), icon: ArcaneIcon.plus),
          tool('Add child', sub && _slots(part).isNotEmpty ? () => insertPart(part) : null, icon: ArcaneIcon.cornerDownRight),
          action('Add warp', canAdd ? () => _editStages((g) => g.addWarp()) : null, primary: true),
          action('Modifier', canAdd ? () => _modePicker(graph, null) : null),
          action('Value', () => _addValue(graph)),
          tool(
            'Material nodes',
            () => setState(() {
              ui.materialGraph = !ui.materialGraph;
              if (ui.materialGraph) {
                final i = graph.recipe.materials.indexWhere((m) => m is Json);
                ui.stage = i >= 0 ? 'material$i' : '';
                ui.section = 'Parts';
              }
              ui.layout
                ..size = null
                ..fit = true;
            }),
            icon: ArcaneIcon.palette,
            active: ui.materialGraph,
          ),
          tool(
            'Find node',
            () => pickChoice(
              'Find node',
              ui.stage.isEmpty ? ui.node : ui.stage,
              Choices.of([for (final n in graph.nodes.values) Choice(n.key, '${n.subtitle} · ${n.key}', null, n.title)]),
              (key) {
                ui.layout
                  ..overview = false
                  ..fit = true
                  ..size = null;
                _chooseObjectNode(graph.nodes[key]!);
              },
            ),
            icon: ArcaneIcon.search,
          ),
          tool('Arrange', () => setState(ui.layout.reset)),
          tool('Zoom out', () => setState(() => ui.layout.scale(width / 2, height / 2, .8)), icon: ArcaneIcon.zoomOut),
          tool('Zoom in', () => setState(() => ui.layout.scale(width / 2, height / 2, 1.25)), icon: ArcaneIcon.zoomIn),
          tool(
            'Show all nodes',
            () => setState(() {
              ui.layout
                ..fit = true
                ..overview = true;
            }),
            icon: ArcaneIcon.maximize,
          ),
        ]),
        x: 5,
        y: 4,
      ),
      rule(),
      _RecipeCanvas(this, graph, width, height),
      if (!narrow) rowDivider('Object nodes', height, 150, math.max(180, h - 250)) else rule(),
      inset(
        tabLine([
          if (canSampleTools)
            action(
              'Generate variants',
              generating || !ready || ui.through != null || ui.painting != null
                  ? null
                  : () {
                      ui.isolated = false;
                      generateModels(previewSeed: ui.previewSeed, decay: ui.decay);
                    },
              primary: true,
            ),
          if (ready) ...[
            tool(
              'Previous variant',
              modelIndex > 0
                  ? () => setState(() {
                      variation(recipe, models, --modelIndex);
                    })
                  : null,
              icon: ArcaneIcon.chevronLeft,
            ),
            label('${ui.exact ? "Iris" : "Sketch"} #$modelIndex', size: 12, bold: true),
            tool(
              'Next variant',
              modelIndex + 1 < models.length
                  ? () => setState(() {
                      variation(recipe, models, ++modelIndex);
                    })
                  : null,
              icon: ArcaneIcon.chevronRight,
            ),
            if (ui.through != null)
              action('Full result', () => setState(() => ui.through = null))
            else
              tool('Subtree', sub ? () => setState(() => ui.isolated = !ui.isolated) : null, active: ui.isolated),
            label(counted(models[modelIndex].voxels.length, 'block'), muted: true, size: 12),
          ],
        ]),
        x: 7,
        y: 4,
      ),
      if (ui.through != null && graph.warps.isNotEmpty)
        inset(_stageScrubber(graph), x: 8, y: 3),
      if (recipe.doc['wear'] != null || recipe.warps.any((w) => w['when']?['decay'] != null))
        inset(
          decaySlider(
            recipeValue(objectOrEmpty(recipe.doc['wear'])['decay'], 0, fallback: ProceduralWear.decay, params: recipe.usualParams),
            ui.decay,
            (next) => ui.decay = next,
          ),
          x: 8,
          y: 2,
        ),
      if (!ui.exact && ui.fields.pending) hint('Sampling warp noise…'),
      if (ui.fields.error case final String error when !ui.exact) hint('Approximate warp. $error'),
      if (viewError.isNotEmpty) problemLine(viewError, viewProblem),
      for (final problem in recipe.issues.take(2)) hint(problem),
      if (ready) _RecipeViewport(this, recipe, narrow ? (h * .35).clamp(220, 300) : math.max(215, h - height - 98), key: ValueKey(path)),
      if (ui.clipped) hint('Only part of this large recipe is drawn.'),
    ], gap: 0);
    if (narrow) {
      return scroll(stack([canvas, inset(inspector)]), h, id: 'compact-object-graph');
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: scroll(canvas, h, id: 'recipe-canvas')),
        paneDivider('Recipe settings', side, h, 302, w - 360),
        Container(
          width: side - 6,
          height: h,
          color: paint.panel,
          child: scroll(inset(inspector), h, id: 'graph-$path-${ui.stage}-${ui.node}-${ui.section}'),
        ),
      ],
    );
  }

  Widget _graphTools(ObjectGraph graph, RecipePart? selected) {
    final Recipe recipe = graph.recipe;
    final ObjectNode? node = graph.nodes[designer.stage];
    if (node != null && (node.kind == ObjectNodeKind.material || node.kind == ObjectNodeKind.rule)) return _materialControls(graph, node);
    if (node?.kind == ObjectNodeKind.param) return _valueControls(graph, node!);
    if (node != null && node.index >= 0) return _warpControls(graph, node);
    if (node != null) {
      return stack([
        heading(node.title),
        if (node.kind == ObjectNodeKind.assembly) _stagePreview(0),
        hint('Drag the right socket of a part onto its new parent. Connect it to Parts to make it a root.'),
        for (final ObjectNode other in graph.nodes.values)
          if (other.kind == ObjectNodeKind.part || other.kind == ObjectNodeKind.warp || other.kind == ObjectNodeKind.param)
            rowItem('Inspect ${other.key}', () => _chooseObjectNode(other), text: '${other.title} · ${other.subtitle}'),
      ]);
    }
    if (selected == null) return action('Add part', () => insertPart(null));
    return stack([
      _partTools(recipe, selected, compact: true),
      if (selected.file == null)
        bar([
          tool(
            (selected.data['enabled'] ?? ProceduralPart.enabled) == false ? 'Enable part' : 'Bypass part',
            () => recipeEdit((r) => r.byKey(selected.key).data['enabled'] = (selected.data['enabled'] ?? ProceduralPart.enabled) == false),
            active: (selected.data['enabled'] ?? ProceduralPart.enabled) == false,
          ),
          tool('Reroll part', () => recipeEdit((r) => _reroll(r.byKey(selected.key).data, ProceduralPart.salt))),
        ]),
      hint('Drag the right socket to another part to move this branch.'),
      partInspector(recipe, selected),
    ], gap: 6);
  }
}
