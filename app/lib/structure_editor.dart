part of 'studio.dart';

typedef _PlanKey = (Pack, String file, int seed, int layoutSeed, double? decay, bool iris);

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

/// What the picture and the editor of structures remember.
class _StructureState {
  int layoutSeed = 1337, step = 0, routeIndex = 0;
  bool graph = false, encounters = false, sideRooms = false;
  int budget = 3;
  final routeSheet = _RecipeLayout();
  int? roof;

  /// The level underground that is cut open, or null for a look from outside.
  int? level = 0;

  /// How decayed the preview of a layout is. Null leaves it to the structure.
  double? decay;
  late final placement = _PlacementState();
  String file = '', tab = 'Structure';

  /// Whether the blocks are shown instead of the footprint.
  bool textured = true;

  /// Whether the objects are shown from the south instead of from above, where some stand higher than others.
  bool south = false;
  LayoutObjects? objects;
  Object? imageKey;

  /// What [replay] shows and what was asked for last.
  _PlanKey? revision, asked;
  Pixels? image;
  Model? volume;
  StructureReplay? replay;

  /// The refused object that is outlined.
  StructureRefusal? refused;

  LayoutObjects prepare(Pack source, String path) {
    if (path != file) {
      file = path;
      routeIndex = 0;
      graph = encounters = sideRooms = false;
      routeSheet.reset();
      budget = 3;
      tab = 'Structure';
      roof = null;
      level = 0;
      decay = null;
      replay = null;
      revision = null;
    }
    if (objects?.pack != source) {
      objects = LayoutObjects(source);
      revision = null;
    }
    return objects!;
  }

  void accept(StructureReplay? value) {
    replay = value;
    roof = null;
    show((value?.steps.length ?? 0) - 1);
  }

  void show(int index) {
    step = math.max(0, index);
    refused = null;
  }
}

extension _StructureEditor on _Studio {
  Widget structureDesign(double w, double h) {
    final Json doc = pack.read(path);
    final _StructureState ui = structureUI..prepare(pack, path);
    final stages = doc['layout']?['dungeon']?['route'];
    final graph = ui.graph && stages is List ? DungeonRoute(stages) : null;
    return autoPlan(
      doc,
      splitView(
        w,
        h,
        ui.tab == 'Placement'
            ? structurePlacements(h)
            : graph != null && graph.valid
            ? _roomGraph(graph,h)
            : structureScene(h, doc),
        structureSettings(doc),
        width: 352,
        keepScene: modelWindows.containsKey(modelKey),
      ),
    );
  }

  Widget structureSettings(Json doc) {
    final _StructureState ui = structureUI;
    final _Fields root = _Fields(this, doc);
    return stack(<Widget>[
      tabRow(const <String>['Structure', 'Placement'], ui.tab, (String name) => ui.tab = name),
      if (ui.tab == 'Placement')
        placementSettings()
      else ...<Widget>[
        layoutTabs(doc),
        if (doc['layout'] is Json) layoutSettings(doc),
        group('Structure'),
        root.number('maxSizeChunks', IrisStructure.maxSizeChunks, title: 'Radius in chunks'),
        root.text('family', fallback: IrisStructure.family, inline: true, width: 125),
        bar(<Widget>[
          action('Block replacements', () => openSetting(root, 'edit')),
          action('Loot', () => openSetting(root, 'loot')),
          action('Stands in for', () => openSetting(root, 'standsInFor')),
        ]),
      ],
    ], gap: 6);
  }

  void openSetting(_Fields f, String field) {
    if (f.get(field) == null) {
      f.set(
        field,
        widget.schemas.initial(f.schema(field), reference: index.firstKey),
      );
    }
    f.open(field);
  }

  Widget placementSettings() {
    final key = loadKey(path);
    final placements = <({String from, int i})>{
      for (final link in index.usedBy[path] ?? const <Link>[])
        if (link.trail.length > 2 &&
            link.trail.first == 'structures' &&
            link.trail[1] is int)
          (from: link.from, i: link.trail[1] as int),
    };
    void place() => selectAsset(
      'Place ${nameOf(path).title}',
      index.structureHosts,
      '',
      (file) {
        try {
          final Pack next = pack.placeStructure(key, file, underground: index.startsUnderground(file));
          change(() => history!.edit(next));
        } on FormatException catch (e) {
          setState(() => message = e.message);
        }
      },
    );
    Widget placement(String file, int n) {
      final owner = _Fields(this, pack.read(file), file: file);
      final item = owner.child('structures').child(n, prefix: '${nameOf(file).title} ${n + 1}');
      final kind = item.get('distribution', IrisStructurePlacement.distribution);
      return stack([
        rule(),
        rowItem(
          'Edit placement in ${called(file)}',
          () => item.open(),
          text: called(file),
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
        item.number('minHeight', IrisStructurePlacement.minHeight),
        item.number('maxHeight', IrisStructurePlacement.maxHeight),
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
          action('Remove from ${nameOf(file).title}', () {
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
}
