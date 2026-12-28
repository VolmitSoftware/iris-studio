part of 'studio.dart';

const _steps = [
  'Project',
  'Foundation',
  'World settings',
  'Geography',
  'Regions',
  'Biomes',
  'Materials',
  'Water',
  'Underground',
  'Vegetation',
  'Structures',
  'Review',
];

/// The steps of [_steps] that shape a draft. The End has neither water nor caves.
List<int> _stepsOf(Creation draft) => <int>[
  for (int step = 0; step < _steps.length; step++)
    if (!draft.end || step != 7 && step != 8) step,
];

String _heightsOf(Creation draft) =>
    'Y ${draft.floor} to ${draft.ceiling - 1}${draft.end ? '' : '   /   Sea Y ${draft.sea}'}';

extension _Wizard on _Studio {
  List<String> get environments {
    final Schemas schemas = widget.schemas;
    final Setting environment = schemas.resolve(schemas.at('dimensions', null, const <dynamic>['environment']));
    return (environment.options!.sources.single as ValueSource).values;
  }

  Widget number(
    String label,
    num value,
    void Function(num) change, {
    bool decimal = false,
    num? min,
    num? max,
  }) => SizedBox(
    width: 174,
    child: TextInput(
      key: ValueKey(label),
      label: label,
      value: numbers[label] ?? '$value',
      error: invalid.contains(label) ? 'Check this number' : null,
      onChanged: (text) {
        final n = decimal ? double.tryParse(text) : int.tryParse(text);
        setState(() {
          numbers[label] = text;
          if (n == null ||
              !n.isFinite ||
              n < (min ?? -double.infinity) ||
              n > (max ?? double.infinity)) {
            invalid.add(label);
          } else {
            invalid.remove(label);
            change(n);
          }
        });
      },
    ),
  );
  Widget material(
    String label,
    String value,
    void Function(String) change, {
    Map<String, String>? data,
  }) {
    return bar([
      blockPicture(value, 46, data ?? const <String, String>{}, value),
      action(
        '$label · ${value.replaceAll('_', ' ')}',
        () => browse(
          (next) => setState(() {
            change(normalizeBlock(next));
            if (data != null) {
              data
                ..clear()
                ..addAll(state);
            }
          }),
          value,
          data,
        ),
      ),
    ]);
  }

  Widget wizard(double width, double height) {
    final d = draft!;
    void cancel() => setState(() {
      wizardUI.release();
      draft = null;
    });
    if (!d.hasStructures) {
      wizardUI.distribution = false;
      invalid.remove('Spacing in chunks');
      numbers.remove('Spacing in chunks');
    }
    if (!d.ownHeights) {
      const List<String> offsets = <String>['Low offset', 'High offset'];
      invalid.removeAll(offsets);
      offsets.forEach(numbers.remove);
    }
    final List<String> landErrors = <String>[...d.landErrors, for (final String field in invalid) 'Check $field'];
    final _WizardState ui = wizardUI;
    ui.prepare(this, d, landErrors.isEmpty);
    landErrors.addAll(ui.issues);
    final List<String> errors = <String>[?(d.nameIssue ?? d.keyIssue), ...landErrors];
    final bool ready = errors.isEmpty;
    if (step > 0 || d.nameIssue == null) ui.named = true;
    final review = step == _steps.length - 1;
    final List<int> shown = _stepsOf(d);
    final int position = shown.indexOf(step);
    const previewPane = 'Wizard preview';
    final maxSide = width - 232 - 410;
    final side = paneWidth(previewPane, (width - 232) / 2, 350, maxSide);
    final sceneHeight = width >= 1020
        ? math.min(side - 42, math.max(288.0, height - 267))
        : math.min(420.0, width - 36).clamp(240.0, 420.0);
    final Widget preview = wizardPreview(d, landErrors.isEmpty, sceneHeight);
    final fields = stack([
      Row(
        children: [
          Expanded(child: title(_steps[step])),
          label('Step ${position + 1} of ${shown.length}', size: 12, muted: true),
        ],
      ),
      rule(),
      ...switch (step) {
        0 => [
          TextInput(
            label: 'Dimension name',
            value: d.name,
            placeholder: 'River Valley',
            error: ui.named ? d.nameIssue : null,
            onChanged: (v) => setState(() {
              d.name = v;
              d.key = stemOf(freeFile(PackPaths(const <String>[]), 'dimensions', v));
            }),
          ),
          TextInput(
            label: 'Author',
            value: d.author,
            onChanged: (v) => d.author = v,
          ),
          TextInput(
            label: 'Description',
            value: d.description,
            onChanged: (v) => d.description = v,
          ),
        ],
        1 => [
          hint(d.base.summary),
          bar([
            for (final t in Foundation.values)
              action(
                t.title,
                () => setState(() {
                  d.preset(t);
                  selectTemplate(t);
                  ui.regionQuery = '';
                  for (final key in [
                    'Low offset',
                    'High offset',
                    ..._coastFields,
                    'Floor',
                    'Ceiling',
                    'Sea level',
                    'Terrain scale',
                    'Land chance',
                    'Rainfall',
                    'Trunk height',
                    'Island threshold',
                    'Minimum island Y',
                    'Maximum island Y',
                  ]) {
                    numbers.remove(key);
                    invalid.remove(key);
                  }
                }),
                primary: d.base == t,
              ),
          ]),
          hint('Starting settings stay editable at every step.'),
          action(
            'Use an existing ZIP',
            () => openProject(false),
          ),
        ],
        2 => [
          hint(
            'Use multiples of 16 for build limits. The ceiling is exclusive.',
          ),
          bar([
            number('Floor', d.floor, (v) => d.floor = v.toInt()),
            number('Ceiling', d.ceiling, (v) => d.ceiling = v.toInt()),
            if (!d.end) number('Sea level', d.sea, (v) => d.sea = v.toInt()),
          ]),
          bar([
            for (final String env in environments)
              action(
                env,
                () => setState(() => d.environment = env),
                primary: d.environment == env,
              ),
          ]),
        ],
        3 => [
          if (d.ownHeights)
            hint(
              'Set terrain offsets in blocks above sea level. Negative values put land underwater.',
            ),
          bar([
            if (d.ownHeights) ...[
              number('Low offset', d.low, (v) => d.low = v.toInt()),
              number('High offset', d.high, (v) => d.high = v.toInt()),
            ],
            number(
              'Terrain scale',
              d.scale,
              (v) => d.scale = v.toDouble(),
              decimal: true,
              min: .01,
            ),
            if (!d.end)
              number(
                'Land chance',
                d.landShare ?? d.base.chance,
                (v) => d.landShare = v.toDouble(),
                decimal: true,
                min: 0,
                max: 1,
              ),
            number('Generator seed', d.seed, (v) => d.seed = v.toInt()),
            number('World seed', seed, (v) => seed = v.toInt()),
          ]),
          if (d.end || d.base == Foundation.skylands) ...[
            group(d.end ? 'Starter islands' : 'Floating meadows'),
            bar([
              number(
                'Minimum island Y',
                d.skyBottom,
                (v) => d.skyBottom = v.toInt(),
                min: d.end ? null : 0,
              ),
              number(
                'Maximum island Y',
                d.skyTop,
                (v) => d.skyTop = v.toInt(),
                min: d.end ? null : 0,
              ),
              number(
                'Island threshold',
                d.footprint,
                (v) => d.footprint = v.toDouble(),
                decimal: true,
                min: 0,
                max: 1,
              ),
            ]),
            hint(
              'Higher thresholds leave fewer islands. These heights are absolute world coordinates.',
            ),
          ],
        ],
        4 => [
          if (d.catalog != null) regionLibrary(d),
          group('Custom regions'),
          hint(
            'Starter draws from your custom biomes. Set their distribution in Biomes.',
          ),
          TextInput(
            label: 'Region name',
            value: region,
            onChanged: (v) => setState(() => region = v),
          ),
          bar([
            action(
              'Add region',
              !<String>['', 'starter', ...d.regions].contains(slug(region))
                  ? () => setState(() {
                      d.addRegion(region);
                      region = '';
                    })
                  : null,
            ),
          ]),
          if (d.end)
            for (final String key in d.regions)
              Row(children: [Expanded(child: label(d.regionName(key))), removeRegion(d, key)])
          else ...[
            number(
              'Rainfall',
              d.rainfall,
              (v) => d.rainfall = v.toDouble(),
              decimal: true,
              min: 0,
              max: 16,
            ),
            group('Regional climate'),
            hint(
              'Default uses Rainfall for both rain and pond density. Choose a local override for any region.',
            ),
            for (final key in ['starter', ...d.regions]) regionClimate(d, key),
            if (!d.rivers)
              hint(
                'Enable rivers, ponds and lakes in Water to see these settings in the landscape.',
              ),
          ],
        ],
        5 => [
          if (d.habitats.isNotEmpty && !d.end) habitatBiomes(d),
          group('Custom biomes'),
          TextInput(
            label: 'Biome name',
            value: biome,
            onChanged: (v) => setState(() => biome = v),
          ),
          bar([
            for (final type in Foundation.values)
              action(
                type.title,
                () => setState(() => biomePreset = type),
                primary: type == biomePreset,
              ),
          ]),
          bar([
            action(
              'Add biome',
              !<String>['', 'starter', ...d.biomes.keys].contains(slug(biome))
                  ? () => setState(() {
                      d.addBiome(biome, biomePreset);
                      biome = '';
                    })
                  : null,
            ),
            for (final key in d.biomes.keys)
              action('Remove ${d.biomeName(key)}', () => setState(() => d.removeBiome(key))),
          ]),
          if (d.biomes.isNotEmpty) wizardAssignments(d),
        ],
        6 => [
          material(
            'Starter surface',
            d.surface,
            (v) => d.surface = v,
            data: d.surfaceState,
          ),
          material('Base rock', d.rock, (v) => d.rock = v, data: d.rockState),
          if (d.mineralBands.isNotEmpty) mineralPicker(d),
        ],
        7 => [
          group('Inland water'),
          _switch(
            label: 'Rivers, ponds and lakes',
            value: d.rivers,
            onChanged: (v) => setState(() {
              d.rivers = v;
              if (!v) {
                invalid.remove('Density (0–1)');
                numbers.remove('Density (0–1)');
              }
            }),
          ),
          bar([
            if (d.rivers)
              number(
                'Density (0–1)',
                d.waterDensity,
                (v) => d.waterDensity = v.toDouble(),
                decimal: true,
                min: 0,
                max: 1,
              ),
            number('World seed', seed, (v) => seed = v.toInt()),
          ]),
          if (d.rivers) ...wizardWater(d),
          group('Ocean and shore'),
          bar([
            for (final f in ['water', 'lava'])
              tool(
                'Ocean $f',
                () => setState(() => d.fluid = f),
                active: d.fluid == f,
              ),
          ]),
          _switch(
            label: 'Dedicated ocean and shore biomes',
            value: d.coast,
            onChanged: (v) => setState(() {
              d.customCoast = v;
              if (!v) {
                for (final field in _coastFields) {
                  numbers.remove(field);
                  invalid.remove(field);
                }
              }
            }),
          ),
          if (d.coast) ...[
            bar([
              number(
                'Shallow depth',
                d.shallowDepth,
                (n) => d.shallowDepth = n.toInt(),
                min: 1,
                max: 2032,
              ),
              number(
                'Deep depth',
                d.deepDepth,
                (n) => d.deepDepth = n.toInt(),
                min: 1,
                max: 2032,
              ),
              number(
                'Minimum shore width',
                d.shoreWidth,
                (n) => d.beachWidth = n.toInt(),
                min: 0,
                max: 64,
              ),
            ]),
            hint(
              'Sea Y ${d.sea}   ·   Seabed Y ${d.sea - d.deepDepth} to ${d.sea - d.shallowDepth}',
            ),
            coastLayers(d, false),
            coastLayers(d, true),
            if ((d.landShare ?? d.base.chance) == 1)
              hint(
                'Land chance is 1. Lower it in Geography to include ocean basins.',
              ),
            if (d.habitats.isNotEmpty)
              hint(
                'These settings affect starter and custom regions. Template regions keep their own coasts.',
              ),
          ] else
            hint(
              'Starter and custom regions use the starter biome for both sea and shore.',
            ),
          hint(
            'Map shows inland water. Use Surface, Height or 3D to inspect the coast.',
          ),
        ],
        8 => [
          _switch(
            label: d.caveTemplate == 'Pillar halls'
                ? 'Caverns with stone pillars'
                : 'Enable ${d.caveTemplate}',
            value: d.caves,
            onChanged: (v) => setState(() => d.caves = v),
          ),
          bar([
            for (final name in caveTemplates.keys)
              tool(
                name,
                () => setState(() {
                  d.caveTemplate = name;
                  d.caves = true;
                }),
                active: d.caves && d.caveTemplate == name,
              ),
          ]),
          hint('Choose a cave to enable it.'),
          if (d.caves && d.habitats.isNotEmpty) ...[
            if (d.regionalRooms.isNotEmpty) roomPicker(d),
            group('Regional cave biomes'),
            for (final r in d.selectedHabitats)
              habitatLine(r, r.caves.join('  ·  ')),
          ],
        ],
        9 => [
          if (d.habitats.isNotEmpty) ...[
            _switch(
              label: 'Regional vegetation and objects',
              value: d.decorateHabitats,
              onChanged: (v) => setState(() => d.decorateHabitats = v),
            ),
            hint(
              'Keep the original ground cover, procedural recipes and fixed models in selected regions.',
            ),
            group('Starter and custom biomes'),
          ],
          _switch(
            label: 'Procedural trees',
            value: d.trees,
            onChanged: (v) => setState(() => d.trees = v),
          ),
          bar([
            number(
              'Trunk height',
              d.treeHeight,
              (v) => d.treeHeight = v.toInt(),
              min: 2,
              max: 128,
            ),
            number(
              'Branches',
              d.branches,
              (v) => d.branches = v.toInt(),
              min: 1,
              max: 64,
            ),
          ]),
          material('Trunk', d.trunk, (v) => d.trunk = v),
          material('Canopy', d.foliage, (v) => d.foliage = v),
          _switch(
            label: 'Poppies',
            value: d.flowers,
            onChanged: (v) => setState(() => d.flowers = v),
          ),
        ],
        10 => [
          group('Structure template'),
          bar(<Widget>[
            tool(
              'None',
              () => setState(() => d.template = null),
              active: d.template == null,
            ),
            for (final String name in layoutTemplates.keys)
              tool(
                name,
                () => setState(() {
                  d.template = name;
                  ui.landmark = null;
                  ui.distribution = false;
                }),
                active: d.template == name,
              ),
          ]),
          if (d.selectedHabitats.any((Habitat region) => region.structures.isNotEmpty)) ...[
            group('Regional structures'),
            _switch(
              label: 'Generated buildings, ruins and dungeons',
              value: d.regionalStructures,
              onChanged: (v) => setState(() => d.regionalStructures = v),
            ),
            if (d.regionalStructures)
              for (final Habitat region in d.selectedHabitats)
                if (region.structures.isNotEmpty) habitatLine(region, region.structureKinds.map(words).join('  ·  ')),
          ],
          if (d.catalog != null && d.catalog!.landmarks.isNotEmpty) ...[
            group('Surface landmarks'),
            bar([
              action('Browse landmarks', () => browseLandmarks(d)),
              if (d.landmarks.isNotEmpty)
                tool(
                  'Clear landmarks',
                  () => setState(() {
                    d.landmarks.clear();
                    ui.landmark = null;
                  }),
                ),
            ]),
            for (final id in d.landmarks)
              Row(
                children: [
                  Expanded(
                    child: rowItem(
                      d.catalog!.landmarks[id]!.name,
                      () => setState(() {
                        ui.landmark = d.catalog!.landmarks[id];
                        ui.distribution = false;
                      }),
                      leading: objectThumb(
                        d.catalog!.landmarks[id]!.variants.first,
                        id,
                        width: 42,
                        height: 42,
                      ),
                      active: ui.landmark?.id == id,
                      height: 48,
                    ),
                  ),
                  tool(
                    'Remove ${d.catalog!.landmarks[id]!.name}',
                    () => setState(() {
                      d.landmarks.remove(id);
                      if (ui.landmark?.id == id) ui.landmark = null;
                    }),
                    icon: ArcaneIcon.x,
                  ),
                ],
              ),
          ],
          group('Custom model'),
          action(
            d.model == null
                ? 'Import a fixed model'
                : 'Replace the fixed model',
            () => run(() async {
              final ObjectBuild? build = await pickObject();
              if (build != null) {
                d.model = build.object;
                ui.landmark = null;
                ui.distribution = false;
                tellUnknown(build);
              }
            }),
          ),
          if (d.model != null) ...[
            picture(
              objectUI.icon(d.model!, widget.atlas),
              alt: 'Imported object',
              height: 122,
            ),
            hint(
              counted(objectUI.fixed(d.model!).model.voxels.length, 'visible block'),
            ),
            action('Remove model', () => setState(() => d.model = null)),
            _switch(
              label: 'Place as a structure',
              value: d.asStructure,
              onChanged: (v) => setState(() => d.asStructure = v),
            ),
            if (!d.asStructure)
              hint('The model has a 3% placement chance per chunk.'),
          ],
          if (d.hasStructures && ui.distribution)
            number('World seed', seed, (v) => seed = v.toInt()),
          if (d.hasStructures)
            number(
              'Spacing in chunks',
              d.spacing,
              (v) => d.spacing = v.toInt(),
              min: 9,
              max: 4096,
            ),
          group('Creatures and loot'),
          if (d.habitats.isNotEmpty) ...[
            if (d.catalog!.loot(d.edition) != null) ...[
              _switch(
                label: '${words(d.edition)} container loot',
                value: d.regionalLoot,
                onChanged: (v) => setState(() => d.regionalLoot = v),
              ),
              hint('Fill containers that have no assigned loot table.'),
            ],
            if (d.edition == 'underworld') ...[
              _switch(
                label: 'Underworld biome spawners',
                value: d.regionalSpawns,
                onChanged: (v) => setState(() => d.regionalSpawns = v),
              ),
              if (d.regionalSpawns && ui.pack != null)
                hint(
                  biomeCreatures(ui.pack!)
                      .where((String path) => path != 'entities/stalker.json')
                      .map(keyTitle)
                      .join('  ·  '),
                ),
            ],
          ],
          _switch(
            label: 'Night spawner with zombie drops',
            value: d.spawns,
            onChanged: (v) => setState(() => d.spawns = v),
          ),
        ],
        _ => [
          if (ready) ...[
            heading('${counted(ui.pack!.files.length, 'file')} ready'),
            hint(
              'Resource references checked. Create the project to save your draft locally.',
            ),
            for (final (PackKind kind, List<String> names) in contents(ui.pack!)) ...[
              Row(
                children: [
                  Expanded(child: label(kind.title)),
                  label('${names.length}'),
                ],
              ),
              if (ui.allNames) hint(names.join(', ')),
            ],
            bar([
              action(
                ui.allNames ? 'Hide names' : 'Show names',
                () => setState(() => ui.allNames = !ui.allNames),
              ),
            ]),
          ],
        ],
      },
      if (review || step == 2 || step == 3 || step == 7)
        for (final String error in review ? errors : landErrors) Text(error, color: TextColor.warning),
      bar([
        if (step > 0) action('Back', () => setState(() => step = shown[position - 1])),
        if (!review)
          action('Next', () => setState(() => step = shown[position + 1]), primary: true),
        if (!review)
          action('Review', () => setState(() => step = 11), quiet: true)
        else
          action(
            'Create project',
            ready && !busy
                ? () => run(() async {
                    final Pack created = ui.pack!;
                    await assets.project();
                    if (!mounted) return;
                    load(created);
                    final bool close = ui._camera != null || d.rivers || d.hasStructures;
                    if (close || ui.home != (0, 0)) {
                      cx = ui.grid.chunk(ui.rx);
                      cz = ui.grid.chunk(ui.rz);
                      mapX = ui.selectedRegion == null
                          ? ui.camera(7).x
                          : ui.grid.middle(ui.rx);
                      mapZ = ui.selectedRegion == null
                          ? ui.camera(7).z
                          : ui.grid.middle(ui.rz);
                      if (close) {
                        mapScale = ui.selectedRegion == null
                            ? ui.camera(7).span / 512
                            : 1;
                      }
                    }
                  })
                : null,
            primary: true,
          ),
      ]),
    ]);
    final wide = width >= 800;
    final steps = stack([
      group('Dimension'),
      for (final (int i, String name) in _steps.indexed)
        if (shown.contains(i)) rowItem(
          name,
          () => setState(() => step = i),
          leading: SizedBox(
            width: 20,
            child: label('${shown.indexOf(i) + 1}', muted: i != step, mono: true, size: 12),
          ),
          height: 32,
          active: i == step,
        ),
      rule(),
      rowItem('Cancel', cancel, leading: ArcaneIcon.x(size: IconSize.sm)),
    ], gap: 2);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (wide)
          SizedBox(
            width: 232,
            child: boxColumn(steps, height),
          ),
        if (width >= 1020) ...[
          Expanded(
            child: scroll(
              inset(fields, x: 18, y: 18),
              height,
              id: 'step-$step',
            ),
          ),
          paneDivider(previewPane, side, height, 350, maxSide),
          SizedBox(
            width: side - 6,
            child: boxColumn(inset(preview, x: 8), height, dividerLeft: true, id: 'preview-$step'),
          ),
        ] else
          Expanded(
            child: scroll(
              inset(
                stack([
                  if (!wide)
                    bar([
                      tool('Cancel', cancel),
                      for (final (int i, String name) in _steps.indexed)
                        if (shown.contains(i)) tool(
                          name,
                          () => setState(() => step = i),
                          active: i == step,
                        ),
                    ]),
                  fields,
                  preview,
                ]),
                x: 18,
                y: 14,
              ),
              height,
              id: 'step-$step',
            ),
          ),
      ],
    );
  }

  List<Widget> wizardWater(Creation d) => [
    _switch(
      label: 'Climate zones',
      value: d.climateZones,
      onChanged: (v) => setState(() => d.climateZones = v),
    ),
    stack([
      enumRow(
        'Channel fluid',
        d.channelFluid,
        const ['water', 'lava'],
        (v) => setState(() => d.channelFluid = v),
        title: 'Streams and rivers',
      ),
      enumRow(
        'Pond fluid',
        d.pondFluid,
        const ['water', 'lava'],
        (v) => setState(() => d.pondFluid = v),
        title: 'Ponds and lakes',
      ),
    ], gap: 2),
    group('Water templates'),
    bar([
      for (final name in waterTemplates.keys)
        SizedBox(
          width: 246,
          child: _switch(
            label: name,
            value: d.waterStyles.contains(name),
            onChanged: (enabled) => setState(() {
              if (enabled) {
                d.waterStyles.add(name);
              } else {
                d.waterStyles.remove(name);
              }
            }),
          ),
        ),
    ], gap: 6),
    if (d.waterStyles.contains('Underground river') && !d.caves)
      hint(
        'Enable a cave in Underground to give cave pools and streams space to form.',
      ),
    if (d.waterStyles.contains('Tidal caves') &&
        !d.coast &&
        d.habitats.isEmpty &&
        d.low >= 0)
      hint(
        'Tidal caves need a coastline. Enable dedicated ocean and shore biomes below.',
      ),
    group('Biome water policies'),
    stack([
      for (final id in ['starter', ...d.biomes.keys])
        enumRow(
          'Water policy for ${d.biomeName(id)}',
          d.biomePolicies[id] ?? 'Inherit region',
          ['Inherit region', ...waterPolicies.keys],
          (v) => setState(() {
            if (v == 'Inherit region') {
              d.biomePolicies.remove(id);
            } else {
              d.biomePolicies[id] = v;
            }
          }),
          title: d.biomeName(id),
        ),
    ], gap: 2),
  ];

  static const _coastFields = [
    'Shallow depth',
    'Deep depth',
    'Minimum shore width',
  ];

  Widget coastLayers(Creation d, bool shore) {
    final name = shore ? 'Shore layers' : 'Seabed layers';
    final current = shore ? d.shoreLayers : d.seaLayers;
    final custom = shore ? d.shoreMaterial : d.seaMaterial;
    return Row(
      spacing: 4,
      children: [
        blockPicture(materialPresets[current]!.first.$3.keys.first, 24, const <String, String>{}, current),
        Expanded(
          child: enumRow(
            name,
            current,
            materialPresets.keys,
            (value) => setState(() {
              if (shore) {
                d.shoreMaterial = value;
              } else {
                d.seaMaterial = value;
              }
            }),
            title: name,
          ),
        ),
        if (custom != null)
          tool(
            'Reset $name',
            () => setState(() {
              if (shore) {
                d.shoreMaterial = null;
              } else {
                d.seaMaterial = null;
              }
            }),
            icon: ArcaneIcon.rotateCcw,
          ),
      ],
    );
  }

  Widget regionClimate(Creation d, String key) {
    final selected = d.regionClimates[key] ?? 'Default';
    final (rain, ponds) = climates[selected] ?? (d.rainfall, d.rainfall);
    return Row(
      spacing: 4,
      children: [
        Expanded(
          child: enumRow(
            'Climate for ${d.regionName(key)}',
            selected,
            ['Default', ...climates.keys],
            (choice) => setState(() {
              if (choice == 'Default') {
                d.regionClimates.remove(key);
              } else {
                d.regionClimates[key] = choice;
              }
            }),
            title: d.regionName(key),
          ),
        ),
        Tooltip(
          message: 'Rainfall × $rain · Pond density × $ponds',
          child: label('$rain / $ponds', mono: true, muted: true, size: 11),
        ),
        if (key == 'starter')
          const SizedBox(width: 28)
        else
          removeRegion(d, key),
      ],
    );
  }

  Widget removeRegion(Creation d, String key) => tool(
    'Remove ${d.regionName(key)}',
    () => setState(() => d.removeRegion(key)),
    icon: ArcaneIcon.x,
  );
}

extension _Habitats on _Studio {
  Widget mineralPicker(Creation d) {
    final Map<String, List<Json>> minerals = d.mineralBands;
    final Set<String> hidden = d.excludedMinerals;
    void hide(Iterable<String> ids) => setState(() => d.excludedMinerals = ids.toSet());
    return stack([
      group('${words(d.edition)} deposits'),
      hint(
        'Select the materials to generate. Height bands follow the world limits.',
      ),
      bar([
        tool('All deposits', () => hide(const <String>[])),
        tool('No deposits', () => hide(minerals.keys)),
      ]),
      for (final e in minerals.entries)
        detailChoice(
          words(e.key.split(':').last),
          e.key,
          e.value
              .map((b) {
                final low = math.max(
                  d.floor,
                  d.floor + (b['minHeight'] as int),
                );
                final high = math.min(
                  d.ceiling - 1,
                  d.floor + (b['maxHeight'] as int),
                );
                return 'Y $low…$high';
              })
              .toSet()
              .join('   ·   '),
          !hidden.contains(e.key),
          () => hide(hidden.contains(e.key) ? hidden.where((String id) => id != e.key) : hidden.followedBy(<String>[e.key])),
        ),
    ], gap: 4);
  }

  Widget roomPicker(Creation d) => stack([
    group('Underground landmarks'),
    hint(
      'Each room stays within its listed regions. Only rooms that fit below sea level appear.',
    ),
    for (final room in d.regionalRooms)
      detailChoice(
        words(room['id']),
        room['accent'] ?? room['solid'],
        'Y ${room["worldYRange"]["min"]}…${room["worldYRange"]["max"]}   ·   ${[for (final r in d.selectedHabitats)
          if (room["allowedRegions"].contains(r.key)) r.name].join(", ")}',
        !d.excludedRooms.contains(room['id']),
        () => setState(() {
          if (!d.excludedRooms.add(room['id'] as String)) d.excludedRooms.remove(room['id']);
        }),
      ),
  ], gap: 4);

  Widget detailChoice(
    String title,
    String block,
    String description,
    bool enabled,
    void Function() toggle,
  ) {
    return _Press(
      'Toggle $title',
      toggle,
      active: enabled,
      fill: true,
      height: 46,
      tip: description,
      child: Row(
        spacing: 8,
        children: [
          blockIcon(block, 32),
          Expanded(
            child: stack([
              label(title, bold: true, muted: !enabled),
              label(description, size: 11, muted: true),
            ], gap: 2),
          ),
          if (enabled) ArcaneIcon.check(size: IconSize.sm),
        ],
      ),
    );
  }

  Widget habitatLine(Habitat r, String details) => Row(
    spacing: 8,
    children: [
      swatch(r.color),
      Expanded(
        child: stack([
          label(r.name, bold: true),
          label(details, muted: true, size: 12, wrap: true),
        ], gap: 2),
      ),
    ],
  );

  Widget regionLibrary(Creation d) {
    final ui = wizardUI;
    final matches = d.availableHabitats
        .where((r) => r.matches(ui.regionQuery))
        .toList();
    return stack([
      group('${words(d.edition)} regions   ·   ${d.habitats.length} selected'),
      bar([
        action(
          'Restore defaults',
          () => setState(() {
            d.restoreHabitats();
            ui.regionQuery = '';
          }),
        ),
        action(
          'Clear regions',
          d.habitats.isEmpty ? null : () => setState(d.habitats.clear),
        ),
      ]),
      searchBox(
        'Find a region or biome',
        ui.regionQuery,
        (s) => setState(() => ui.regionQuery = s),
      ),
      if (matches.isEmpty) hint('No regions match this search.'),
      if (matches.isNotEmpty)
        island(
          scroll(
            stack([
              for (final r in matches)
                _Press(
                  r.name,
                  () => setState(() {
                    if (!d.habitats.add(r.id)) d.habitats.remove(r.id);
                  }),
                  active: d.habitats.contains(r.id),
                  fill: true,
                  height: 52,
                  padding: 8,
                  tip: d.end
                      ? null
                      : [
                          ...r.land,
                          ...r.coast,
                          if (d.caves) ...r.caves,
                        ].join('  ·  '),
                  child: Row(
                    spacing: 8,
                    children: [
                      swatch(r.color),
                      Expanded(
                        child: stack([
                          label(r.name, bold: true),
                          label(
                            d.end ? d.catalog!.placeOf(r) : r.land.join('  ·  '),
                            size: 11,
                            muted: true,
                          ),
                        ], gap: 2),
                      ),
                      if (d.habitats.contains(r.id))
                        ArcaneIcon.check(size: IconSize.sm),
                    ],
                  ),
                ),
            ], gap: 2),
            math.min(280, matches.length * 54.0),
            id: 'regions-${d.edition}-${ui.regionQuery}',
          ),
        ),
      if (!d.end)
        hint(
          'Select regions here, then choose their land biomes in Biomes. Each region brings its own coast and terrain.',
        ),
    ], gap: 7);
  }

  Widget habitatBiomes(Creation d) => stack([
    group('Regional land biomes'),
    hint(
      'Keep at least one land biome in each region. Water and shore biomes stay linked.',
    ),
    for (final r in d.selectedHabitats) ...[
      Row(
        children: [
          Expanded(child: habitatLine(r, r.coast.join('  ·  '))),
          if (d.assignments.containsKey(r.key))
            tool(
              'Reset ${r.name}',
              () => setState(() => d.assignments.remove(r.key)),
              icon: ArcaneIcon.rotateCcw,
            ),
        ],
      ),
      bar([for (final key in r.keys) biomeChoice(d, r, key)], gap: 3),
      rule(),
    ],
  ], gap: 7);

  Widget biomeChoice(Creation d, Habitat r, String key) {
    final pool = d.assignments[r.key] ?? r.keys.toSet();
    final enabled = pool.contains(key);
    final last = enabled && pool.length == 1;
    return _Press(
      'Toggle ${r.title(key)} in ${r.name}',
      last
          ? null
          : () => setState(() {
              final chosen = {...pool};
              if (!chosen.add(key)) chosen.remove(key);
              if (chosen.length == r.keys.length) {
                d.assignments.remove(r.key);
              } else {
                d.assignments[r.key] = chosen;
              }
            }),
      active: enabled,
      tip: last ? 'Keep one land biome in ${r.name}' : key,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 4,
        children: [
          if (enabled) ArcaneIcon.check(size: IconSize.sm),
          label(
            r.title(key).replaceFirst('Underworld ', ''),
            size: 12,
            muted: !enabled,
          ),
        ],
      ),
    );
  }
}

extension _LandmarkPicker on _Studio {
  void browseLandmarks(Creation draft) {
    final all = draft.catalog!.landmarks;
    final selected = {...draft.landmarks};
    var current =
        wizardUI.landmark ??
        all.values.firstWhere((item) => item.source == draft.edition);
    var variant = 0;
    final cameras = <(String, int), _ModelPreview>{};
    void select(Landmark item) => setState(() {
      current = item;
      variant = 0;
    });
    panel('Surface landmarks', (width, height) {
      final items = all.values
          .where((item) => item.source == current.source)
          .toList();
      final bytes = current.variants[variant];
      final model = objectUI.fixed(bytes);
      final camera = cameras.putIfAbsent((
        current.id,
        variant,
      ), _ModelPreview.new);
      final compact = width < 544;
      final bodyHeight = math.max(220.0, height - 98);
      final preview = stack([
        heading(current.name),
        hint(
          '${model.width} × ${model.height} × ${model.depth} blocks   ·   ${model.model.voxels.length} visible',
        ),
        camera.show(
          this,
          model.model,
          '${current.name} preview',
          compact ? 175 : math.max(130, bodyHeight - 164),
          file: '${current.id}-${variant + 1}',
        ),
        bar([
          for (final i in Iterable.generate(current.variants.length))
            tool(
              'Model ${i + 1}',
              () => setState(() => variant = i),
              active: variant == i,
            ),
        ]),
        bar([
          action(
            selected.contains(current.id) ? 'Remove set' : 'Add set',
            () => setState(() {
              if (!selected.add(current.id)) selected.remove(current.id);
            }),
            primary: !selected.contains(current.id),
          ),
          hint(counted(current.variants.length, 'model')),
        ]),
      ], gap: 6);
      final list = ListView.builder(
        key: ValueKey(current.source),
        height: compact ? 174 : bodyHeight,
        itemCount: items.length,
        itemExtent: 58,
        itemBuilder: (_, i) {
          final item = items[i];
          return rowItem(
            item.name,
            () => select(item),
            active: item == current,
            height: 58,
            leading: objectThumb(
              item.variants.first,
              item.name,
              width: 50,
              height: 50,
            ),
            trailing: selected.contains(item.id)
                ? ArcaneIcon.check(size: IconSize.sm)
                : null,
          );
        },
      );
      return scroll(
        stack([
          bar([
            for (final String edition in editions)
              if (all.values.any((Landmark item) => item.source == edition)) tool(
                words(edition),
                () => select(
                  all.values.firstWhere((item) => item.source == edition),
                ),
                active: current.source == edition,
                tab: true,
              ),
          ]),
          if (compact) ...[
            list,
            preview,
          ] else
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 14,
              children: [
                SizedBox(width: 220, child: list),
                Expanded(child: preview),
              ],
            ),
          bar([
            action('Use selection', () {
              draft.landmarks
                ..clear()
                ..addAll(selected);
              wizardUI.landmark = selected.isEmpty
                  ? null
                  : selected.contains(current.id)
                  ? current
                  : all[selected.last];
              wizardUI.distribution = false;
              closePanel();
            }, primary: true),
            action('Cancel', closePanel),
            hint('${selected.length} selected'),
          ]),
        ], gap: 8),
        height,
      );
    });
  }
}
