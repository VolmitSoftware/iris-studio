part of 'studio.dart';

/// A pick always belongs to one sketch. Iris-rendered variants do not include
/// the part keys, so they cannot safely use a sketch as a picking buffer.
extension _RecipePicking on _Studio {
  void _pickRecipe(Recipe recipe, Model model, Sight sight, SliceBox? cut) {
    final ui = designer;
    final sketch = ui.sketch;
    if (ui.exact || sketch == null || ui.sketchIndex != modelIndex) return;
    final hit = recipeHit(
      model,
      sight,
      visible: cut == null ? null : (v) => cut.x.contains(v.x) && cut.y.contains(v.y) && cut.z.contains(v.z),
    );
    if (hit == null) return;
    if (ui.painting case final index?) {
      final rows = sketch.paintCell(recipe.warps[index]['mask'], hit, erase: ui.erase);
      recipeEdit((r) => r.warps[index]['mask']['stencil'] = rows);
      return;
    }
    final source = sketch.sourceAt(hit);
    if (source == null) return;
    final part = recipe.ownerOf(source.part);
    setState(() {
      ui
        ..picked = hit
        ..stage = ''
        ..digit = -1
        ..section = 'Parts';
      if (part != null) {
        ui.node = part.key;
        for (var ancestor = part.parent; ancestor != null; ancestor = ancestor.parent) {
          ui.collapsed.remove(ancestor.key);
        }
        ui.layout
          ..overview = false
          ..fit = true
          ..size = null;
      }
    });
  }

  List<Widget> _blockTrace(Recipe recipe) {
    final ui = designer;
    final hit = ui.picked!;
    final sketch = ui.sketch;
    final source = sketch?.sourceAt(hit);
    if (source == null || sketch == null) return [];
    final part = recipe.ownerOf(source.part);
    RecipePart? repeated = part;
    while (repeated != null && !repeated.isCopy) {
      repeated = repeated.parent;
    }
    final parent = repeated?.parent;
    final names = part == null ? const <String>{} : Recipe.paramsIn(part.shape);
    final material = recipe.materials.indexWhere((m) => m is Json && m['role'] == source.role);
    return [
      Row(
        children: [
          Expanded(child: label('${source.block.replaceFirst("minecraft:", "")} · ${source.role}', bold: true, size: 13)),
          tool('Clear selection', () => setState(() => ui.picked = null), icon: ArcaneIcon.x),
        ],
      ),
      label('${hit.$1}, ${hit.$2}, ${hit.$3}   ${source.part}', size: 12, mono: true, muted: true),
      if (sketch.decisions.isNotEmpty) hint(sketch.decisions.join('  ·  ')),
      if (names.isNotEmpty)
        hint(
          [
            for (final name in names)
              if (sketch.params[name] case final v?) '$name ${plain(v)}',
          ].join('  ·  '),
        ),
      bar([
        if (parent != null) tool('Edit repetition', () => _chooseObjectNode(ObjectGraph(recipe).nodes[parent.key]!)),
        if (material >= 0)
          tool(
            'Edit material',
            () => setState(() {
              ui.picked = null;
              ui.graph = true;
              ui.materialGraph = true;
              ui.stage = 'material$material';
              ui.layout
                ..overview = false
                ..fit = true
                ..size = null;
            }),
          ),
        if (source.role == 'window' && part != null && (part.kind == 'wall' || part.kind == 'building'))
          tool('Window settings', () => jump([...part.trail, part.kind, part.kind == 'wall' ? 'openings' : 'windows'])),
        if (part == null) tool('Decoration settings', () => jump(['decorations'])),
      ]),
      rule(),
    ];
  }
}

/// The player owns only view state. Seeking evaluates the requested prefix
/// from the same seed and leaves the document and its undo stack untouched.
class _RecipeViewport extends StatefulWidget {
  final _Studio app;
  final Recipe recipe;
  final double height;
  const _RecipeViewport(this.app, this.recipe, this.height, {super.key});
  @override
  State<_RecipeViewport> createState() => _RecipeViewportState();
}

class _RecipeViewportState extends State<_RecipeViewport> {
  _Studio get app => widget.app;
  _DesignerState get ui => app.designer;
  Recipe get recipe => widget.recipe;
  Timer? playback;
  int? frame;
  Model? frozen;
  Object? cached;

  List<RecipePart> get roots => recipe.nodes.where((p) => p.parent == null).toList();
  // For one root, reveal the unmodified model in four horizontal slices.
  int get partsEnd => roots.length == 1 ? 4 : roots.length;
  int get end => partsEnd + recipe.warps.length + 1;

  @override
  void dispose() {
    playback?.cancel();
    super.dispose();
  }

  void stop() {
    playback?.cancel();
    playback = null;
  }

  @override
  void didUpdateWidget(_RecipeViewport oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (ui.exact || ui.painting != null || ui.through != null || ui.isolated) {
      stop();
      frame = null;
    }
    if (frame != null && frame! > end) frame = end;
  }

  void seek(int? to) => setState(() {
    stop();
    frame = to;
  });

  void play() => setState(() {
    if (playback != null) return stop();
    if (frame == null || frame! >= end) frame = 0;
    playback = Timer.periodic(const Duration(milliseconds: 650), (_) {
      if (!mounted) return stop();
      setState(() {
        frame = math.min(end, (frame ?? 0) + 1);
        if (frame == end) stop();
      });
    });
  });

  String caption(int i) {
    if (i == 0) return 'Start';
    if (i <= partsEnd && roots.length == 1) return '${roots.first.name} ${i * 25}%';
    if (i <= roots.length) return roots[i - 1].name;
    if (i == end) return 'Finish';
    final warp = recipe.warps[i - partsEnd - 1];
    return words('${warp['mode'] ?? ProceduralWarp.mode}'.toLowerCase());
  }

  Model pictured(Model model) {
    final index = app.modelIndex;
    final mark = ui.painting != null || ui.highlight;
    final sketch = ui.sketch;
    if (frame == null && !mark || ui.exact || sketch == null) return model;
    final key = (model, frame, ui.node, mark, ui.painting);
    if (cached == key && frozen != null) return frozen!;
    cached = key;
    if (frame != null) {
      if (frame == end) return frozen = model;
      if (frame == 0) return frozen = Model();
      final p = Growth(
        app.pack,
        recipe,
        ui.previewSeed ?? recipe.seed,
        index,
        decay: ui.decay,
        through: math.max(0, frame! - partsEnd),
        roots: math.min(roots.length, frame!),
        warpField: ui.fields.reader(app, ui),
      );
      final result = p.model();
      if (roots.length == 1 && frame! < partsEnd && result.voxels.isNotEmpty) {
        final levels = result.voxels.map((v) => v.y);
        final low = levels.reduce(math.min);
        final top = low + ((levels.reduce(math.max) - low + 1) * frame! / partsEnd).ceil();
        result.voxels.removeWhere((v) => v.y >= top);
      }
      return frozen = result;
    }

    return frozen = Model()
      ..voxels.addAll(
        model.voxels.map((v) {
          final at = (v.x, v.y, v.z);
          final key = sketch.sourceAt(at)?.part;
          final selected = ui.painting != null
              ? sketch.selection.contains(at)
              : key == ui.node || (key?.startsWith('${ui.node}.') ?? false);
          return selected ? (x: v.x, y: v.y, z: v.z, block: 'minecraft:light_blue_concrete') : v;
        }),
      );
  }

  Widget timeline() {
    final i = frame!;
    return Row(
      spacing: 4,
      children: [
        tool('Rewind', () => seek(0), icon: ArcaneIcon.chevronLeft),
        tool(playback == null ? 'Play' : 'Pause', play),
        Flexible(child: label('$i/$end  ${caption(i)}', size: 12, bold: true)),
        Expanded(
          child: Slider(label: 'Construction stage', value: i.toDouble(), min: 0, max: end.toDouble(), onChanged: (v) => seek(v.round())),
        ),
        tool('Close playback', () => seek(null), icon: ArcaneIcon.x),
      ],
    );
  }

  /// Only offer direct numeric settings. A drag must never replace a formula,
  /// linked value, range or curve.
  Widget? handle() {
    final graph = ObjectGraph(recipe);
    final node = graph.nodes[ui.stage.isEmpty ? ui.node : ui.stage];
    if (node == null || node.kind != ObjectNodeKind.part && node.kind != ObjectNodeKind.warp) return null;
    final inputs = graph.inputs(app.widget.schemas, node.key);
    final controls = <String, ({List<dynamic> trail, num value, double min, double max})>{};
    for (final e in inputs.entries) {
      final trail = e.value;
      final name = trail.last;
      if (!const {
        'width',
        'height',
        'depth',
        'length',
        'radius',
        'storeys',
        'storeyHeight',
        'trunk',
        'lean',
        'sweep',
        'spacing',
        'margin',
        'x',
        'y',
        'z',
        'span',
        'amount',
        'fade',
        'taper',
      }.contains(name)) {
        continue;
      }
      final cursor = _Cursor(app, recipe.doc, trail.sublist(0, trail.length - 1));
      final setting = cursor.selected(name);
      final value = cursor.get(name) ?? setting['default'] ?? setting.unset;
      if (value is! num) continue;
      final lo = (setting['minimum'] as num?)?.toDouble() ?? math.min(value.toDouble(), 0.0);
      final hi = (setting['maximum'] as num?)?.toDouble() ?? math.max(value.toDouble() * 2, 32.0);
      if (hi > lo && lo.isFinite && hi.isFinite) controls[e.key] = (trail: trail, value: value, min: lo, max: hi);
    }
    if (controls.isEmpty) return null;
    final active = controls.containsKey(ui.handle) ? ui.handle : controls.keys.first;
    final current = controls[active]!;
    return Row(
      spacing: 6,
      children: [
        tool(
          '${words(active.split('.').last)} ▾',
          () =>
              app.pickChoice('Viewport handle', active, Choices.values(controls.keys.toList()), (name) => setState(() => ui.handle = name)),
        ),
        Expanded(
          child: Slider(
            label: 'Adjust $active',
            min: current.min,
            max: current.max,
            value: current.value.clamp(current.min, current.max).toDouble(),
            onChanged: (v) {
              if (app.history == null) return;
              final num next = (current.max - current.min > 16 ? v.round() : (v * 10).round() / 10).clamp(current.min, current.max);
              if (next != current.value) app.change(() => ui.sliders.handle(app.history!, app.path, current.trail, next));
            },
          ),
        ),
        label(plain(current.value).toString(), mono: true, size: 12),
        tool('Hide handles', () => setState(() => ui.handles = false), icon: ArcaneIcon.x),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final original = app.models[app.modelIndex];
    final model = pictured(original);
    final painting = ui.painting != null;
    final control = ui.handles && !ui.exact && frame == null && !painting ? handle() : null;
    final ready = !ui.isolated && ui.through == null;
    return stack([
      inset(
        frame != null
            ? timeline()
            : tabLine([
                if (ui.exact)
                  tool(
                    'Return to sketch',
                    () => app.setState(() {
                      ui.signature = null;
                      ui.exact = false;
                    }),
                  )
                else if (painting) ...[
                  tool('Paint', () => setState(() => ui.erase = false), active: !ui.erase),
                  tool('Erase', () => setState(() => ui.erase = true), active: ui.erase),
                  label('${ui.sketch?.selection.length ?? 0} selected', size: 12),
                  tool('Done', () => app.setState(() => ui.painting = null)),
                ] else ...[
                  label('Pick a block', size: 12, muted: true),
                  tool('Highlight', () => setState(() => ui.highlight = !ui.highlight), active: ui.highlight),
                  tool('Handles', () => setState(() => ui.handles = !ui.handles), active: ui.handles),
                  if (ready) tool('Play build', play),
                ],
              ]),
        x: 6,
        y: 2,
      ),
      if (control != null)
        inset(control, x: 7, y: 1)
      else if (ui.handles && !painting && frame == null && !ui.exact)
        hint('Choose a part or modifier with a numeric size. Linked values stay connected.'),
      if (frame == 0)
        SizedBox(
          height: math.max(150, widget.height - 36),
          child: Center(child: hint('Ready to build')),
        )
      else
        app.objectViewport(
          model,
          math.max(150, widget.height - (control == null ? 36 : 68)),
          'Procedural preview',
          app.path,
          variant: app.modelIndex,
          highlight: app.objectUI.material.isEmpty ? null : app.objectUI.material,
          plain: model == original || frame != null ? null : original,
          aim: ui.exact || frame != null ? null : (sight, cut) => app._pickRecipe(recipe, original, sight, cut),
        ),
    ], gap: 0);
  }
}
