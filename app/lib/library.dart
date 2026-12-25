part of 'studio.dart';

/// The model a block shows. Equal ones look the same.
class _BlockFace {
  final Atlas atlas;
  final String id;
  final Map<String, String> states;
  final bool known;
  const _BlockFace(this.atlas, this.id, this.states, {required this.known});

  Object get _looks => (atlas, id, '$states', known);
  @override
  bool operator ==(Object other) => other is _BlockFace && other._looks == _looks;
  @override
  int get hashCode => _looks.hashCode;
}

extension _Library on _Studio {
  void openProject(bool folder) {
    if (host.folders case final FolderLinks folders? when folder) {
      openFolder(folders);
    } else {
      _openCopy(folder);
    }
  }

  void _openCopy(bool folder) => run(() async {
    sketches.prepare();
    SketchJob<Parcel?>? survey;
    // A browser shows its file picker only while the click is handled.
    final Future<Pack?> chosen = host.open(
      folder: folder,
      early: (Pack documents) => assets.editor().then<void>((_) {
        survey = sketches.survey(documents, assets.schemas)..result.ignore();
      }).ignore(),
    );
    assets.editor().ignore();
    final Pack? input = await chosen;
    if (input != null) await openPack(input, () => survey);
  });

  /// [early] is the survey that a host with the documents already started.
  Future<void> openPack(Pack input, [SketchJob<Parcel?>? Function()? early]) async {
    await preparePack(input, early);
    if (mounted) load(input);
  }

  /// Everything [load] needs, so that it does not hold up the page.
  Future<void> preparePack(Pack input, [SketchJob<Parcel?>? Function()? early]) async {
    unawaited(assets.media());
    final Future<void> shapes = assets.shapes()..ignore();
    await assets.editor();
    await inspector.prepare(input, early?.call() ?? sketches.survey(input, assets.schemas));
    await nextTurn();
    await shapes;
    await nextTurn();
  }

  void selectTemplate(Foundation type) {
    templateIndex = type.index;
    galleryRegion = -2;
    galleryBiome = 0;
    gallery.select(0);
    wholeSample = true;
    regionError = '';
    if (regionLoading == type) return;
    regionLoading = null;
    regionRequest++;
  }

  /// Replaces the picture of [type] with the region it shows.
  Future<void> loadRegion(Foundation type) async {
    if (galleryArea?.$1 == type || regionLoading == type) return;
    final int request = ++regionRequest;
    setState(() {
      regionLoading = type;
      regionError = '';
    });
    try {
      // Without a short wait the region is painted twice.
      final Future<void> images = assets.media().timeout(const Duration(seconds: 3), onTimeout: () {});
      final Future<void> shapes = assets.shapes()..ignore();
      final RegionVolume area = await host.sampleVolume(type.name);
      if (area.chunks != 32) throw const FormatException('Expected an MCA region');
      await shapes;
      await images;
      if (!mounted || request != regionRequest) return;
      setState(() => galleryArea = (type, area));
    } catch (_) {
      if (mounted && request == regionRequest) {
        setState(() => regionError = AssetsUnavailable.text);
      }
    } finally {
      if (mounted && request == regionRequest) setState(() => regionLoading = null);
    }
  }

  Widget templateRegion(Foundation type, double height) {
    final (Foundation, RegionVolume)? loaded = galleryArea;
    final RegionVolume? area = loaded?.$1 == type ? loaded!.$2 : null;
    return regionalView(
      area ?? blankRegions.putIfAbsent(type, () => type.blankRegion),
      height,
      1337,
      type.name,
      key: ValueKey(type),
      level: type.entry.cut,
      example: true,
      still: area == null
          ? (name: type.name, wake: () => unawaited(loadRegion(type)), failed: assetsFailed)
          : null,
    );
  }

  List<Widget> regionStatus(Foundation type) => <Widget>[
    if (regionLoading == type) hint('Loading region…'),
    if (regionError.isNotEmpty) bar(<Widget>[hint(regionError), ?reloadTool()]),
  ];

  Widget? reloadTool() => switch (host.reload) {
    final void Function() reload? => tool('Reload', reload),
    null => null,
  };

  Pack examplePack(Foundation type) {
    if (galleryPack?.$1 != type) {
      final Creation example = Creation(type, catalog: widget.catalog)
        ..key = 'preview'
        ..name = type.title;
      galleryPack = (type, example.build());
    }
    return galleryPack!.$2;
  }

  Widget _terrainSketch(Foundation type, double height) => _Loaded(
    'Loading terrain…',
    height,
    () {
      unawaited(assets.media());
      return Future.wait(<Future<void>>[assets.landscapes(), assets.shapes()]);
    },
    () {
      final Creation draft = Creation(type, catalog: widget.catalog);
      return stack(<Widget>[
        picture(
          thumbnails.putIfAbsent(type, () => landscape.diagram(draft)),
          alt: '${type.title} terrain sketch',
          height: height,
          fillWidth: true,
        ),
        bar(<Widget>[
          blockIcon(draft.surface, 26),
          label(words(draft.surface)),
          blockIcon(draft.rock, 26),
          label(words(draft.rock)),
        ]),
        hint(
          'Terrain sketch   /   Y ${draft.floor} to ${draft.ceiling - 1}   /   Sea Y ${draft.sea}',
        ),
      ], gap: 9);
    },
    reload: host.reload,
    key: ValueKey(('terrain', type)),
  );

  Widget _habitat(Foundation type, int index, double height) => _Loaded(
    'Loading biomes…',
    height,
    () async {
      await assets.landscapes();
      await assets.project();
    },
    () {
      final Creation draft = Creation(type, catalog: widget.catalog);
      final Habitat region = draft.selectedHabitats.elementAt(index);
      final String key = region.keys[galleryBiome];
      return stack(<Widget>[
        _ResourcePreview(this, examplePack(type), 'biomes/$key.json', draft.seed,
            height, false, embedded: true, key: ValueKey((type,key))),
        bar(<Widget>[
          for (final (int i, String name) in region.land.indexed)
            tool(
              name.replaceFirst('Underworld ', ''),
              () => setState(() => galleryBiome = i),
              active: galleryBiome == i,
              tab: true,
              tip: region.keys[i],
            ),
        ], gap: 3),
        hint('Coast   /   ${region.coast.join("   ·   ")}'),
        if (draft.caves)
          hint('Underground   /   ${region.caves.join("   ·   ")}'),
      ], gap: 9);
    },
    reload: host.reload,
    key: ValueKey(('habitat', type)),
  );

  Widget _place(Foundation type, double height) => _Loaded(
    'Loading location…',
    height,
    () {
      unawaited(assets.media());
      return Future.wait(<Future<void>>[assets.samples(type), assets.shapes()]);
    },
    () => chunkView(
      gallery.load(assets.sampled(type)!),
      height,
      type.name,
      level: type.entry.cut,
      example: true,
    ),
    reload: host.reload,
    key: ValueKey(('place', type)),
  );

  Widget welcome(double w, double h) {
    final side = w >= 800 ? paneWidth('Projects',232,202,w-556) : 0.0;
    final usable=w-side;
    final wide=side > 0 && usable >= 698;
    final templatesWidth=paneWidth('Foundations',284,230,usable-418);
    final chosen = Foundation.values[templateIndex];
    final Map<String, String> drafts = draftNames(recent);
    final recentList = stack([
      group('Project'),
      rowItem(
        'Create dimension',
        () => start(Foundation.blank),
        leading: ArcaneIcon.plus(size: IconSize.sm),
      ),
      rowItem(
        'Open folder',
        busy ? null : () => openProject(true),
        leading: ArcaneIcon.folderOpen(size: IconSize.sm),
      ),
      rowItem(
        'Open ZIP',
        busy ? null : () => openProject(false),
        leading: ArcaneIcon.archive(size: IconSize.sm),
        tip: 'Open an Iris pack ZIP or compiled .iris file',
      ),
      rowItem(
        'Connect to server',
        busy ? null : connect,
        leading: ArcaneIcon.link(size: IconSize.sm),
      ),
      rule(),
      group('Library'),
      rowItem(
        'My templates',
        () => templateLibrary(),
        leading: ArcaneIcon.copy(size: IconSize.sm),
      ),
      rowItem('Browse blocks', () => run(() async {
        unawaited(assets.media());
        await Future.wait(<Future<void>>[assets.shapes(), assets.editor()]);
        if (mounted) browse((_) {});
      }), leading: art('palettes')),
      rule(),
      if (side > 0 || recent.isNotEmpty) group('Recent projects'),
      if (side > 0 && recent.isEmpty)
        inset(hint('New drafts appear here.'), x: 8, y: 3),
      for (final e in recent.entries.toList().reversed)
        Row(
          children: [
            Expanded(
              child: _Press(
                '${drafts[e.key]}  ·  ${e.value.split('  ·  ').last}',
                busy
                    ? null
                    : () => run(() => reopenDraft(e.key)),
                fill: true,
                height: 48,
                padding: 8,
                child: stack([
                  label(drafts[e.key]!),
                  label(e.value.split('  ·  ').last, muted: true, size: 11),
                ], gap: 2),
              ),
            ),
            tool(
              'Duplicate ${drafts[e.key]}',
              busy
                  ? null
                  : () => run(() async {
                      sketches.prepare();
                      final Pack copy = (await storedDraft(e.key)).pack;
                      if (mounted) load(copy);
                    }),
              icon: ArcaneIcon.copy,
            ),
          ],
        ),
    ], gap: 2);
    Widget templates() => stack([
      group('Start from a template'),
      for (final (i, type) in Foundation.values.indexed)
        _Press(
          type.title,
          () => setState(() {
            selectTemplate(type);
          }),
          fill: true,
          height: 52,
          padding: 8,
          active: templateIndex == i,
          child: Row(
            spacing: 9,
            children: [
              Still(
                'templates',
                '${type.title} sample',
                width: 46,
                height: 46,
                index: i,
                count: Foundation.values.length,
                failed: assetsFailed,
              ).widget(),
              Expanded(
                child: stack([
                  label(type.title, bold: templateIndex == i),
                  label(type.summary, size: 12, muted: true),
                ], gap: 3),
              ),
            ],
          ),
        ),
    ], gap: 2);
    final GalleryEntry entry = chosen.entry;
    final bool sampled = galleryRegion == -2;
    final previewHeight = math.max(214.0, h - 300);
    Widget preview() => stack([
      bar([
        label(chosen.title, size: 18, bold: true, wrap: true),
        _Press(
          'Use ${chosen.title}',
          () => start(chosen),
          outlined: true,
          height: 32,
          padding: 12,
          tip: 'Open the dimension wizard with ${chosen.title} selected',
          child: Row(mainAxisSize: MainAxisSize.min, spacing: 8, children: [
            label('Use template', bold: true),
            ArcaneIcon.arrowRight(size: IconSize.sm),
          ]),
        ),
      ], gap: 14),
      if (entry.habitats.isNotEmpty)
        Tooltip(
          message: 'Includes selected resources from IrisDimensions/${entry.edition}. Available offline.',
          child: hint('IrisDimensions/${entry.edition}   ·   ${entry.counts}'),
        )
      else hint(chosen.summary),
      bar([
        tool(
          'Iris samples',
          () => setState(() => galleryRegion = -2),
          padding: 5,
          active: sampled,
          tab: true,
        ),
        tool(
          'Terrain',
          () => setState(() => galleryRegion = -1),
          padding: 5,
          active: galleryRegion == -1,
          tab: true,
        ),
        for (final (int i, (String name, int color)) in entry.habitats.indexed)
          _Press(
            name,
            () => setState(() {
              galleryRegion = i;
              galleryBiome = 0;
            }),
            active: galleryRegion == i,
            tab: true,
            padding: 5,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 6,
              children: [swatch(color, 9), label(name)],
            ),
          ),
      ], gap: 2),
      if (galleryRegion == -1)
        _terrainSketch(chosen, (h * .43).clamp(190, 490))
      else if (!sampled)
        _habitat(chosen, galleryRegion, previewHeight)
      else ...[
        if (wholeSample) templateRegion(chosen, previewHeight) else _place(chosen, previewHeight),
        rule(),
        bar([
          tool(
            'Region 32 × 32',
            () => setState(() => wholeSample = true),
            active: wholeSample,
          ),
          for (int i = 0; i < entry.places; i++)
            _Press(
              'Location ${i + 1}',
              () => setState(() {
                wholeSample = false;
                gallery.select(i);
              }),
              active: !wholeSample && gallery.location == i,
              height: 48,
              padding: 4,
              child: Still(
                '${chosen.name}-places',
                'Location ${i + 1}',
                width: 42,
                height: 42,
                index: i,
                count: entry.places,
                failed: assetsFailed,
              ).widget(),
            ),
        ], gap: 3),
        if (wholeSample) ...regionStatus(chosen),
      ],
    ], gap: 9);
    Widget home() => scroll(
      inset(
        wide
            ? preview()
            : stack([
                if (side == 0) recentList,
                scroll(
                  templates(),
                  (h * .32).clamp(180, 310),
                  id: 'foundations',
                ),
                preview(),
              ]),
        x: side > 0 ? 18 : 12,
        y: wide ? 12 : 6,
      ),
      h,
      id: 'home',
    );
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (side > 0) ...[
          SizedBox(width: side-6, child: boxColumn(recentList, h, dividerRight: true)),
          paneDivider('Projects',side,h,202,w-556,left:true),
        ],
        if (wide) ...[
          SizedBox(
            width: templatesWidth-6,
            child: later(() => boxColumn(templates(), h, dividerRight: true, id: 'foundations')),
          ),
          paneDivider('Foundations',templatesWidth,h,230,usable-418,left:true),
        ],
        Expanded(child: wide ? later(home) : home()),
      ],
    );
  }

  String normalizeBlock(String value) =>
      value.split('[').first.replaceFirst('minecraft:', '');
  BlockAppearance appearance(String key, [Map<String, String>? data]) =>
      resolveBlock(history == null ? null : pack, key, data);

  bool packBlock(String id) =>
      history != null && pack.files.containsKey('blocks/$id.json');

  /// Without a namespace only a block of the pack has its name.
  String blockId(String value) {
    final String id = value.split('[').first;
    return id.contains(':') || packBlock(id) ? id : 'minecraft:$id';
  }

  /// The namespace tells a block of Minecraft from the one that replaces it.
  String blockName(String value) {
    final String id = value.split('[').first;
    if (packBlock(id)) return nameOf('blocks/$id.json').full;
    return packBlock(normalizeBlock(id)) ? id : normalizeBlock(id);
  }

  /// The wizard only takes blocks that every server has.
  Choices get blockCatalog => draft != null
      ? widget.schemas.values.vanillaBlocks
      : history == null
      ? widget.schemas.values.registry('block')
      : widget.schemas.values.palette(index);

  String stateSuffix(Map<String, String> properties) => properties.isEmpty
      ? ''
      : '[${properties.entries.map((p) => "${p.key}=${p.value}").join(",")}]';
  Widget blockIcon(String key, double size, [Map<String, String>? data]) =>
      faceIcon(blockFace(key, data), size);

  _BlockFace blockFace(String key, [Map<String, String>? data]) {
    final model = appearance(key, data);
    final id = normalizeBlock(model.id);
    return _BlockFace(widget.atlas, id, model.states, known: !model.cyclic && widget.atlas.knows(id));
  }

  Widget faceIcon(_BlockFace face, double size) {
    if (!face.known) {
      return SizedBox(
        width: size,
        height: size,
        child: Center(child: ArcaneIcon.box(size: IconSize.sm)),
      );
    }
    return blockPicture(face.id, size, face.states, face.id);
  }

  Widget blockPicture(String id, double size, Map<String, String> states, String alt) => _Drawn(
    (widget.atlas, id, '$states'),
    widget.atlas.drawnIcon(id, states),
    () => widget.atlas.icon(id, states),
    alt: alt,
    width: size,
    height: size,
  );

  void inspectBlock(String key) {
    browse((_) {}, key, inlineStates(key));
    choose = null;
    inspecting = true;
    choose = (_) {};
  }

  void pickState(Map<String, Set<String>> props) => pickChoice(
    'State name',
    '',
    Choices.values({...props.keys, ...state.keys}, open: true),
    (String name) => pickChoice(
      'State value',
      state[name] ?? '',
      Choices.values({...?props[name]}, open: true),
      (String value) => setState(() => state[name] = value),
    ),
  );

  Widget blocks(double w, double h) {
    final int local = history == null ? 0 : index.targets('blocks').length;
    final Choices catalog = blockCatalog;
    final List<String> matches = <String>[
      for (final Choice block in catalog.match(blockQuery))
        if (!packBlocksOnly || block.file != null) block.key,
    ];
    if (matches.remove(blockQuery)) matches.insert(0, blockQuery);
    final model = appearance(selectedBlock);
    final props = widget.schemas.values.states(model.id);
    final browseOnly = inspecting || draft == null && history == null;
    void back() => setState(() {
      inspecting = false;
      choose = null;
      message = '';
    });
    final side = w >= 800 ? paneWidth('Block state',306,278,w-460) : 0.0;
    final width = w - side;
    final count = math.max(1, ((width - 46) / 113).floor());
    final size = (width - 48 - (count - 1) * 6) / count;
    final selection = stack([
      Row(
        spacing: 8,
        children: [
          blockIcon(selectedBlock, 68, state),
          Expanded(
            child: stack([
              label(words(blockName(selectedBlock)), bold: true, wrap: true),
              label(
                '${packBlock(selectedBlock) ? 'Pack block' : selectedBlock}${stateSuffix(state)}',
                mono: !packBlock(selectedBlock),
                muted: true,
                size: 11,
                wrap: true,
                selectable: true,
              ),
            ], gap: 5),
          ),
        ],
      ),
      if (!browseOnly)
        bar([
          action('Use block', () {
            final callback = choose!;
            back();
            callback(selectedBlock);
          }, primary: true),
          if (state.isNotEmpty)
            action('Reset states', () => setState(state.clear)),
        ]),
      if (model.cyclic)
        hint(
          'Circular block reference. Choose another base block.',
        )
      else if (packBlock(selectedBlock))
        label('Inherits ${model.key}', wrap: true, muted: true),
      if (!model.cyclic &&
          !widget.atlas.blocks.contains(normalizeBlock(model.id)))
        hint('No visible preview model for this block.'),
      if (editState) ...[
        inset(label('Block states', size: 13, bold: true), x: 0, y: 6),
        if (props.isEmpty && state.isEmpty)
          hint('This block has no listed states.'),
        for (final key in {...props.keys, ...state.keys})
          stack([
            label(key, bold: true, mono: true, size: 12),
            bar([
              for (final value in <String>{
                'Default',
                ...?props[key],
                if (state[key] != null) state[key]!,
              })
                tool(
                  value,
                  () => setState(() {
                    if (value == 'Default') {
                      state.remove(key);
                    } else {
                      state[key] = value;
                    }
                  }),
                  active: (state[key] ?? 'Default') == value,
                  padding: 6,
                  height: 24,
                ),
            ], gap: 2),
          ], gap: 4),
        if (history != null && !browseOnly) ...[
          bar([action('Set state', () => pickState(props))]),
        ],
      ],
    ]);
    const pageSize = 48;
    final top = bar([
      tool('Back', back),
      heading(widget.atlas.sourceLabel),
      label(counted(matches.length, 'block'), size: 12, muted: true),
      if (local > 0)
        tool(
          'Pack blocks ($local)',
          () => setState(() {
            packBlocksOnly = !packBlocksOnly;
            page = 0;
          }),
          active: packBlocksOnly,
        ),
    ]);
    final results = stack([
      top,
      TextInput(
        label: 'Find a block',
        autofocus: true,
        value: blockQuery,
        size: ComponentSize.sm,
        onChanged: (v) => setState(() {
          blockQuery = v;
          page = 0;
        }),
      ),
      if (matches.isEmpty)
        hint(
          packBlocksOnly
              ? 'No pack blocks match. Turn off Pack blocks to search the full catalog.'
              : 'No block matches this search.',
        ),
      if (history != null &&
          !browseOnly &&
          RegExp(r'^[a-z0-9_.-]+:[a-z0-9_./-]+$').hasMatch(blockQuery) &&
          catalog.find(blockQuery) == null)
        bar([
          action(
            'Select $blockQuery',
            () => setState(() {
              selectedBlock = blockQuery;
              state.clear();
            }),
          ),
        ]),
      if (side == 0) selection,
      if (matches.length > pageSize)
        bar([
          tool('Previous', page == 0 ? null : () => setState(() => page--)),
          hint('${page + 1} / ${(matches.length / pageSize).ceil()}'),
          tool(
            'Next',
            (page + 1) * pageSize >= matches.length
                ? null
                : () => setState(() => page++),
          ),
        ]),
      bar([
        for (final id in matches.skip(page * pageSize).take(pageSize))
          SizedBox(
            width: size,
            child: _Press(
              blockName(id),
              () => setState(() {
                if (selectedBlock != id) state.clear();
                selectedBlock = id;
              }),
              active: selectedBlock == id,
              fill: true,
              padding: 3,
              height: 99,
              child: stack([
                Center(child: blockIcon(id, 50)),
                Text(
                  blockName(id).replaceAll('_', ' '),
                  textAlign: TextAlign.center,
                  size: FontSize.sm,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  selectable: false,
                ),
              ], gap: 2),
            ),
          ),
      ]),
    ]);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: scroll(inset(results, x: 18, y: 10), h, id: 'blocks-$page'),
        ),
        if (side > 0) ...[
          paneDivider('Block state',side,h,278,w-460),
          SizedBox(
            width: side-6,
            child: boxColumn(inset(selection, x: 8), h, dividerLeft: true),
          ),
        ],
      ],
    );
  }
}
