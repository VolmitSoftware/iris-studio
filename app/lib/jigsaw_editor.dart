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
    const List<String> names = <String>['Dungeon', 'Tunnels', 'Settlement'];
    int kit = 0;
    String? typed;
    bool place = true;
    final _JigsawState ui = jigUI;
    Pixels artFor(String kind) => ui.templates.putIfAbsent(kind, () {
      const String prefix = 'example';
      final Pack example = Pack(prefix, <String, Uint8List>{}).insertKit(prefix, kind);
      final JigReplay assembly = JigGraph(example).sketch(example.read('structures/$prefix.json'), 1337);
      return assembly
          .model(example, assembly.steps.length - 1, roof: kind == jigsawTemplates.last ? null : 1)
          .render(widget.atlas, pixels: 260);
    });
    panel('Structure templates', (double w, double h) {
      final String name = typed ?? names[kit];
      void create() {
        if (name.trim().isEmpty) return;
        final String key = freeKey('structures', name, (String key) => index.paths.files.any(
          (String file) => const <String>['objects', 'jigsaw-pieces', 'jigsaw-pools'].any((String type) => file.startsWith('$type/$key/')),
        ));
        try {
          final Pack next = pack.insertKit(key, jigsawTemplates[kit], parent: place ? pack.dimension : null);
          closePanel();
          change(() => history!.edit(next));
          jigOpen('structures/$key.json');
          if (host.hasEngine) sampleJigsaw();
        } on FormatException catch (e) {
          setState(() => message = e.message);
        }
      }

      return scroll(
        stack(<Widget>[
          for (final (int i, String kind) in jigsawTemplates.indexed)
            rowItem(
              kind,
              () => setState(() => kit = i),
              height: 86,
              active: i == kit,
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
            label: 'Name',
            value: name,
            size: ComponentSize.sm,
            onChanged: (String s) => setState(() => typed = s),
            onSubmitted: (_) => create(),
          ),
          _switch(
            label: jigsawTemplates[kit] == jigsawTemplates.last ? 'Place on the surface' : 'Place below ground',
            value: place,
            onChanged: (bool v) => setState(() => place = v),
          ),
          bar(<Widget>[
            action('Create structure', name.trim().isEmpty ? null : create, primary: true),
            action('Cancel', closePanel),
          ]),
        ]),
        h,
      );
    });
  }

  Widget structureDesign(double w, double h) {
    final Json doc = pack.read(path);
    final _JigsawState ui = jigUI;
    final JigGraph graph = ui.prepare(pack, path);
    return autoPlan(
      doc,
      splitView(
        w,
        h,
        ui.tab == 'Placement'
            ? structurePlacements(h)
            : structureScene(h, doc, tools: <Widget>[action('Structure templates', createKit)]),
        jigStructure(doc, graph),
        width: 352,
        keepScene: modelWindows.containsKey(modelKey),
      ),
    );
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
          jigLink(
            'jigsaw-pools/$start.json',
            title: 'Edit start pool',
            before: 'Edit pool   ',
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
        hint('${counted(files.length, 'resource')} from ${nameOf('jigsaw-pools/$start.json').title}'),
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
                'New ${typeNoun(type)}',
                () => newResource(type: type),
                icon: ArcaneIcon.plus,
              ),
            ],
          ),
          for (final file in members.where((f) => f.startsWith('$type/')))
            jigLink(file),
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
      'Place ${nameOf(path).title}',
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
      final item = owner.child('structures').child(n, prefix: '${nameOf(file).title} ${n + 1}');
      final kind = item.get(
            'distribution',
            IrisStructurePlacement.distribution,
          ),
          anchor = '${item.get('anchor', IrisStructurePlacement.anchor)}';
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

  Widget poolDesign(double w, double h) {
    final Json doc = pack.read(path);
    final _JigsawState ui = jigUI;
    ui.prepare(pack, path);
    final _Fields root = _Fields(this, doc);
    final List<dynamic> entries = poolEntries(doc);
    ui.member = ui.member.clamp(0, math.max(0, entries.length - 1));
    final _Fields member = root.child('pieces').child(ui.member, prefix: 'Member ${ui.member + 1}');
    final Object? value = member.object;
    final String fallback = '${doc['fallback'] ?? IrisJigsawPool.fallback}';
    final inspector = stack([
      group('Fallback'),
      root.reference('fallback', 'jigsaw-pools'),
      root.toggle('mandatoryFallback', IrisJigsawPool.mandatoryFallback),
      if (fallback == loadKey(path))
        hint('A pool cannot fall back to itself.')
      else if (fallback.isNotEmpty)
        jigLink('jigsaw-pools/$fallback.json', title: 'Inspect fallback')
      else if (doc['mandatoryFallback'] == true)
        hint('Choose a fallback pool with a terminal piece.'),
      if (value is Json) ...[
        rule(),
        group('Member ${ui.member + 1}'),
        if (member.get('empty') == true)
          hint('Empty end')
        else ...[
          member.reference('piece', 'jigsaw-pieces', optional: false),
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
    return splitView(
      w,
      h,
      poolScene(
        h,
        doc,
        tools: <Widget>[action('Structure templates', createKit)],
        add: <Widget>[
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
        repair: () => root.open('pieces'),
      ),
      inspector,
    );
  }

  Widget pieceDesign(double w, double h) {
    final Json doc = pack.read(path);
    final _JigsawState ui = jigUI;
    final JigGraph graph = ui.prepare(pack, path);
    final _Fields root = _Fields(this, doc);
    final JigPiece part = graph.piece(loadKey(path))!;
    final List<JigSocket> sockets = part.sockets;
    final JigSocket? selected = shownSocket(part);
    final GridPoint size = part.size;
    void add() {
      final used = sockets.map((c) => c.face).toSet();
      final face =
          [
            for (int i = 0; i < 6; i++)
              if (!used.contains(i)) i,
          ].firstOrNull ??
          0;
      final pool = selected?.pool ?? index.firstKey('jigsaw-pools') ?? '';
      selectSocket(sockets.length);
      root.append(
        'connectors',
        jigsawSocket(size.x, size.y, size.z, face, pool),
      );
    }

    bool move(double u, double v) {
      if (!ui.move || selected == null) return false;
      final (int x, int z) = part.projection.point(u, v);
      final GridPoint next = (x: x, y: selected.position.y, z: z);
      if (!size.contains(next)) return true;
      root.child('connectors').child(selected.index).set('position', next.json);
      setState(() => ui.move = false);
      return true;
    }

    final panel = stack([
      jigTabs(
        ['Connector', 'Matches', 'Piece', 'Rules'],
        ui.details,
        (s) => ui.details = s,
      ),
      if (ui.details == 'Piece') ...[
        root.text('displayName'),
        fileRow(
          'Fixed object',
          part.object.isEmpty ? '' : 'objects/${part.object}.iob',
          index.byType['objects'] ?? const <String>[],
          (String file) => root.set('object', loadKey(file)),
        ),
        bar([
          action(
            importName('objects'),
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
        hint(part.object.isEmpty ? 'No object' : 'No connectors'),
        action('Piece settings', () => setState(() => ui.details = 'Piece')),
      ] else if (ui.details == 'Matches') ...[
        jigMatches(graph, part, selected),
      ] else
        jigConnector(root, part, selected),
    ], gap: 6);
    return splitView(
      w,
      h,
      pieceScene(
        w,
        h,
        part,
        tools: <Widget>[action('Structure templates', createKit)],
        planTools: <Widget>[
          tool('Move on grid', () => setState(() => ui.move = !ui.move), active: ui.move),
        ],
        add: tool('Add connector', size == origin ? null : add, icon: ArcaneIcon.plus),
        place: move,
      ),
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

}
