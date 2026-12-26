part of 'studio.dart';

class _GeographyState {
  Object? key;
  (String, String, Object?)? _subject;
  SketchJob<WorldMap>? _job;
  WorldMap? map;
  int fit = 0;
  _FieldArea area=(x:0,z:0,span:3072.0);
  String layer = 'BIOME_LAND';
  String error = '';
  NoiseProblem? problem;

  /// The last sketch of the same layer and land stays up until the next one arrives.
  void update(_Studio app, String file) {
    final Pack pack = app.pack;
    final int seed = app.seed;
    final Object next = (pack, file, layer, seed, area);
    if (key == next) return;
    key = next;
    _job?.cancel();
    error = '';
    problem = null;
    final (String, String, Object?) subject = (file, layer, landOf(pack, file));
    if (_subject != subject) map = null;
    _subject = subject;
    if (file.startsWith('biomes/')) return;
    final bool region = file.startsWith('regions/');
    final Pack source = region || file == pack.dimension
        ? pack
        : pack.edit(const <String, Uint8List?>{}, key: loadKey(file));
    final MapRequest request = MapRequest(
      region ? layer : 'REGION',
      region: region ? loadKey(file) : null,
      size: 512,
      x: area.x,
      z: area.z,
      scale: area.span / 512,
      water: false,
    );
    final KeptSketches kept = KeptSketches.of(app.sketches);
    final WorldMap? known = kept.map(source, seed, request);
    if (known != null) {
      map = known;
      return;
    }
    Future<void> draw() async {
      await nextTurn();
      if (key != next) return;
      try {
        final SketchJob<WorldMap> job = _job = app.sketches.map(source, seed, request, onPart: (WorldMap part) {
          if (key != next) return;
          map = part;
          app.refresh();
        });
        final WorldMap result = await kept.keepMap(seed, job);
        if (key != next) return;
        map = result;
      } catch (e) {
        if (key != next) return;
        map = null;
        error = problemText(e);
        problem = e is NoiseProblem ? e : null;
      }
      app.heard('Geography $file', pack, error, problem);
      app.refresh();
    }

    unawaited(draw());
  }
}

extension _GeographyEditor on _Studio {
  void geographyFile(String file) => openResource(file, section: 'Design', part: 'Geography');

  void createRegion(String file) {
    String name = '', weather = 'Temperate';
    String biome = 'biomes/${pack.firstLandBiome(file) ?? ''}.json';
    if (!pack.files.containsKey(biome)) biome = '';
    void show() => panel('Create region', (double w, double h) {
      void create() {
        if (name.trim().length < 2 || biome.isEmpty) return;
        final String key = freeKey('regions', name, (_) => false);
        try {
          final Pack next = pack.addRegion(file, key, name, weather, loadKey(biome));
          closePanel();
          change(() => history!.edit(next));
          geographyFile('regions/$key.json');
        } catch (e) {
          setState(() => message = problemText(e));
        }
      }

      return stack(<Widget>[
        TextInput(
          label: 'Name',
          value: name,
          autofocus: true,
          onChanged: (String s) => setState(() => name = s),
          onSubmitted: (_) => create(),
        ),
        choiceField(
          'land biome',
          'First land biome',
          biome.isEmpty ? 'Choose' : nameOf(biome).full,
          () => pickChoice('First land biome', biome, fileChoices(index.targets('biomes')), (String s) {
            biome = s;
            show();
          }),
        ),
        group('Rainfall and ponds', flush: true),
        bar(<Widget>[
          for (final String s in climates.keys)
            tool(s, () => setState(() => weather = s), active: weather == s),
        ]),
        bar(<Widget>[
          action('Create region', name.trim().length < 2 || biome.isEmpty ? null : create, primary: true),
          action('Cancel', closePanel),
        ]),
      ]);
    }, fits: true);
    show();
  }

  void planBiome(String region) {
    final plan = BiomePlan(region);
    String? style = 'Forest';
    bool inRegion = false;
    Object? last;
    Pack? sample;
    String? samplePath, previewIssue;
    String choosing = '';
    Widget Function(double, double)? picker;
    void closeChoices() => dismiss = picker = null;
    void show() => panel('Create biome', (w, h) {
      // Keep the live surface mounted while a choice is open.
      Widget pick(
        String title,
        String value,
        Choices choices,
        void Function(String) change,
      ) => choiceButton(
        title,
        choices.find(value)?.name ?? value,
        () => setState(() {
          choosing = title;
          picker = choiceList(
            title,
            choiceCursor(choices, value),
            (String s) => setState(() {
              change(s);
              style = null;
              closeChoices();
            }),
          );
          dismiss = closeChoices;
        }),
        title: title,
        unknown: !choices.has(value),
      );
      Widget choose(
        String title,
        String value,
        Iterable<String> options,
        void Function(String) change,
      ) => pick(title, value, Choices.values(options), change);
      final owner = geographyDimension(pack, plan.region);
      final dimension = pack.read(owner);
      final hydro = objectOrEmpty(dimension['hydrology']);
      final sea = WorldHeight.read(dimension, pack).sea;
      final neighbor = plan.neighbor(pack);
      final String? neighborName = neighbor == null ? null : nameOf('biomes/${neighbor.biome}.json').title;
      String band(int min, int max) =>
          min == max ? 'Y ${sea + min}' : 'Y ${sea + min}–${sea + max}';
      final enabled = flagOr(hydro['enabled'], IrisHydrology.enabled);
      final fluids = activeFluids(hydro);
      final shared = index.sharedFluids(plan.region);
      if (shared != null) fluids.retainAll(shared);
      if (plan.name.trim().isNotEmpty) {
        plan.id = freeKey('biomes', plan.name, (String key) => (plan..id = key).files.any(pack.files.containsKey));
      }
      final issue = plan.error(pack);
      final key = (
        pack,
        plan.region,
        plan.terrain,
        plan.heightShift,
        plan.surface,
        plan.vegetation,
        plan.cover,
        plan.climate,
        plan.derivative,
        plan.cave,
        plan.water,
        plan.enableHydrology,
        plan.waterPlant,
        plan.fluid,
      );
      if (last != key) {
        last = key;
        final example = BiomePlan(plan.region)
          ..id = 'studio-preview'
          ..name = 'Biome preview'
          ..terrain = plan.terrain
          ..heightShift = plan.heightShift
          ..surface = plan.surface
          ..vegetation = plan.vegetation
          ..cover = plan.cover
          ..climate = plan.climate
          ..derivative = plan.derivative
          ..water = plan.water
          ..enableHydrology = plan.enableHydrology
          ..fluid = plan.fluid
          ..waterPlant = plan.waterPlant
          ..cave = plan.cave;
        for (int i = 1; example.files.any(pack.files.containsKey); i++) {
          example.id = 'studio-preview-$i';
        }
        previewIssue = example.error(pack);
        sample = previewIssue == null ? example.build(pack) : null;
        samplePath = example.biomePath;
      }
      final wide = w >= 740;
      final presets = bar([
        for (final s in BiomePlan.presets.keys)
          tool(
            s,
            () => setState(() {
              style = s;
              plan.preset(s);
              closeChoices();
            }),
            active: style == s,
          ),
        Container(
          width: 1,
          height: 18,
          margin: const EdgeInsets.symmetric(horizontal: 7),
          color: paint.border,
        ),
        tool(
          'Biome only',
          () => setState(() => inRegion = false),
          active: !inRegion,
          tip: 'Use the new biome across the entire preview',
        ),
        tool(
          'In region',
          () => setState(() => inRegion = true),
          active: inRegion,
          tip: 'Mix the new biome with the other biomes in ${nameOf(plan.region).title}',
        ),
      ], gap: 2);
      final policy = plan.policy;
      final form = stack([
        if (!wide) presets,
        TextInput(
          label: 'Name',
          value: plan.name,
          onChanged: (s) => setState(() => plan.name = s),
        ),
        pick('Land region', plan.region, fileChoices(index.targets('regions').where((String file) => !hasLand(pack, file))), (s) {
          plan.region = s;
          if (geographyDimension(pack, s) != owner) {
            plan.enableHydrology = false;
            plan.fluid = null;
          } else if (index.sharedFluids(s)?.contains(plan.fluid) == false) {
            plan.fluid = null;
          }
        }),
        choose('Terrain', plan.terrain, terrainShapes.keys, (s) {
          plan.terrain = s;
          plan.heightShift = 0;
        }),
        Row(
          spacing: 4,
          children: [
            Expanded(
              child: inspectorField(
                'Elevation shift',
                plan.heightShift,
                (n) => setState(() => plan.heightShift = n.toInt()),
                live: true,
              ),
            ),
            if (neighbor != null)
              tool(
                'Align height',
                plan.heightShift == neighbor.shift
                    ? null
                    : () => setState(() => plan.heightShift = neighbor.shift),
                tip: 'Match the middle of the terrain range to ${neighborName!}',
              ),
            if (plan.heightShift != 0)
              tool(
                'Reset elevation shift',
                () => setState(() => plan.heightShift = 0),
                icon: ArcaneIcon.undo2,
              ),
          ],
        ),
        hint(
          [
            'Terrain ${band(plan.low, plan.high)}',
            if (neighbor != null)
              '${neighborName!} ${band(neighbor.low, neighbor.high)}',
          ].join('   ·   '),
        ),
        choose(
          'Surface layers',
          plan.surface,
          materialPresets.keys,
          (s) => plan.surface = s,
        ),
        choose('Climate', plan.climate, climates.keys, (s) => plan.climate = s),
        pick(
          'Minecraft biome',
          plan.derivative,
          widget.schemas.values.registry('worldgen/biome'),
          (s) => plan.derivative = s,
        ),
        choose('Object', plan.vegetation, [
          'None',
          ...recipeTemplates,
        ], (s) => plan.vegetation = s),
        choose('Ground cover', plan.cover, [
          'None',
          ...groundCover.keys,
        ], (s) => plan.cover = s),
        choose('Underground', plan.cave, [
          'None',
          ...caveTemplates.keys,
        ], (s) => plan.cave = s),
        rule(),
        if (!enabled)
          _switch(
            label: 'Enable hydrology in ${nameOf(owner).title}',
            value: plan.enableHydrology,
            onChanged: (value) => setState(() => plan.enableHydrology = value),
          ),
        choose('Water policy', plan.water, [
          'From climate',
          ...waterPolicies.keys,
        ], (s) => plan.water = s),
        if (fluids.isNotEmpty)
          choose('Fluid profile', plan.fluid ?? 'Inherit', [
            'Inherit',
            ...fluids,
          ], (s) => plan.fluid = s == 'Inherit' ? null : s),
        choose('Water plants', plan.waterPlant, [
          'Inherit',
          'None',
          ...waterPlants.keys,
        ], (s) => plan.waterPlant = s),
        if (enabled || plan.enableHydrology)
          hint('Rainfall ×${policy['rainfall']}   ·   Pond density ×${policy['pondDensity']}'),
        if ((enabled || plan.enableHydrology) && hydro['density'] == 0)
          hint('Water density is zero in ${nameOf(owner).title}.'),
        if (plan.cave != 'None') hint('Enables carving in ${nameOf(owner).title}.'),
        if (issue != null && plan.name.isNotEmpty)
          Text(issue, color: TextColor.error),
      ], gap: 4);
      Widget body(double height) {
        final previewHeight = wide
            ? height
            : math.min(360.0, math.max(246.0, w * .82));
        final preview = SizedBox(
          height: previewHeight,
          child: sample == null
              ? hint(previewIssue ?? 'Check the biome settings.')
              : _ResourcePreview(
                  this,
                  sample!,
                  samplePath!,
                  seed,
                  previewHeight,
                  false,
                  embedded: true,
                  previewRegion: inRegion ? plan.region : null,
                  key: ValueKey(samplePath),
                ),
        );
        Widget fields() {
          final Widget Function(double, double)? list = picker;
          if (list == null) {
            return scroll(
              wide ? form : stack([form, preview]),
              height,
              id: 'create-biome',
            );
          }
          return stack([
            Row(
              children: [
                Expanded(child: heading(choosing)),
                tool(
                  'Close choices',
                  () => setState(closeChoices),
                  icon: ArcaneIcon.x,
                ),
              ],
            ),
            list(w, math.max(28, height - 36)),
          ], gap: 6);
        }

        return wide
            ? Row(
                spacing: 14,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(width: math.min(392.0, w * .43), child: fields()),
                  Expanded(child: preview),
                ],
              )
            : fields();
      }

      return SizedBox(
        height: h,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 8,
          children: [
            if (wide) presets,
            Expanded(
              child: LayoutBuilder(
                builder: (_, bounds) => body(math.max(1.0, bounds.maxHeight)),
              ),
            ),
            Row(
              spacing: 8,
              children: [
                action(
                  'Create biome',
                  issue == null && picker == null
                      ? () {
                          try {
                            final next = plan.build(pack);
                            closePanel();
                            change(() => history!.edit(next));
                            geographyFile(plan.biomePath);
                          } catch (e) {
                            setState(() => message = problemText(e));
                          }
                        }
                      : null,
                  primary: true,
                ),
                action('Cancel', closePanel),
                Expanded(
                  child: label(
                    '${counted(plan.files.length, 'new file')}   ·   ${nameOf(plan.region).title}',
                    size: 12,
                    muted: true,
                  ),
                ),
              ],
            ),
          ],
        ),
      );
    });
    show();
  }

  Widget buildLimits(_Fields f) {
    final world = WorldHeight.read(f.doc, pack);
    final raw = f.get('dimensionHeight');
    final file = raw is String ? snippetFile('snippet/range', raw) : null;
    return stack([
      rowItem(
        'Edit build limits',
        () => editBuildLimits(f.file),
        text: 'Build limits',
        trailing: label(
          'Y ${world.floor} … ${world.ceiling - 1}',
          mono: true,
          size: 12,
          color: paint.link,
        ),
      ),
      hint('Sea Y ${world.sea}   ·   Logical height ${world.logical}'),
      if (file != null && pack.files.containsKey(file))
        rowItem('Linked height range', () => openResource(file), text: nameOf(file).full),
      if (world.issue case final issue?) hint(issue),
    ], gap: 4);
  }

  void editBuildLimits(String file) {
    final doc = pack.read(file);
    final original = WorldHeight.read(doc, pack);
    final linked = doc['dimensionHeight'] is String;
    var floor = original.floor, ceiling = original.ceiling;
    var logical = original.logical, sea = original.sea;
    var full = logical == original.span;
    var override = !linked;
    void resize(int bottom, int top) => setState(() {
      floor = bottom;
      ceiling = top;
      if (full && top > bottom) logical = top - bottom;
    });
    panel('Build limits', (w, h) {
      final value = WorldHeight(floor, ceiling, logical, sea);
      final span = value.span;
      final boundsChanged =
          original.boundsIssue != null ||
          original.floor != floor ||
          original.ceiling != ceiling;
      final issue = linked && boundsChanged && !override
          ? 'Choose a local range to replace the linked limits.'
          : value.issue;
      final canSetSea = value.minSea <= value.maxSea;
      final outside = sea < value.minSea || sea > value.maxSea;
      final needsSea =
          outside && (sea != original.sea || boundsChanged && canSetSea);
      final changed =
          boundsChanged ||
          original.logicalError != null ||
          original.logical != logical ||
          original.sea != sea;
      Widget endpoint(String title, int y, void Function(int) change) => Row(
        spacing: 4,
        children: [
          Expanded(
            child: inspectorField(
              title,
              y,
              (n) => change(n.toInt()),
              width: 78,
              live: true,
            ),
          ),
          tool(
            'Lower $title',
            () => change(((y - 1) / IrisDimensionType.HEIGHT_STEP).floor() * IrisDimensionType.HEIGHT_STEP),
            icon: ArcaneIcon.chevronDown,
          ),
          tool(
            'Raise $title',
            () => change(((y + 1) / IrisDimensionType.HEIGHT_STEP).ceil() * IrisDimensionType.HEIGHT_STEP),
            icon: ArcaneIcon.chevronUp,
          ),
        ],
      );
      return scroll(
        stack([
          label(nameOf(file).full, size: 12, muted: true),
          if (linked) ...[
            if (snippetFile('snippet/range', '${doc["dimensionHeight"]}') case final String range)
              label(nameOf(range).full, wrap: true, size: 12),
            _switch(
              label: 'Use a local height range',
              value: override,
              onChanged: (v) {
                setState(() => override = v);
                if (!v) resize(original.floor, original.ceiling);
              },
            ),
          ],
          if (override) ...[
            bar([
              for (final (name, low, high) in const [
                ('Standard', PackLimits.DEFAULT_MIN_Y, PackLimits.DEFAULT_MAX_Y),
                ('Classic', 0, 256),
                ('Deep', -256, 320),
                ('Tall', -64, 512),
              ])
                tool(
                  name,
                  () => resize(low, high),
                  active: floor == low && ceiling == high,
                ),
            ]),
            endpoint('Floor', floor, (v) => resize(v, ceiling)),
            endpoint('Ceiling', ceiling, (v) => resize(floor, v)),
          ],
          if (value.boundsIssue == null) ...[
            label(
              'Y $floor … ${ceiling - 1}   ·   $span blocks',
              mono: true,
              size: 12,
            ),
            hint('Steps of ${IrisDimensionType.HEIGHT_STEP} blocks'),
            rule(),
            inspectorField(
              'Sea level',
              sea,
              (v) => setState(() => sea = v.toInt()),
              width: 100,
              live: true,
            ),
            if (canSetSea && value.minSea < value.maxSea)
              Slider(
                label: 'Sea level Y',
                min: value.minSea.toDouble(),
                max: value.maxSea.toDouble(),
                value: sea.clamp(value.minSea, value.maxSea).toDouble(),
                onChanged: (v) => setState(() => sea = v.round()),
              ),
            if (outside) ...[
              hint(
                canSetSea
                    ? 'Sea level Y ${value.minSea} to ${value.maxSea}'
                    : 'Outside Y ${IrisDimension.fluidHeightRange.min} to ${IrisDimension.fluidHeightRange.max}',
              ),
              if (canSetSea)
                bar([
                  tool(
                    'Fit sea level',
                    () => setState(
                      () => sea = sea.clamp(value.minSea, value.maxSea),
                    ),
                  ),
                ]),
            ] else
              hint(
                'Water surface at Y $sea   ·   ${counted(ceiling - sea - 1, 'block')} above',
              ),
            rule(),
            _switch(
              label: 'Use full height for teleportation',
              value: full && logical == span,
              onChanged: (v) => setState(() {
                full = v;
                if (v) logical = span;
              }),
            ),
            inspectorField(
              'Logical height',
              logical,
              (v) => setState(() {
                full = false;
                logical = v.toInt();
              }),
              width: 110,
              live: true,
            ),
            hint('0 to $span blocks above the floor'),
          ],
          if (issue != null) Text(issue, color: TextColor.error),
          bar([
            action(
              'Apply limits',
              issue != null || !changed || needsSea
                  ? null
                  : () {
                      closePanel();
                      mutate(
                        (latest) => value.apply(latest, original),
                        resource: file,
                      );
                    },
              primary: true,
            ),
            action('Cancel', closePanel, quiet: true),
          ]),
        ], gap: 8),
        h,
      );
    });
  }
}
