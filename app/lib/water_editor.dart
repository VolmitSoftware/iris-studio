part of 'studio.dart';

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

  Widget waterDesign(double w, double h) {
    final Json doc = pack.read(path);
    final _WaterState ui = openWater();
    final bool detached = waterWindows.containsKey(waterWindow(path));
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
          if (!isDim) action('Dimension water', () => openResource(dim, section: 'Design', part: 'Water')),
          if (dim == pack.dimension) action('Rivers map', () {
            if (!ui.material && ui.area != null) {
              mapX = ui.area!.x;
              mapZ = ui.area!.z;
              mapScale = (ui.area!.span / 512).clamp(.25, 16.0);
            }
            showLayer('RIVER');
          }),
          if (dim == pack.dimension && previewLink?.supportsMaps == true)
            action('Sample water', () => sampleWater(ui)),
          if (dim == pack.dimension) ?needsIris(),
        ],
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
          hint('Hydrology is off in ${nameOf(dim).title}.'),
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
        if (!detached) ...[
          actions,
          waterScene(ui, math.max(190.0, h * .53)),
          if (ui.room)
            if (!ui.file.startsWith('biomes/')) caveRoomRow(ui),
          if (ui.material && !ui.room)
            hint(
              'Sketch   ·   ${pond ? "Pond" : "${tier["name"] ?? IrisHydrologyTier.name} bank"}',
            ),
        ],
        for (final issue in issues) hint(issue),
        waterSummary(policy, data),
      ], gap: 7),
    );
    final controls = stack([
      if (detached) ...[
        actions,
        waterSummary(policy, data),
        for (final issue in issues) hint(issue),
      ],
      if (!isDim) heading(nameOf(path).title),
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
      for (final key in ['rainfall', 'pondDensity'])
        inherit(key, f.number(key, numberOr(v[key], policyDefaults[key] as num))),
      inherit(
        'climateZones',
        f.toggle('climateZones', v['climateZones'] == true),
      ),
      inherit('wetness', group('Wetness bounds')),
      w.number('min', numberOr(bounds['min'], IrisHydrologyWetness.min), title: 'Minimum'),
      w.number('max', numberOr(bounds['max'], IrisHydrologyWetness.max), title: 'Maximum'),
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
}
