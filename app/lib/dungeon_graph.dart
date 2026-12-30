part of 'studio.dart';

extension _DungeonGraph on _Studio {
  Widget _encounterEditor(DungeonRoute route, void Function(void Function(List<dynamic>)) update) {
    final ui = structureUI;
    final plan = route.allocation(ui.budget, ui.sideRooms);
    return stack([
      inspectorField(
        'Spawner budget',
        ui.budget,
        (n) => setState(() => ui.budget = n),
        min: 1,
        max: PackLimits.MAX_BUILDING_SIZE,
      ),
      bar([
        tool('Include side rooms', () => setState(() => ui.sideRooms = !ui.sideRooms), active: ui.sideRooms),
        action(
          'Add spawners',
          plan.isEmpty
              ? null
              : () {
                  update((stages) => DungeonRoute(stages).addSpawners(ui.budget, ui.sideRooms));
                  ui.encounters = false;
                },
        ),
      ]),
      if (plan.isEmpty)
        hint('Choose a route with an editable chamber after the entrance.')
      else ...[
        hint(plan.entries.map((e) => '${route.ids[e.key]} × ${e.value}').join(' · ')),
        hint(
          'Adds skeleton spawners to room furniture. Later rooms get more weight. Existing furniture stays. Each spawner needs a free spot.',
        ),
      ],
    ], gap: 5);
  }

  Widget _roomGraph(DungeonRoute graph, double h) {
    final ui = structureUI;
    return LayoutBuilder(
      builder: (_, bounds) {
        final width = bounds.maxWidth, height = math.max(160.0, h - 86);
        return stack([
          inset(
            bar([
              tool(
                'Fit route',
                () => setState(() {
                  ui.routeSheet.reset();
                  ui.routeSheet.overview = true;
                }),
              ),
              tool('Zoom out', () => setState(() => ui.routeSheet.scale(width / 2, height / 2, .8)), icon: ArcaneIcon.zoomOut),
              tool('Zoom in', () => setState(() => ui.routeSheet.scale(width / 2, height / 2, 1.25)), icon: ArcaneIcon.zoomIn),
              label('${graph.path.length} on path · ${counted(graph.ids.length - graph.path.length, 'side room')}', size: 12),
            ]),
            x: 8,
            y: 5,
          ),
          _RoomCanvas(this, graph, width, height),
          inset(
            hint('Drag from an earlier room to a later one to change its connection. Blue lines trace the route to the end.'),
            x: 8,
            y: 5,
          ),
        ], gap: 0);
      },
    );
  }
}

class _RoomCanvas extends StatefulWidget {
  final _Studio app;
  final DungeonRoute graph;
  final double width, height;
  const _RoomCanvas(this.app, this.graph, this.width, this.height);

  @override
  State<_RoomCanvas> createState() => _RoomCanvasState();
}

class _RoomCanvasState extends State<_RoomCanvas> {
  DungeonRoute get graph => widget.graph;
  _StructureState get ui => widget.app.structureUI;
  _RecipeLayout get sheet => ui.routeSheet;
  static const w = ObjectGraph.width, h = ObjectGraph.height;
  int? wire, hot;
  Spot grip = (x: 0, y: 0), tip = (x: 0, y: 0);

  Map<String, Spot> positions() {
    final result = <String, Spot>{};
    int lane = 0;
    double place(int i) {
      final children = [
        for (int j = i + 1; j < graph.ids.length; j++)
          if (graph.parents[j] == i) j,
      ];
      final centers = children.map(place).toList();
      final y = centers.isEmpty ? lane++ * ObjectGraph.down : (centers.first + centers.last) / 2;
      result['$i'] = (x: graph.depth[i] * ObjectGraph.across, y: y);
      return y;
    }

    place(0);
    return result;
  }

  int? hit(Spot p) {
    for (final entry in sheet.places.entries) {
      final at = entry.value;
      if (p.x >= at.x - 5 && p.x <= at.x + w + 5 && p.y >= at.y && p.y <= at.y + h) return int.parse(entry.key);
    }
    return null;
  }

  void select(int i) => widget.app.setState(() => ui.routeIndex = i);
  void pan(double x, double y) => setState(() {
    sheet
      ..fit = false
      ..x += x
      ..y += y;
  });

  void start(double x, double y) => setState(() {
    tip = sheet.world(x, y);
    wire = hit(tip);
    grip = (x: x, y: y);
  });

  void move(double x, double y) {
    if (wire == null) {
      pan(x - grip.x, y - grip.y);
      grip = (x: x, y: y);
    } else {
      setState(() {
        tip = sheet.world(x, y);
        hot = hit(tip);
      });
    }
  }

  void end(bool cancelled) {
    final from = wire, to = hot;
    setState(() {
      wire = hot = null;
    });
    if (cancelled || from == null || to == null || !graph.canConnect(to, from)) return;
    select(to);
    if (graph.parents[to] == from) return;
    widget.app.mutate((doc) => DungeonRoute(doc['layout']['dungeon']['route']).connect(to, from));
  }

  @override
  Widget build(BuildContext context) {
    final colors = StudioColors(context.isDark);
    final chosen = ui.routeIndex.clamp(0, graph.ids.length - 1);
    final width = widget.width, height = widget.height;
    sheet.fitTo('${graph.ids}${graph.parents}', positions(), width, height, '$chosen');
    final lines = <SheetLine>[];
    Spot socket(int i, bool out) {
      final p = sheet.places['$i']!;
      return (x: p.x + (out ? w : 0), y: p.y + h / 2);
    }

    for (final i in graph.order.skip(1)) {
      final marked = graph.path.contains(i);
      lines.add((
        points: route(socket(graph.parents[i], true), socket(i, false), const <Box>[]),
        color: marked ? colors.link : colors.muted,
        width: marked ? 2.5 : 1.5,
      ));
    }
    if (wire case final int from) {
      lines.add((points: route(socket(from, true), tip, const <Box>[]), color: colors.link, width: 2.5));
    }
    Widget node(int i) {
      final point = sheet.places['$i']!;
      final selected = chosen == i, target = hot == i && wire != null && graph.canConnect(i, wire!);
      final stage = graph.stages[i];
      final level = stage['level'] ?? IrisDungeonStage.level;
      final kind = i == 0
          ? 'Start'
          : i == graph.ids.length - 1
          ? 'End'
          : graph.path.contains(i)
          ? 'Path'
          : 'Side';
      return Positioned(
        key: ValueKey(i),
        left: point.x,
        top: point.y,
        width: w,
        height: h,
        child: Container(
          decoration: BoxDecoration(
            color: selected ? colors.selected : colors.panel,
            border: Border.all(color: target || selected ? colors.link : colors.border),
            borderRadius: Radius.sm,
          ),
          child: _Press(
            'Inspect room ${graph.ids[i]}',
            () => select(i),
            fill: true,
            flat: true,
            height: h - 2,
            padding: 0,
            child: inset(
              stack([label(graph.ids[i], size: 14, bold: true), label('$kind · Level $level', size: 11, muted: true)], gap: 4),
              x: 9,
              y: 8,
            ),
          ),
        ),
      );
    }

    return SizedBox(
      width: width,
      height: height,
      child: Stack(
        clipOverflow: true,
        children: [
          Container(width: width, height: height, color: colors.inset),
          Positioned(
            left: 0,
            top: 0,
            width: width,
            height: height,
            child: PlatformSlot(
              noiseSheetSlot,
              NoiseSheet(
                sheet.x,
                sheet.y,
                sheet.zoom,
                lines,
                Stack(clipOverflow: false, children: [for (final i in graph.order) node(i)]),
              ),
              fallback: const SizedBox.shrink(),
            ),
          ),
          Positioned(
            left: 0,
            top: 0,
            width: width,
            height: height,
            child: Surface(
              null,
              width,
              height,
              'Dungeon rooms',
              cursor: wire != null
                  ? SurfaceCursor.crosshair
                  : hot != null
                  ? SurfaceCursor.pointer
                  : SurfaceCursor.grab,
              pick: (x, y) {
                if (hit(sheet.world(x, y)) case final int i) select(i);
              },
              hover: (x, y) {
                final i = hit(sheet.world(x, y));
                if (hot != i) setState(() => hot = i);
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
