part of 'studio.dart';

class _WaterState {
  String tab = 'Climate', file = '', view = 'Channel';
  int tier = 1, revision = 0;
  final via = <String, String>{};
  Object? key, modelKey;
  Model? model;
  Pixels Function()? frame;
  _FieldArea? area;
  (int, int)? measuredRegion;
  Pack? _source;
  Pack get source => _source!;
  late final terrain = _DraftTerrain();
  bool fluidsOnly = false;

  /// The biome of the cave room. Empty shows it in bare stone.
  String? roomBiome;
  bool get underground => view == 'Region caves';
  bool get volume => view == '3D' || underground;
  String get imageName => '${source.key}-${underground ? "cave-fluids" : "water"}.png';
  bool get room => view == 'Cave room';
  bool get material => view == 'Channel' || view == 'Pond' || room;
  PreviewLink? link;
  late final cameras = <String, SliceCamera>{};
  WaterPolicy? resolved;
  _FieldArea currentArea(int cx, int cz) => area ??= (
    x: (cx - cx % 32) * 16 + 256,
    z: (cz - cz % 32) * 16 + 256,
    span: 512,
  );

  /// Shows what [tab] sets.
  void look(String tab) {
    if (tab == 'Ponds') {
      view = 'Pond';
    } else if (tab == 'Caves' || _caveWaterTabs.contains(tab)) {
      view = 'Cave room';
    } else if (tab == 'Channels' || room) {
      view = 'Channel';
    }
  }

  void prepare(_Studio app, String target) {
    if (file != target) {
      file = target;
      roomBiome = null;
      final bool cave = app.index.caveBiomes.contains(file);
      if (cave && !_caveWaterTabs.contains(tab)) {
        tab = _caveWaterTabs.first;
      } else if (!cave && !file.startsWith('dimensions/')) {
        tab = 'Policy';
      }
      if (material) look(tab);
    }
    final next = (app.pack, file, app.seed, jsonEncode(via));
    if (key == next && _source != null) return;
    if (volume) frame = null;
    key = next;
    resolved = WaterPolicy(app.index, file, via);
    final root = resolved!.path.last;
    _source = root.startsWith('dimensions/') && root != app.pack.dimension
        ? terrainSource(app.pack, root)
        : app.pack;
  }
}

extension _WaterEditor on _Studio {
  void waterTemplate(_Fields hydro) {
    pickChoice(
      'Water templates',
      '',
      Choices.of([
        for (final e in waterTemplates.entries)
          Choice(e.key, e.value.keys.map(words).join(' · ')),
      ]),
      (name) {
        hydro.update((h) => applyWaterTemplate(h, name));
        setState(() {
          final ui = waterUI;
          ui.tab = switch (name) {
            'Lake country' || 'Oases' => 'Ponds',
            'Underground river' || 'Sinking rivers' => 'Caves',
            'Tidal caves' => 'Coasts',
            _ => 'Channels',
          };
          if (ui.material) ui.look(ui.tab);
          if (ui.tab == 'Channels') {
            final tiers = waterRows(
              objectOrEmpty(pack.read(hydro.file)['hydrology']),
              'tiers',
            );
            ui.tier = tiers
                .indexWhere(
                  (t) =>
                      t['name'] ==
                      switch (name) {
                        'Mountain stream' => 'stream',
                        'Winding river' => 'river',
                        _ => 'major',
                      },
                )
                .clamp(0, math.max(0, tiers.length - 1));
          }
        });
      },
    );
  }

  void sampleWater(_WaterState ui) {
    setState(() {
      ui.view = 'Map';
      ui.link = previewLink?.supportsMaps == true ? previewLink : null;
      ui.revision++;
    });
  }

  Widget waterScene(_WaterState ui, double height) {
    final policy = ui.resolved!;
    final dim = policy.path.last.startsWith('dimensions/')
        ? policy.path.last
        : pack.dimension;
    final data = objectOrEmpty(pack.read(dim)['hydrology']);
    if (ui.volume) {
      final area = ui.currentArea(cx, cz);
      return _DraftWorld(
        this, ui.source, seed, (area.x / 512).floor(), (area.z / 512).floor(),
        host.hasEngine && !ui.underground ? terrainRoofCut(ui.source) : null,
        cavities: ui.underground,
        height: height,
        water: ui,
        detached: waterWindows.containsValue(ui),
        key: ValueKey((ui.file, dim)),
      );
    }
    if (ui.room) {
      return scene(
        _CaveRoom(
          this,
          ui.source,
          caveRoomHome(ui),
          seed,
          height,
          'Cave room of ${loadKey(ui.file)}',
          camera: 'room/${ui.file}',
          capture: (Pixels Function() frame) => ui.frame = frame,
          key: ValueKey<String>('room/${ui.file}'),
        ),
        height,
      );
    }
    if (ui.view == 'Map') {
      final link = dim == pack.dimension && previewLink == ui.link ? ui.link : null;
      final size = link == null ? 512 : 384;
      final area = ui.currentArea(cx, cz);
      return _DraftField(
        this,
        ui.source,
        seed,
        height,
        MapRequest(
          'RIVER',
          x: area.x,
          z: area.z,
          size: size,
          scale: (area.span / size).clamp(.25, 16.0),
          borders: false,
          shading: shading,
        ),
        editor: ui,
        revision: ui.revision,
        link: link,
        key: ValueKey(ui.file),
      );
    }
    final tiers = waterRows(data, 'tiers');
    ui.tier = ui.tier.clamp(0, math.max(0, tiers.length - 1));
    final tier = tiers.isEmpty ? riverTiers.first : tiers[ui.tier];
    final pond = ui.view == 'Pond';
    final key = (ui.key, ui.tier, pond);
    if (ui.modelKey != key) {
      ui.model = waterSection(
        ui.source,
        data,
        policy.values,
        tier,
        seed,
        pond: pond,
      );
      ui.modelKey = key;
    }
    final mode = ui.view;
    return scene(
      _TerrainView(
        key: ValueKey((ui.file, mode)),
        model: ui.model,
        savedCamera: ui.cameras[mode],
        saveCamera: (value) => ui.cameras[mode] = value,
        atlas: widget.atlas,
        height: height,
        caption: 'Water section',
        example: false,
        minimal: true,
        capture: (frame) => ui.frame = frame,
        save: (bytes) => run(() async {
          await host.save('${pack.key}-water.png', bytes);
        }),
      ),
      height,
    );
  }

  Widget detachedWater(String key, double height) {
    final ui = waterWindows[key]!;
    final available = pack.files.containsKey(ui.file);
    if (available) ui.prepare(this, ui.file);
    final map = ui.view == 'Map';
    return stack([
      Container(
        height: 34,
        color: paint.panel,
        padding: const EdgeInsets.symmetric(horizontal: 6),
        child: Row(
          children: [
            Expanded(
              child: label(
                '${loadKey(ui.file)}  /  ${ui.view}',
                bold: true,
                size: 12,
              ),
            ),
            tool('Dock Preview', () => dock(key), icon: ArcaneIcon.panelRight),
          ],
        ),
      ),
      if (!available)
        hint('This resource is missing from the draft.')
      else if (height > 140)
        if (map)
          scroll(
            waterScene(ui, math.max(96, height - 150)),
            height - 35,
            id: key,
          )
        else
          waterScene(ui, height - 35),
    ], gap: 0);
  }

  void editWaterAt(String file) {
    if (view == 'Rivers') {
      final ui = waterWindows['Hydrology/$file'] ?? waterUI;
      if (ui.file == file || !waterWindows.containsValue(ui)) {
        ui.area = (x: mapX, z: mapZ, span: mapScale * 512);
      }
    }
    openTool('Hydrology');
    selectToolFile(file);
  }

  Widget waterDesigner(double w, double h, Json doc) {
    final detached = waterWindows['Hydrology/$path'];
    if (detached != null) {
      waterUI = detached;
    } else if (waterWindows.containsValue(waterUI)) {
      waterUI = _WaterState();
    }
    final ui = waterUI;
    ui.prepare(this, path);
    final policy = ui.resolved!;
    final dim = policy.path.last.startsWith('dimensions/')
        ? policy.path.last
        : pack.dimension;
    final linked = dim == path ? doc : pack.read(dim);
    final data = objectOrEmpty(linked['hydrology']);
    final hydro = _Fields(this, linked, file: dim).child('hydrology');
    final tiers = waterRows(data, 'tiers');
    ui.tier = ui.tier.clamp(0, math.max(0, tiers.length - 1));
    final tier = tiers.isEmpty ? riverTiers.first : tiers[ui.tier];
    final pond = ui.view == 'Pond';
    final issues = <String>[
      ...waterIssues(data, policy.values),
      ?inletFloorProblem(data, WorldHeight.read(linked, pack))?.message,
    ];
    final isDim = fileType == 'dimensions';
    void select(String name) => setState(() {
      ui.tab = name;
      if (ui.material) ui.look(name);
    });
    final tabs = isDim
        ? [
            'Climate',
            'Channels',
            'Ponds',
            'Coasts',
            'Caves',
            ..._caveWaterTabs,
            'Fluids',
            'Policy',
          ]
        : ['Policy', ..._caveWaterTabs];
    final actions = stack([
      previewToolbar(
        [
          if (isDim) action('Water templates', () => waterTemplate(hydro)),
          if (!isDim) action('Dimension water', () => selectToolFile(dim)),
          if (dim == pack.dimension) action('Rivers map', () {
            if (!ui.material && ui.area != null) {
              mapX = ui.area!.x;
              mapZ = ui.area!.z;
              mapScale = (ui.area!.span / 512).clamp(.25, 16.0);
            }
            showView('Rivers');
          }),
          if (dim == pack.dimension && previewLink?.supportsMaps == true)
            action('Sample water', () => sampleWater(ui)),
        ],
        available: dim == pack.dimension,
        maps: true,
      ),
      bar([
        for (final name in ['Channel', 'Pond', 'Cave room', 'Map', '3D', 'Region caves'])
          tool(
            name,
            () => setState(() {
              if (ui.view == name) return;
              if (name == '3D' || name == 'Region caves') {
                final (x, z) = ui.measuredRegion ?? (
                  ((ui.area?.x ?? cx * 16) / 512).floor(),
                  ((ui.area?.z ?? cz * 16) / 512).floor(),
                );
                ui.area = (x: x * 512 + 256, z: z * 512 + 256, span: 512);
              }
              ui.frame = null;
              ui.measuredRegion = null;
              ui.view = name;
            }),
            tip: switch (name) {
              '3D' => 'Preview terrain at the selection or map center',
              'Region caves' => 'Inspect enclosed water and lava in this region',
              _ => name,
            },
            active: ui.view == name,
            tab: true,
          ),
        if (ui.underground)
          tool(
            'Fluids only',
            () => setState(() {
              ui.fluidsOnly = !ui.fluidsOnly;
              ui.frame = null;
            }),
            icon: ArcaneIcon.waves,
            active: ui.fluidsOnly,
            tip: ui.fluidsOnly ? 'Show cave openings' : 'Hide dry openings to isolate water and lava',
          ),
        if (ui.view == 'Map')
          tool(
            'Fit current region',
            () => setState(() {
              final area = ui.area;
              final (rx, rz) = ui.measuredRegion ?? (
                ((area?.x ?? mapX) / 512).floor(),
                ((area?.z ?? mapZ) / 512).floor(),
              );
              ui.measuredRegion = null;
              ui.area = (x: rx * 512 + 256, z: rz * 512 + 256, span: 512);
            }),
            icon: ArcaneIcon.focus,
          )
        else
          tool(
            'Save water image',
            () => run(() async {
              final frame = ui.frame;
              if (frame == null) return;
              await host.save(ui.imageName, frame().png());
            }),
            icon: ArcaneIcon.download,
          ),
      ], gap: 3),
      if (!flagOr(data['enabled'], IrisHydrology.enabled))
        bar([
          hint('Hydrology is off in ${loadKey(dim)}.'),
          action(
            'Enable hydrology',
            () => hydro.set('enabled', true),
            primary: true,
          ),
        ]),
      if (viewError.isNotEmpty) hint(viewError),
      if (ui.view == 'Channel' || ui.tab == 'Channels')
        bar([
          for (final (i, row) in tiers.indexed)
            tool(
              '${row["name"] ?? "Tier ${i + 1}"}',
              () => setState(() => ui.tier = i),
              active: i == ui.tier,
            ),
        ]),
    ], gap: 7);
    final scene = inset(
      stack([
        if (detached == null) ...[
          actions,
          waterScene(ui, math.max(190.0, h * .53)),
          if (ui.room)
            if (!ui.file.startsWith('biomes/')) caveRoomRow(ui),
          if (ui.material && !ui.room)
            hint(
              'Material sketch   ·   ${pond ? "Pond" : "${tier["name"] ?? IrisHydrologyTier.name} bank"}   ·   Iris determines the watercourse and depth from terrain.',
            ),
        ],
        for (final issue in issues) hint(issue),
        waterSummary(policy, data),
      ], gap: 7),
    );
    final controls = stack([
      if (detached != null) ...[
        actions,
        waterSummary(policy, data),
        for (final issue in issues) hint(issue),
      ],
      if (!isDim) heading('${words(fileType)}   /   ${loadKey(path)}'),
      bar([
        for (final t in tabs)
          tool(
            t,
            () => select(t),
            active: ui.tab == t,
            tab: true,
            padding: 7,
          ),
      ], gap: 2),
      switch (ui.tab) {
        'Climate' => waterClimate(hydro),
        'Channels' => waterChannels(hydro, tiers),
        'Ponds' => waterPonds(hydro),
        'Coasts' => waterCoasts(hydro),
        'Caves' => waterCaves(hydro, linked),
        'Cave pools' => cavePoolControls(_Fields(this, doc).child('hydrologyPolicy'), caveWater(ui)),
        'Crevasses' => crevasseControls(_Fields(this, doc).child('hydrologyPolicy'), caveWater(ui)),
        'Fluids' => waterFluids(hydro),
        _ => waterPolicy(
          _Fields(this, doc).child('hydrologyPolicy'),
          policy,
          data,
        ),
      },
    ], gap: 8);
    return splitView(
      w,
      h,
      scene,
      controls,
      width: 348,
      id: 'water-$path-${ui.tab}',
    );
  }

  Widget waterSummary(WaterPolicy policy, Json hydro) {
    final climate = objectOrEmpty(hydro['climate']);
    final dry = policy.at(
      numberOr(
        climate['dryRainfall'],
        IrisHydrologyClimate.dryRainfall,
      ).toDouble(),
      hydro,
    );
    final wet = policy.at(1, hydro);
    String range(num a, num b) => a == b
        ? a.toStringAsFixed(2)
        : '${a.toStringAsFixed(2)}–${b.toStringAsFixed(2)}';
    return stack([
      rule(),
      group('Effective policy'),
      bar([
        for (final resource in policy.path.reversed)
          tool(
            resource,
            () => selectToolFile(resource),
            active: resource == path,
          ),
      ]),
      for (final item in policy.parents.entries)
        if (item.value.length > 1)
          enumRow(
            'Parent for ${item.key}',
            policy.viaValue(item.key),
            item.value,
            (file) => setState(() => waterUI.via[item.key] = file),
            title: 'Inside ${loadKey(item.key)}',
          ),
      hint(
        'Rainfall ×${range(dry.rain, wet.rain)}     Pond density ×${range(dry.ponds, wet.ponds)}     Drawdown ${dry.drawdown == wet.drawdown ? dry.drawdown : "${wet.drawdown}–${dry.drawdown}"} blocks',
      ),
      if (!flagOr(hydro['enabled'], IrisHydrology.enabled))
        hint('These settings apply when hydrology is enabled.'),
      if (policy.values['streams'] == 'BLOCK')
        hint(
          'No local stream sources. Channels can still arrive from upstream.',
        ),
      if (policy.values['ponds'] == 'BLOCK')
        hint('This area cannot start a pond or lake.'),
      for (final e in policy.sources.entries)
        Row(
          spacing: 6,
          children: [
            Expanded(child: label(words(e.key), muted: true, size: 12)),
            Expanded(
              child: label(
                policy.values[e.key] is List
                    ? '${policy.values[e.key].length} selected'
                    : '${policy.values[e.key]}',
                size: 12,
              ),
            ),
            Expanded(
              child: rowItem(
                'Source ${e.key}',
                () => selectToolFile(e.value),
                text: e.value,
                height: 24,
              ),
            ),
          ],
        ),
    ], gap: 5);
  }

  Widget waterPolicy(_Fields f, WaterPolicy policy, Json hydro) {
    final v = policy.values, local = objectOrEmpty(f.object);
    Widget inherit(String key, Widget control) {
      return Row(
        spacing: 3,
        children: [
          Expanded(child: control),
          if (local.containsKey(key))
            tool('Inherit $key', () => f.set(key, null), icon: ArcaneIcon.undo2)
          else
            SizedBox(width: 27, child: label('↳', size: 13, muted: true)),
        ],
      );
    }

    final w = f.child('wetness', prefix: 'Wetness');
    final bounds = objectOrEmpty(v['wetness']);
    return stack([
      bar([
        action(
          'Policy templates',
          () => pickChoice(
            'Policy templates',
            '',
            Choices.of([
              for (final e in waterPolicies.entries)
                Choice(e.key, e.value.keys.map(words).join(' · ')),
            ]),
            (s) => f.update((d) => d.addAll(waterPolicies[s]!)),
          ),
        ),
        if (local.isNotEmpty)
          tool('Inherit all', () => mutate((d) => d.remove('hydrologyPolicy'))),
      ]),
      hint(
        'An arrow marks an inherited value. Restore a local setting to follow the parent again.',
      ),
      for (final key in ['rainfall', 'pondDensity'])
        inherit(key, f.number(key, numberOr(v[key], policyDefaults[key] as num))),
      inherit(
        'climateZones',
        f.toggle('climateZones', v['climateZones'] == true),
      ),
      inherit('wetness', group('Wetness bounds')),
      w.number('min', numberOr(bounds['min'], IrisHydrologyWetness.min), title: 'Minimum'),
      w.number('max', numberOr(bounds['max'], IrisHydrologyWetness.max), title: 'Maximum'),
      hint(
        'A local range replaces both parent bounds. Omitted ends use ${plain(IrisHydrologyWetness.min)} and ${plain(IrisHydrologyWetness.max)}.',
      ),
      for (final key in ['streams', 'ponds'])
        inherit(key, f.options(key, '${v[key]}')),
      inherit(
        'fluid',
        waterFluidRow(f, hydro, fallback: v['fluid'] ?? 'Tier or pond'),
      ),
      inherit(
        'shoreBiomeWidth',
        f.number(
          'shoreBiomeWidth',
          numberOr(
            v['shoreBiomeWidth'],
            policyDefaults['shoreBiomeWidth'] as num,
          ),
          title: 'Shore width',
        ),
      ),
      inherit(
        'shoreBiomes',
        f.references(
          'shoreBiomes',
          'biomes',
          allowEmpty: true,
          single: 'shore biome',
        ),
      ),
      inherit('decorators', waterPlantsEditor(f, allowEmpty: true)),
    ], gap: 7);
  }

  Widget waterClimate(_Fields f) {
    final c = f.child('climate', prefix: 'Climate'),
        d = f.child('drainage'),
        b = f.child('deformation');
    return stack([
      f.toggle('enabled', IrisHydrology.enabled, 'Enable hydrology'),
      f.number('density', IrisHydrology.density, title: 'Water density'),
      group('Wet and dry zones'),
      c.toggle('enabled', IrisHydrologyClimate.enabled, 'Climate zones'),
      c.style('style', IrisHydrologyClimate.style, title: 'Climate'),
      c.number('dryness', IrisHydrologyClimate.dryness),
      c.number('transition', IrisHydrologyClimate.transition),
      c.number('dryRainfall', IrisHydrologyClimate.dryRainfall),
      group('Drainage'),
      d.number('breachDepth', IrisHydrologyDrainage.breachDepth),
      d.number('headRelief', IrisHydrologyDrainage.headRelief),
      d.toggle('wetnessThinning', IrisHydrologyDrainage.wetnessThinning),
      d.number('minHeadKeep', IrisHydrologyDrainage.minHeadKeep),
      d.number('fillEpsilon', IrisHydrologyDrainage.fillEpsilon),
      d.number('saturationCatchment', IrisHydrologyDrainage.saturationCatchment, title: 'Flow limit'),
      group('Terrain shaping'),
      b.number('maxFill', IrisHydrologyDeformation.maxFill),
      b.number('bankSlope', IrisHydrologyDeformation.bankSlope),
      b.number('bankSteepFactor', IrisHydrologyDeformation.bankSteepFactor, title: 'Steepness'),
      b.number('bankNoise', IrisHydrologyDeformation.bankNoise),
      b.toggle('caveMask', IrisHydrologyDeformation.caveMask, 'Seal cave roofs below water'),
      f.number('prefetchRings', IrisHydrology.prefetchRings),
      f.toggle('persist', IrisHydrology.persist, 'Keep water plans'),
    ], gap: 7);
  }

  Widget waterFluidRow(
    _Fields field,
    Json hydro, {
    String key = 'fluid',
    required String fallback,
    String? title,
    void Function(String)? onSelect,
  }) {
    final fluids = index.sharedFluids(field.file) ?? activeFluids(hydro);
    if (fluids.isEmpty) {
      return hint('Add a common fluid profile to the dimensions using this resource.');
    }
    final Object? value = field.get(key);
    return choiceRow(
      field.name(key),
      value == null ? null : '$value',
      Choices.values(fluids, open: true),
      onSelect ?? (s) => field.set(key, s),
      title: title ?? words(key),
      placeholder: fallback,
    );
  }

  Widget waterPlantsEditor(_Fields f, {bool allowEmpty = false}) {
    final plants = f.get('decorators');
    return stack([
      group('Water plants'),
      bar([
        action(
          'Add water plant',
          () => pickChoice(
            'Water plants',
            '',
            Choices.of([
              for (final e in waterPlants.entries)
                Choice(e.key, e.value['partOf']),
            ]),
            (s) => addDecorator(f, waterPlants[s]!),
          ),
        ),
        if (allowEmpty) tool('No plants', () => f.set('decorators', [])),
      ]),
      if (plants is List && plants.isEmpty && allowEmpty)
        hint('This policy suppresses the inherited plants.'),
      ...decoratorRows(f, 'Plant'),
    ], gap: 5);
  }

  _Fields waterRow(
    _Fields f,
    String key,
    List<Json> rows,
    int i,
    String prefix,
  ) {
    final dummy = <String, dynamic>{
      ...f.doc,
      'hydrology': {...objectOrEmpty(f.object), key: rows},
    };
    return _Fields(
      this,
      dummy,
      file: f.file,
      trail: ['hydrology', key, i],
      prefix: prefix,
      initialize: (root) {
        final hydro = root.putIfAbsent('hydrology', () => <String, dynamic>{});
        if (hydro is! Json) {
          throw const FormatException('Check hydrology settings.');
        }
        hydro.putIfAbsent(key, () => Schemas.copy(rows));
      },
    );
  }

  Widget waterChannels(_Fields hydro, List<Json> tiers) {
    final ui = waterUI, i = waterUI.tier;
    void add() {
      final rows = waterRows(objectOrEmpty(hydro.object), 'tiers');
      final high = rows.fold<num>(
        0,
        (v, item) => math.max(
          v,
          numberOr(item['minCatchment'], IrisHydrologyTier.minCatchment),
        ),
      );
      rows.add({
        'name': 'channel-${rows.length + 1}',
        'minCatchment': plain(
          math.min(
            high + IrisHydrologyTier.minCatchment,
            IrisHydrologyTier.minCatchmentRange.max,
          ),
        ),
        'halfWidth': [2, 8],
      });
      ui.tier = rows.length - 1;
      hydro.set('tiers', rows);
    }

    if (tiers.isEmpty) return action('Add tier', add);
    final f = waterRow(hydro, 'tiers', tiers, i, 'Tier');
    final delta = f.child('delta', prefix: 'Delta'),
        estuary = f.child('estuary', prefix: 'Estuary');
    return stack([
      bar([
        action('Add tier', add),
        if (tiers.length > 1)
          tool(
            'Remove tier',
            () => hydro.set('tiers', [...tiers]..removeAt(i)),
          ),
      ]),
      f.options('name', IrisHydrologyTier.name),
      f.number('minCatchment', IrisHydrologyTier.minCatchment, title: 'Catchment'),
      f.pair('halfWidth', IrisHydrologyTier.halfWidth, decimal: true, min: .001, max: HydrologySettings.MAX_HALF_WIDTH),
      f.number('widthFactor', IrisHydrologyTier.widthFactor),
      f.number('depthRatio', IrisHydrologyTier.depthRatio),
      f.number('inset', IrisHydrologyTier.inset),
      f.toggle('cascades', IrisHydrologyTier.cascades),
      f.number('waterfallMinDrop', IrisHydrologyTier.waterfallMinDrop, title: 'Waterfall drop'),
      f.number('stepHeight', IrisHydrologyTier.stepHeight),
      f.number('widthVariation', IrisHydrologyTier.widthVariation),
      f.options('edge', IrisHydrologyTier.edge),
      if (!contoured(tiers[i])) ...[
        f.number('bankBand', IrisHydrologyTier.bankBand),
        f.options('bankStyle', IrisHydrologyTier.bankStyle),
      ],
      f.number('bendAsymmetry', IrisHydrologyTier.bendAsymmetry),
      if (!contoured(tiers[i]) || !flagOr(objectOrEmpty(tiers[i]['valley'])['enabled'], IrisHydrologyValley.enabled))
        f.number('floodplain', IrisHydrologyTier.floodplain),
      f.toggle('coverCuts', IrisHydrologyTier.coverCuts),
      f.toggle('cleanShores', IrisHydrologyTier.cleanShores),
      waterFluidRow(
        f,
        objectOrEmpty(hydro.object),
        fallback: IrisHydrologyTier.fluid,
      ),
      ...waterShape(f, tiers[i]),
      group('Estuary'),
      estuary.number('length', IrisHydrologyEstuary.length),
      estuary.number('flare', IrisHydrologyEstuary.flare),
      group('Delta'),
      enumRow(
        'Delta channels',
        '${delta.get("channels", IrisHydrologyDelta.channels)}',
        <String>[for (final num n in IrisHydrologyDelta.channelsValues) '$n'],
        (value) => delta.set('channels', int.parse(value)),
        title: 'Branches',
      ),
      delta.number('spreadDegrees', IrisHydrologyDelta.spreadDegrees),
      delta.number('length', IrisHydrologyDelta.length),
      waterMaterials(f, rock: contoured(tiers[i])),
      waterPlantsEditor(f),
    ], gap: 7);
  }

  List<Widget> waterShape(_Fields f, Json tier) {
    _Fields part(String key) => f.child(key, prefix: words(key));
    final bed = part('bed'), meander = part('meander'), source = part('source');
    final String curve = '${meander.get('shape', IrisHydrologyMeander.shape)}';
    List<Widget> section(String key, bool enabled, List<Widget> Function(_Fields) fields) {
      final _Fields own = part(key);
      return [
        own.toggle('enabled', enabled, words(key)),
        if (own.get('enabled', enabled) == true) ...fields(own),
      ];
    }

    return [
      group('Bends'),
      meander.options('shape', IrisHydrologyMeander.shape),
      if (curve != 'SINE') ...[
        meander.number('angle', IrisHydrologyMeander.angle),
        meander.number('wavelength', IrisHydrologyMeander.wavelength),
        meander.number('irregularity', IrisHydrologyMeander.irregularity),
        meander.number('skew', IrisHydrologyMeander.skew),
        meander.number('fatness', IrisHydrologyMeander.fatness),
        meander.number('steepSlope', IrisHydrologyMeander.steepSlope),
      ],
      if (curve == 'WINDING') ...[
        meander.number('smoothing', IrisHydrologyMeander.smoothing),
        meander.pair(
          'bendLength',
          IrisHydrologyMeander.bendLength,
          decimal: true,
          min: HydrologySettings.MIN_BEND_LENGTH,
          max: HydrologySettings.MAX_BEND_LENGTH,
        ),
      ],
      group('Bed'),
      bed.options('shape', IrisHydrologyBed.shape),
      bed.number('noise', IrisHydrologyBed.noise),
      group('Source'),
      source.number('growth', IrisHydrologySource.growth),
      source.number('minLength', IrisHydrologySource.minLength),
      if (contoured(tier)) ...[
        group('Contour'),
        for (final (String key, num usual) in const <(String, num)>[
          ('spread', IrisHydrologyContour.spread),
          ('wobble', IrisHydrologyContour.wobble),
          ('roughness', IrisHydrologyContour.roughness),
          ('cutReach', IrisHydrologyContour.cutReach),
          ('cutReachPerWidth', IrisHydrologyContour.cutReachPerWidth),
        ])
          part('contour').number(key, usual),
        ...section('riverbed', IrisHydrologyRiverbed.enabled, (_Fields own) => [
          own.number('water', IrisHydrologyRiverbed.water),
          own.number('lean', IrisHydrologyRiverbed.lean),
          own.number('wander', IrisHydrologyRiverbed.wander),
          own.number('variation', IrisHydrologyRiverbed.variation),
          own.number('arms', IrisHydrologyRiverbed.arms),
          own.pair('armSize', IrisHydrologyRiverbed.armSize, decimal: true, min: .001, max: HydrologySettings.MAX_ARM_SIZE),
          own.number('overgrown', IrisHydrologyRiverbed.overgrown),
        ]),
        ...section('valley', IrisHydrologyValley.enabled, (_Fields own) => [
          own.number('plain', IrisHydrologyValley.plain),
          own.number('plainPerWidth', IrisHydrologyValley.plainPerWidth),
          own.number('slope', IrisHydrologyValley.slope),
          own.number('variation', IrisHydrologyValley.variation),
          own.number('outerSlope', IrisHydrologyValley.outerSlope),
          own.number('reach', IrisHydrologyValley.reach),
          own.number('reachPerWidth', IrisHydrologyValley.reachPerWidth),
        ]),
        ...section('bars', IrisHydrologyBars.enabled, (_Fields own) => [
          own.number('minHalfWidth', IrisHydrologyBars.minHalfWidth),
          own.number('reach', IrisHydrologyBars.reach),
        ]),
        ...section('rocks', IrisHydrologyRocks.enabled, (_Fields own) => [
          own.number('density', IrisHydrologyRocks.density),
          own.number('size', IrisHydrologyRocks.size),
        ]),
        ...section('falls', IrisHydrologyFalls.enabled, (_Fields own) => [
          own.number('run', IrisHydrologyFalls.run),
          own.number('size', IrisHydrologyFalls.size),
          own.number('rocks', IrisHydrologyFalls.rocks),
        ]),
      ],
    ];
  }

  Widget waterMaterials(_Fields f, {bool rock = false}) {
    final m = f.child('materials');
    return stack([
      for (final key in ['bed', 'shore', 'bank', if (rock) 'rock']) ...[
        if (m.get(key) is String)
          rowItem('${m.get(key)}', () => openResource('${m.get(key)}.json'))
        else
          m
              .child(key, prefix: words(key))
              .blocks(title: words(key), required: true),
        if (m.get(key) != null)
          bar([
            tool(key == 'rock' ? 'Use bed' : 'Use biome $key', () => m.set(key, null)),
            tool('Edit $key', () => m.open(key), icon: ArcaneIcon.pencil),
          ]),
      ],
      m.number('shoreDepth', IrisHydrologyMaterials.shoreDepth),
      m.toggle('allowGravityBlocks', IrisHydrologyMaterials.allowGravityBlocks),
    ], gap: 6);
  }

  Widget waterPonds(_Fields hydro) {
    final p = hydro.child('ponds'),
        n = p.child('natural', prefix: 'Natural'),
        s = p.child('seeded', prefix: 'Seeded'),
        d = p.child('dams'),
        shore = p.child('shore');
    final lakes = hydro.child('lakes', prefix: 'Lakes');
    return stack([
      group('Natural ponds'),
      n.toggle('enabled', IrisPondNatural.enabled, 'Fill hollows'),
      n.number('keep', IrisPondNatural.keep),
      n.number('minArea', IrisPondNatural.minArea),
      n.number('maxArea', IrisPondNatural.maxArea),
      n.number('minDepth', IrisPondNatural.minDepth),
      group('Seeded ponds'),
      s.toggle('enabled', IrisPondSeeded.enabled, 'Cut new ponds'),
      s.number('density', IrisPondSeeded.density),
      s.pair('radius', IrisPondSeeded.radius, min: 1),
      s.pair('depth', IrisPondSeeded.depth, min: 1),
      s.number('maxSlope', IrisPondSeeded.maxSlope),
      s.toggle('alongChannels', IrisPondSeeded.alongChannels),
      s.pair('channelSpacing', IrisPondSeeded.channelSpacing, min: 1),
      group('Lakes'),
      lakes.toggle('enabled', IrisHydrologyLakes.enabled, 'Fill lakes'),
      lakes.number('minArea', IrisHydrologyLakes.minArea),
      lakes.number('maxArea', IrisHydrologyLakes.maxArea),
      group('Water level'),
      p.pair('freeboard', IrisHydrologyPonds.freeboard, min: 0),
      p.number('dryDrawdown', IrisHydrologyPonds.dryDrawdown),
      d.toggle('enabled', IrisPondDams.enabled, 'Raise dams'),
      d.number('maxRaise', IrisPondDams.maxRaise),
      group('Shore shape'),
      shore.number('roundness', IrisPondShore.roundness),
      shore.number('shelf', IrisPondShore.shelf),
      shore.number('taper', IrisPondShore.taper),
      shore.number('maxDepth', IrisPondShore.maxDepth),
      waterFluidRow(
        p,
        objectOrEmpty(hydro.object),
        fallback: IrisHydrologyPonds.fluid,
      ),
      waterMaterials(p),
      waterPlantsEditor(p),
    ], gap: 7);
  }

  Widget waterCoasts(_Fields hydro) {
    final u = hydro.child('underground'),
        inlet = u.child('seaInlets', prefix: 'Inlet'),
        g = u.child('grottos', prefix: 'Grotto');
    return stack([
      group('Sea inlets'),
      inlet.toggle('enabled', IrisSeaInlets.enabled, 'Carve sea inlets'),
      inlet.number('spacing', IrisSeaInlets.spacing),
      inlet.pair('length', IrisSeaInlets.length, min: 1),
      inlet.number('maximumBankHeight', IrisSeaInlets.maximumBankHeight, title: 'Bank height'),
      inlet.pair('mouthHalfWidth', IrisSeaInlets.mouthHalfWidth, decimal: true, min: HydrologySettings.MIN_INLET_MOUTH, max: HydrologySettings.MAX_INLET_MOUTH),
      inlet.pair('headHalfWidth', IrisSeaInlets.headHalfWidth, decimal: true, min: HydrologySettings.MIN_INLET_HEAD, max: HydrologySettings.MAX_INLET_HEAD),
      inlet.number('taper', IrisSeaInlets.taper),
      inlet.number('widthVariation', IrisSeaInlets.widthVariation),
      inlet.number('meanderWidth', IrisSeaInlets.meanderWidth),
      inlet.pair('depth', IrisSeaInlets.depth, min: HydrologySettings.MIN_INLET_DEPTH, max: HydrologySettings.MAX_INLET_DEPTH),
      inlet.number('bankBand', IrisSeaInlets.bankBand),
      inlet.options('bankStyle', IrisSeaInlets.bankStyle),
      group('Grottos'),
      g.toggle('enabled', IrisGrottos.enabled, 'Carve grottos'),
      g.number('spacing', IrisGrottos.spacing),
      g.pair('radius', IrisGrottos.radius, decimal: true, min: HydrologySettings.MIN_GROTTO_RADIUS, max: HydrologySettings.MAX_GROTTO_RADIUS),
      g.pair('headroom', IrisGrottos.headroom, min: HydrologySettings.MIN_GROTTO_HEADROOM, max: HydrologySettings.MAX_GROTTO_HEADROOM),
      g.pair('mouthWidth', IrisGrottos.mouthWidth, min: HydrologySettings.MIN_GROTTO_MOUTH, max: HydrologySettings.MAX_GROTTO_MOUTH),
      g.pair('length', IrisGrottos.length, min: HydrologySettings.MIN_GROTTO_LENGTH, max: HydrologySettings.MAX_GROTTO_LENGTH),
      g.number('roughness', IrisGrottos.roughness),
      g.number('arms', IrisGrottos.arms),
      g.number('linkChance', IrisGrottos.linkChance),
      waterPassages(u),
      g.reference('biome', 'biomes'),
    ], gap: 7);
  }

  Widget waterPassages(_Fields underground) =>
      underground.reference('passages', 'caves', choices: underground.choicesAt('passages'));

  Widget waterCaves(_Fields hydro, Json dimension) {
    final u = hydro.child('underground'),
        sink = u.child('sinkingRivers', prefix: 'Sinking river'),
        pool = u.child('cavePools', prefix: 'Pool'),
        spring = u.child('caveSprings', prefix: 'Spring');
    final data = objectOrEmpty(hydro.object);
    final world = WorldHeight.read(dimension, pack);
    final floor = world.floor, top = world.ceiling - 1;
    final cutoff = (floor + 24).clamp(floor, math.max(top, floor));
    return stack([
      group('Sinking rivers'),
      sink.toggle('enabled', IrisSinkingRivers.enabled, 'Sink side rivers'),
      sink.number('chance', IrisSinkingRivers.chance),
      sink.pair('length', IrisSinkingRivers.length, min: HydrologySettings.MIN_SINK_LENGTH, max: HydrologySettings.MAX_SINK_LENGTH),
      sink.pair('drop', IrisSinkingRivers.drop, min: HydrologySettings.MIN_SINK_DROP, max: HydrologySettings.MAX_SINK_DROP),
      sink.number('lowestY', IrisSinkingRivers.lowestY, title: 'Lowest Y'),
      sink.pair('radius', IrisSinkingRivers.radius, decimal: true, min: HydrologySettings.MIN_SINK_RADIUS, max: HydrologySettings.MAX_SINK_RADIUS),
      sink.pair('headroom', IrisSinkingRivers.headroom, min: HydrologySettings.MIN_SINK_HEADROOM, max: HydrologySettings.MAX_SINK_HEADROOM),
      sink.pair('fallHeight', IrisSinkingRivers.fallHeight, min: HydrologySettings.MIN_SINK_FALL, max: HydrologySettings.MAX_SINK_FALL),
      sink.pair('hallRadius', IrisSinkingRivers.hallRadius, decimal: true, min: HydrologySettings.MIN_SINK_HALL, max: HydrologySettings.MAX_SINK_HALL),
      sink.number('roughness', IrisSinkingRivers.roughness),
      sink.number('linkChance', IrisSinkingRivers.linkChance),
      waterPassages(u),
      sink.reference('biome', 'biomes'),
      group('Cave pools'),
      if (!flagOr(dimension['carvingEnabled'], IrisDimension.carvingEnabled))
        hint('Turn on carving in the dimension to generate cave pools.'),
      pool.toggle('enabled', IrisCavePools.enabled, 'Fill cave pools'),
      pool.number('density', IrisCavePools.density),
      pool.number('streamChance', IrisCavePools.streamChance),
      pool.number('inletChance', IrisCavePools.inletChance),
      pool.number('minArea', IrisCavePools.minArea),
      pool.number('maxArea', IrisCavePools.maxArea),
      pool.number('maxDepth', IrisCavePools.maxDepth),
      pool.number('radius', IrisCavePools.radius),
      pool.pair('freeboard', IrisCavePools.freeboard, min: 0, max: IrisCavePools.maxDepthRange.max - 1),
      waterFluidRow(pool, data, fallback: IrisCavePools.fluid),
      waterFluidRow(
        pool,
        data,
        key: 'deepFluid',
        fallback: 'Same as above',
        onSelect: (value) => pool.update((p) {
          p['deepFluid'] = value;
          p.putIfAbsent('deepFluidMaxY', () => cutoff);
        }),
      ),
      if (pool.get('deepFluid') != null) ...[
        pool.number(
          'deepFluidMaxY',
          IrisCavePools.deepFluidMaxY,
          min: floor,
          max: math.max(top, floor),
          title: 'Deep fluid Y',
        ),
        tool(
          'One fluid for all depths',
          () => pool.update(
            (d) => d
              ..remove('deepFluid')
              ..remove('deepFluidMaxY'),
          ),
        ),
      ],
      group('Wall springs'),
      _switch(
        label: 'Generate springs',
        value: spring.get('enabled', IrisCaveSprings.enabled) == true,
        onChanged: (v) => spring.update((d) {
          d['enabled'] = v;
          final names = activeFluids(data);
          if (v &&
              !names.contains(IrisCaveSprings.fluid) &&
              names.isNotEmpty) {
            d.putIfAbsent('fluid', () => names.first);
          }
        }),
      ),
      spring.number('density', IrisCaveSprings.density),
      waterFluidRow(spring, data, fallback: IrisCaveSprings.fluid),
      spring.number('minDepthBelowSurface', IrisCaveSprings.minDepthBelowSurface, title: 'Min cover'),
      bar([action('Cave explorer', () => showView('Cave explorer'))]),
    ], gap: 7);
  }

  Widget waterFluids(_Fields hydro) {
    final profiles = waterRows(objectOrEmpty(hydro.object), 'fluids');
    final names = {for (final p in profiles) p['name']},
        seams = {
          for (final p in profiles)
            if (p['seam'] != null) p['seam'],
        };
    void add(bool lava) {
      final rows = [...profiles];
      var name = lava ? 'lava' : 'water';
      final stem = name;
      for (int i = 2; names.contains(name); i++) {
        name = '$stem-$i';
      }
      if (lava) {
        var seam = 'crust';
        for (int i = 2; names.contains(seam); i++) {
          seam = 'crust-$i';
        }
        rows.add(waterFluid(name, stem, seam));
        rows.add(waterFluid(seam, 'obsidian'));
      } else {
        rows.add(waterFluid(name, stem));
      }
      hydro.set('fluids', rows);
    }

    return stack([
      bar([
        action('Add water', () => add(false)),
        action('Add lava and crust', () => add(true)),
      ]),
      hint(
        'Choose a named fluid for each tier, pond, pool or area. A seam fills the boundary where different fluids meet.',
      ),
      for (final (i, row) in profiles.indexed)
        waterProfile(
          waterRow(hydro, 'fluids', profiles, i, 'Profile ${i + 1}'),
          row,
          profiles,
          seams.contains(row['name']),
          () => hydro.set('fluids', [...profiles]..removeAt(i)),
        ),
    ], gap: 8);
  }

  Widget waterProfile(
    _Fields f,
    Json row,
    List<Json> profiles,
    bool seam,
    void Function() remove,
  ) {
    final name = '${row["name"] ?? IrisFluidProfile.name}';
    return stack([
      rule(),
      Row(
        children: [
          Expanded(child: heading(seam ? '$name · seam' : name)),
          if (profiles.length > 1)
            tool('Remove fluid $name', remove, icon: ArcaneIcon.x),
        ],
      ),
      f.text('name', inline: true),
      if (!seam)
        enumRow(
          f.name('seam'),
          '${row["seam"] ?? "None"}',
          [
            'None',
            for (final p in profiles)
              if (p['name'] != name && p['seam'] == null && p['name'] is String)
                p['name'],
          ],
          (s) => f.set('seam', s == 'None' ? null : s),
          title: 'Seam',
        ),
      if (row['palette'] is String)
        rowItem(
          '${row["palette"]}',
          () => openResource('${row["palette"]}.json'),
        )
      else
        f
            .child('palette')
            .blocks(
              required: true,
              title: seam ? 'Seam material' : 'Fluid palette',
            ),
    ], gap: 6);
  }
}
