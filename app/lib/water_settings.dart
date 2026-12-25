part of 'studio.dart';

/// The settings of the water in a dimension, one tab each.
extension _WaterSettings on _Studio {
  Widget waterClimate(_Fields f) {
    final c = f.child('climate', prefix: 'Climate'),
        d = f.child('drainage'),
        b = f.child('deformation');
    return stack([
      f.toggle('enabled', IrisHydrology.enabled, 'Enable hydrology'),
      f.number('density', IrisHydrology.density, title: 'Water density'),
      group('Wet and dry zones', flush: true),
      c.toggle('enabled', IrisHydrologyClimate.enabled, 'Climate zones'),
      c.style('style', IrisHydrologyClimate.style, title: 'Climate'),
      c.number('dryness', IrisHydrologyClimate.dryness),
      c.number('transition', IrisHydrologyClimate.transition),
      c.number('dryRainfall', IrisHydrologyClimate.dryRainfall),
      group('Drainage', flush: true),
      d.number('breachDepth', IrisHydrologyDrainage.breachDepth),
      d.number('headRelief', IrisHydrologyDrainage.headRelief),
      d.toggle('wetnessThinning', IrisHydrologyDrainage.wetnessThinning),
      d.number('minHeadKeep', IrisHydrologyDrainage.minHeadKeep),
      d.number('fillEpsilon', IrisHydrologyDrainage.fillEpsilon),
      d.number('saturationCatchment', IrisHydrologyDrainage.saturationCatchment, title: 'Flow limit'),
      group('Terrain shaping', flush: true),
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
      return hint('No shared fluid');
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
      group('Water plants', flush: true),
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
        hint('No plants'),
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
      group('Estuary', flush: true),
      estuary.number('length', IrisHydrologyEstuary.length),
      estuary.number('flare', IrisHydrologyEstuary.flare),
      group('Delta', flush: true),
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
      group('Bends', flush: true),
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
      group('Bed', flush: true),
      bed.options('shape', IrisHydrologyBed.shape),
      bed.number('noise', IrisHydrologyBed.noise),
      group('Source', flush: true),
      source.number('growth', IrisHydrologySource.growth),
      source.number('minLength', IrisHydrologySource.minLength),
      if (contoured(tier)) ...[
        group('Contour', flush: true),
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
      group('Natural ponds', flush: true),
      n.toggle('enabled', IrisPondNatural.enabled, 'Fill hollows'),
      n.number('keep', IrisPondNatural.keep),
      n.number('minArea', IrisPondNatural.minArea),
      n.number('maxArea', IrisPondNatural.maxArea),
      n.number('minDepth', IrisPondNatural.minDepth),
      group('Seeded ponds', flush: true),
      s.toggle('enabled', IrisPondSeeded.enabled, 'Cut new ponds'),
      s.number('density', IrisPondSeeded.density),
      s.pair('radius', IrisPondSeeded.radius, min: 1),
      s.pair('depth', IrisPondSeeded.depth, min: 1),
      s.number('maxSlope', IrisPondSeeded.maxSlope),
      s.toggle('alongChannels', IrisPondSeeded.alongChannels),
      s.pair('channelSpacing', IrisPondSeeded.channelSpacing, min: 1),
      group('Lakes', flush: true),
      lakes.toggle('enabled', IrisHydrologyLakes.enabled, 'Fill lakes'),
      lakes.number('minArea', IrisHydrologyLakes.minArea),
      lakes.number('maxArea', IrisHydrologyLakes.maxArea),
      group('Water level', flush: true),
      p.pair('freeboard', IrisHydrologyPonds.freeboard, min: 0),
      p.number('dryDrawdown', IrisHydrologyPonds.dryDrawdown),
      d.toggle('enabled', IrisPondDams.enabled, 'Raise dams'),
      d.number('maxRaise', IrisPondDams.maxRaise),
      group('Shore shape', flush: true),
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
      group('Sea inlets', flush: true),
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
      group('Grottos', flush: true),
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
      group('Sinking rivers', flush: true),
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
      group('Cave pools', flush: true),
      if (!flagOr(dimension['carvingEnabled'], IrisDimension.carvingEnabled))
        hint('Carving is off in ${nameOf(pack.dimension).title}.'),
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
      group('Wall springs', flush: true),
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
