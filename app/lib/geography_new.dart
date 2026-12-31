part of 'studio.dart';

/// What the plus of Regions and Biomes opens.
extension _GeographyNew on _Studio {
  void newRegion() {
    String name = '', weather = '', biome = '';
    bool opened = false;
    String dimension = fileType == 'dimensions' ? path : pack.dimension;
    if (pack.firstLandBiome(dimension) case final String key?) biome = 'biomes/$key.json';
    void show() => panel('New region', (double w, double h) {
      final bool first = !opened;
      opened = true;
      final bool ready = name.trim().length > 1;
      void create() {
        if (!ready) return;
        final String key = freeKey('regions', name, (_) => false);
        try {
          final Pack next = pack.addRegion(
            key,
            name,
            dimension: dimension.isEmpty ? null : dimension,
            climate: weather.isEmpty ? null : weather,
            biome: biome.isEmpty ? null : loadKey(biome),
          );
          closePanel();
          change(() => history!.edit(next));
          geographyFile('regions/$key.json');
        } catch (e) {
          setState(() => message = problemText(e));
        }
      }

      Widget file(String title, String value, String type, void Function(String file) take) => choiceField(
        title.toLowerCase(),
        title,
        value.isEmpty ? 'None' : nameOf(value).full,
        () => pickChoice(title, value, _orNone(fileChoices(index.targets(type))), (String file) {
          take(file);
          show();
        }),
      );
      return form(h, <Widget>[
        TextInput(
          label: 'Name',
          value: name,
          autofocus: first,
          size: ComponentSize.sm,
          onChanged: (String text) => setPanel(() => name = text),
          onSubmitted: (_) => create(),
        ),
        file('Dimension', dimension, 'dimensions', (String file) => dimension = file),
        file('First land biome', biome, 'biomes', (String file) => biome = file),
        choiceField(
          'rainfall and ponds',
          'Rainfall and ponds',
          weather.isEmpty ? 'None' : weather,
          () => pickChoice('Rainfall and ponds', weather, _orNone(Choices.values(climates.keys)), (String climate) {
            weather = climate;
            show();
          }),
        ),
      ], <Widget>[
        action('Create', ready ? create : null, primary: true),
        action('My templates', () => templateLibrary(type: 'regions')),
        action('Cancel', closePanel, quiet: true),
      ]);
    }, fits: true);
    show();
  }

  Choices _orNone(Choices choices) => Choices.of(<Choice>[const Choice('', '', null, 'None'), ...choices.items]);

  void newBiome() {
    final List<String> regions = <String>[
      for (final String file in index.targets('regions'))
        if (!hasLand(pack, file)) file,
    ];
    final BiomePlan plan = BiomePlan(regions.contains(path) ? path : '')..start = Foundation.blank.title;
    bool inRegion = false, opened = false;
    Object? last;
    Pack? sample;
    String? samplePath, previewIssue;
    String choosing = '';
    Widget Function(double, double)? picker;
    void closeChoices() => dismiss = picker = null;
    panel('New biome', (w, h) {
      final bool first = !opened;
      opened = true;
      // Keep the live surface mounted while a choice is open.
      Widget pick(String title, String value, Choices choices, void Function(String) change) => choiceButton(
        title,
        choices.find(value)?.name ?? value,
        () => setPanel(() {
          choosing = title;
          picker = choiceList(
            title,
            choiceCursor(choices, value),
            (String s) => setPanel(() {
              change(s);
              closeChoices();
            }),
          );
          dismiss = closeChoices;
        }),
        title: title,
        unknown: !choices.has(value),
      );
      Widget choose(String title, String value, Iterable<String> options, void Function(String) change) =>
          pick(title, value, Choices.values(options), change);
      final owner = plan.region.isEmpty ? pack.dimension : geographyDimension(pack, plan.region);
      final dimension = pack.read(owner);
      final hydro = objectOrEmpty(dimension['hydrology']);
      final sea = WorldHeight.read(dimension, pack).sea;
      final neighbor = plan.neighbor(pack);
      final String? neighborName = neighbor == null ? null : nameOf('biomes/${neighbor.biome}.json').title;
      String band(int min, int max) => min == max ? 'Y ${sea + min}' : 'Y ${sea + min}–${sea + max}';
      final enabled = flagOr(hydro['enabled'], IrisHydrology.enabled);
      final fluids = activeFluids(hydro);
      final shared = plan.region.isEmpty ? null : index.sharedFluids(plan.region);
      if (shared != null) fluids.retainAll(shared);
      if (plan.name.trim().isNotEmpty) {
        plan.id = freeKey('biomes', plan.name, (String key) => (plan..id = key).files.any(pack.files.containsKey));
      }
      final issue = plan.error(pack);
      final key = (
        pack,
        plan.start,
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
          ..start = plan.start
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
      final Widget view = bar(<Widget>[
        for (final bool each in const <bool>[false, true])
          tool(each ? 'In region' : 'Biome only', () => setPanel(() => inRegion = each), active: each == inRegion, tab: true),
      ], gap: 2);
      final policy = plan.policy;
      final form = stack([
        TextInput(
          label: 'Name',
          value: plan.name,
          autofocus: first,
          size: ComponentSize.sm,
          onChanged: (s) => setPanel(() => plan.name = s),
        ),
        choose('Start with', plan.start, <String>{Foundation.blank.title, ...BiomePlan.presets.keys, ...BiomePlan.styles.keys}, (String start) {
          if (BiomePlan.presets.containsKey(start)) {
            plan.preset(start);
          } else {
            plan.start = start;
          }
          if (plan.planned && plan.region.isEmpty) plan.region = regions.firstOrNull ?? '';
        }),
        pick('Land region', plan.region, plan.planned ? fileChoices(regions) : _orNone(fileChoices(regions)), (s) {
          plan.region = s;
          if (s.isEmpty) {
            inRegion = false;
          } else if (geographyDimension(pack, s) != owner) {
            plan.enableHydrology = false;
            plan.fluid = null;
          } else if (index.sharedFluids(s)?.contains(plan.fluid) == false) {
            plan.fluid = null;
          }
        }),
        if (plan.planned) ...<Widget>[
          choose('Terrain', plan.terrain, terrainShapes.keys, (s) {
            plan.terrain = s;
            plan.heightShift = 0;
          }),
          Row(
            spacing: 4,
            children: [
              Expanded(
                child: inspectorField('Elevation shift', plan.heightShift, (n) => setPanel(() => plan.heightShift = n.toInt()), live: true),
              ),
              if (neighbor != null)
                tool(
                  'Align height',
                  plan.heightShift == neighbor.shift ? null : () => setPanel(() => plan.heightShift = neighbor.shift),
                  tip: 'Match the middle of the terrain range to ${neighborName!}',
                ),
              if (plan.heightShift != 0) tool('Reset elevation shift', () => setPanel(() => plan.heightShift = 0), icon: ArcaneIcon.undo2),
            ],
          ),
          hint(
            [
              'Terrain ${band(plan.low, plan.high)}',
              if (neighbor != null) '${neighborName!} ${band(neighbor.low, neighbor.high)}',
            ].join('   ·   '),
          ),
          choose('Surface layers', plan.surface, materialPresets.keys, (s) => plan.surface = s),
          choose('Climate', plan.climate, climates.keys, (s) => plan.climate = s),
          pick('Minecraft biome', plan.derivative, widget.schemas.values.registry('worldgen/biome'), (s) => plan.derivative = s),
          choose('Object', plan.vegetation, ['None', ...recipeTemplates], (s) => plan.vegetation = s),
          choose('Ground cover', plan.cover, ['None', ...groundCover.keys], (s) => plan.cover = s),
          choose('Underground', plan.cave, ['None', ...caveTemplates.keys], (s) => plan.cave = s),
          rule(),
          if (!enabled)
            _switch(
              label: 'Enable hydrology in ${nameOf(owner).title}',
              value: plan.enableHydrology,
              onChanged: (value) => setPanel(() => plan.enableHydrology = value),
            ),
          choose('Water policy', plan.water, ['From climate', ...waterPolicies.keys], (s) => plan.water = s),
          if (fluids.isNotEmpty)
            choose('Fluid profile', plan.fluid ?? 'Inherit', ['Inherit', ...fluids], (s) => plan.fluid = s == 'Inherit' ? null : s),
          choose('Water plants', plan.waterPlant, ['Inherit', 'None', ...waterPlants.keys], (s) => plan.waterPlant = s),
          if (enabled || plan.enableHydrology) hint('Rainfall ×${policy['rainfall']}   ·   Pond density ×${policy['pondDensity']}'),
          if ((enabled || plan.enableHydrology) && hydro['density'] == 0) hint('Water density is zero in ${nameOf(owner).title}.'),
          if (plan.cave != 'None') hint('Enables carving in ${nameOf(owner).title}.'),
        ],
        if (issue != null && plan.name.isNotEmpty) Text(issue, color: TextColor.error),
      ], gap: 4);
      Widget body(double height) {
        final previewHeight = wide ? height : math.min(360.0, math.max(246.0, w * .82));
        final double top = plan.region.isEmpty ? 0 : 34;
        final preview = stack(<Widget>[
          if (top > 0) view,
          SizedBox(
            height: previewHeight - top,
            child: sample == null
                ? hint(previewIssue ?? 'Check the biome settings.')
                : _ResourcePreview(
                    this,
                    sample!,
                    samplePath!,
                    seed,
                    previewHeight - top,
                    false,
                    previewRegion: inRegion ? plan.region : null,
                    key: ValueKey(samplePath),
                  ),
          ),
        ], gap: 0);
        Widget fields() {
          final Widget Function(double, double)? list = picker;
          if (list == null) {
            return scroll(wide ? form : stack([form, preview]), height, id: 'create-biome');
          }
          return stack([
            Row(
              children: [
                Expanded(child: heading(choosing)),
                tool('Close choices', () => setPanel(closeChoices), icon: ArcaneIcon.x),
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
            Expanded(child: LayoutBuilder(builder: (_, bounds) => body(math.max(1.0, bounds.maxHeight)))),
            Row(
              spacing: 8,
              children: [
                action(
                  'Create',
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
                action('My templates', () => templateLibrary(type: 'biomes')),
                action('Cancel', closePanel, quiet: true),
                Expanded(child: label(counted(plan.files.length, 'new file'), size: 12, muted: true)),
              ],
            ),
          ],
        ),
      );
    });
  }
}
