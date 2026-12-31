part of 'studio.dart';

/// Where the regions and biomes of a file lie, and what it assigns to them.
extension _GeographyDesign on _Studio {
  Widget geographyDesign(double w, double h) {
    final Json doc = pack.read(path);
    final _Fields f = _Fields(this, doc);
    final bool dimension = fileType == 'dimensions', biome = fileType == 'biomes';
    final bool elsewhere = fileType == 'regions' && doc.containsKey('land');
    return splitView(
      w,
      h,
      // Where the settings come below it, the picture leaves room to scroll to them.
      _ResourcePreview(this, pack, path, seed, w < 622 ? math.min(h, w + 64) : h, false, key: ValueKey<String>(path)),
      stack(<Widget>[
        f.text('name'),
        if (!biome) _ShareRows(geographyOf(pack, path), _shares, key: ValueKey<String>('shares/$path')),
        if (biome) vegetationEditor(f) else if (!dimension) objectsEditor(f, 'Objects'),
        rule(),
        if (dimension) ...<Widget>[
          assignmentList(f, 'regions', 'Regions'),
          group('World settings'),
          buildLimits(f),
          f.options('environment', IrisDimension.environment),
          f.toggle('decorate', IrisDimension.decorate),
          group('Geography'),
          f.number('landChance', IrisDimension.landChance),
          f.number('continentZoom', IrisDimension.continentZoom),
          f.number('regionZoom', IrisDimension.regionZoom),
          f.number('biomeZoom', IrisDimension.biomeZoom),
          f.number('landZoom', IrisDimension.landZoom),
          f.number('seaZoom', IrisDimension.seaZoom),
          f.style('regionStyle', IrisDimension.regionStyle),
          f.style('continentalStyle', IrisDimension.continentalStyle),
          f.style('caveBiomeStyle', IrisDimension.caveBiomeStyle),
          caveEditor(f),
          spawnList(f),
          f.toggle('carvingEnabled', IrisDimension.carvingEnabled),
        ] else ...<Widget>[
          f.number('rarity', biome ? IrisBiome.rarity : IrisRegion.rarity),
          if (!biome) ...<Widget>[
            loadPart(_LaterPart.land, 28, () => land_desk.drawRegionLand(this)),
            if (!elsewhere) ...<Widget>[
              for (final (String key, String title) in const <(String, String)>[
                ('landBiomes', 'Land biomes'),
                ('seaBiomes', 'Sea biomes'),
                ('shoreBiomes', 'Shore biomes'),
                ('caveBiomes', 'Cave biomes'),
              ])
                assignmentList(f, key, title),
              caveEditor(f),
              spawnList(f),
              group('Biome scale'),
              f.number('landBiomeZoom', IrisRegion.landBiomeZoom),
              f.number('seaBiomeZoom', IrisRegion.seaBiomeZoom),
              f.number('shoreBiomeZoom', IrisRegion.shoreBiomeZoom),
              f.number('caveBiomeZoom', IrisRegion.caveBiomeZoom),
              f.number('shoreMinimumWidth', IrisRegion.shoreMinimumWidth, title: 'Shore width'),
            ],
          ] else ...<Widget>[
            f.options('derivative', IrisBiome.derivative, title: 'Biome'),
            f.options(
              'vanillaDerivative',
              '${f.get('derivative', IrisBiome.derivative)}',
              title: 'Vanilla biome',
            ),
            terrainEditor(f),
            caveEditor(f),
            spawnList(f),
            assignmentList(f, 'children', index.caveBiomes.contains(path) ? 'Rooms' : 'Children'),
            if (f.get('children') case <dynamic>[_, ...]) ...<Widget>[
              f.number('childShrinkFactor', IrisBiome.childShrinkFactor, title: 'Shrink'),
              f.style('childStyle', IrisBiome.childStyle),
            ],
          ],
          if (!elsewhere) climateEditor(f),
        ],
      ], gap: 7),
      width: (w * .32).clamp(350.0, 470.0),
      id: 'geography-$path',
    );
  }

  /// The regions or biomes on the map. Those that are files of the pack open.
  Widget _shares(List<Share> shares) => bar(<Widget>[
    for (final Share share in shares.take(12))
      if (pack.files.containsKey(share.subject.path))
        _Press(
          'Locate ${share.subject.path}',
          () => geographyFile(share.subject.path),
          child: _shareLabel(share),
        )
      else
        _shareLabel(share),
  ]);

  /// The caves of a place, and what they do to those of the place around it.
  Widget caveEditor(_Fields f) => stack(<Widget>[
    f.references('caves', 'caves', single: 'cave'),
    f.options('caveMode', IrisDimension.caveMode),
  ], gap: 4);

  Widget spawnList(_Fields f) => f.references('entitySpawners', 'spawners', title: 'Spawns', single: 'spawn group');

  Widget _shareLabel(Share share) => Row(
    mainAxisSize: MainAxisSize.min,
    spacing: 6,
    children: <Widget>[
      Container(width: 10, height: 10, color: Color(0xff000000 | share.subject.color)),
      label('${share.subject.name}  ${(share.fraction * 100).toStringAsFixed(1)}%', size: 12),
    ],
  );

  Widget assignmentList(_Fields f, String field, String title) {
    final kind = field == 'regions' ? 'regions' : 'biomes';
    final name = kind == 'regions' ? 'region' : 'biome';
    final rows = f.get(field);
    final required = field == 'regions' || field == 'landBiomes';
    final weighted = rows is List && rows.any((v) => v is Json);
    Widget row(int i, dynamic entry) {
      final key = entry is Json ? entry[name] : entry;
      final file = '$kind/$key.json';
      final int even = kind == 'regions' ? IrisRegionEntry.weight : IrisBiomeEntry.weight;
      final weight = entry is Json ? entry['weight'] ?? even : even;
      return Row(
        spacing: 3,
        children: [
          Expanded(
            child: rowItem(
              'Design $field ${nameOf(file).full}',
              () => geographyFile(file),
              text: nameOf(file).full,
              leading: fileIcon(file),
            ),
          ),
          SizedBox(
            width: 68,
            child: inspectorField(
              '$field ${i + 1} weight',
              weight,
              (v) => f.update((d) {
                final list = d[field], old = list[i];
                list[i] = <String, dynamic>{
                  if (old is Json) ...old else name: old,
                  'weight': v,
                };
              }),
              title: '×',
              width: 10,
              min: Weighted.MIN_WEIGHT,
              max: Weighted.MAX_WEIGHT,
            ),
          ),
          if (entry is Json)
            tool(
              'Use rarity for $field ${i + 1}',
              () => f.update((d) => d[field][i] = key),
              icon: ArcaneIcon.undo2,
            ),
          if (i > 0)
            tool(
              'Move up $field ${i + 1}',
              () => f.update((d) {
                final list = d[field] as List;
                list.insert(i - 1, list.removeAt(i));
              }),
              icon: ArcaneIcon.chevronsUp,
            ),
          if (!required || rows.length > 1)
            tool(
              'Remove $field ${i + 1}',
              () => f.removeAt(field, i),
              icon: ArcaneIcon.x,
            ),
        ],
      );
    }

    return stack([
      Row(
        children: [
          Expanded(child: group(title)),
          tool(
            'Add $field',
            () => f.addReference(field, kind, title: title),
            icon: ArcaneIcon.plus,
          ),
          if (rows is List && rows.isNotEmpty)
            tool(
              'Edit $field list',
              () => f.open(field),
              icon: ArcaneIcon.pencil,
            ),
        ],
      ),
      if (rows is List)
        for (final (i, item) in rows.indexed) row(i, item),
      if (rows is List && rows.isNotEmpty)
        hint(weighted ? 'By weight' : 'By rarity'),
      if (rows is! List || rows.isEmpty)
        bar([
          action(
            'Choose $title',
            () => f.addReference(field, kind, title: title),
          ),
        ]),
    ], gap: 3);
  }

  Widget climateEditor(_Fields f) {
    final policy = f.child('hydrologyPolicy');
    return stack([
      group('Local climate'),
      if (f.get('hydrologyPolicy') is String)
        rowItem('Linked policy', () => f.open('hydrologyPolicy'))
      else ...[
        bar([
          for (final name in climates.keys)
            tool(
              name,
              () => policy.update((d) => d.addAll(climatePolicy(name))),
              active:
                  policy.get('rainfall') == climates[name]!.$1 &&
                  policy.get('pondDensity') == climates[name]!.$2,
            ),
        ]),
        policy.number('rainfall', 1),
        policy.number('pondDensity', 1),
      ],
    ], gap: 5);
  }

  Widget terrainEditor(_Fields f) {
    final Object? rows = f.get('generators');
    final int sea = WorldHeight.read(pack.read(geographyDimension(pack, path)), pack).sea;
    Widget heights(Json entry) {
      final num low = numberOr(entry['min'], IrisBiomeGeneratorLink.min), high = numberOr(entry['max'], IrisBiomeGeneratorLink.max);
      return hint(low > high ? 'Minimum exceeds maximum.' : 'Y ${plain(sea + low)} to ${plain(sea + high)} at sea level $sea');
    }

    return stack(<Widget>[
      group('Terrain offsets'),
      if (rows is List)
        for (final (int i, Object? entry) in rows.indexed)
          if (entry is Json) ...<Widget>[
            f.child('generators').child(i, prefix: 'Terrain ${i + 1}').reference('generator', 'generators', title: 'Terrain shape', optional: false),
            for (final (String key, num fallback) in const <(String, num)>[
              ('min', IrisBiomeGeneratorLink.min),
              ('max', IrisBiomeGeneratorLink.max),
            ])
              f.child('generators').child(i, prefix: 'Terrain ${i + 1}').number(key, fallback),
            heights(entry),
          ] else
            rowItem('$entry', () => f.open('generators')),
      bar(<Widget>[
        action(
          'Add terrain shape',
          () => f.addReference(
            'generators',
            'generators',
            unique: false,
            wrap: (String key) => <String, dynamic>{'generator': key, 'min': 2, 'max': 8},
          ),
        ),
      ]),
    ], gap: 4);
  }

  /// What a place puts on its land. The plus chooses one of the objects or makes the first one.
  Widget objectsEditor(_Fields f, String title, {bool cave = false}) => stack(<Widget>[
    Row(children: <Widget>[
      Expanded(child: group(title)),
      tool('Add object', () => addPlacement(f), icon: ArcaneIcon.plus),
    ]),
    ...placementRows(f, cave: cave),
  ], gap: 5);

  Widget vegetationEditor(_Fields f) {
    final rows = f.get('decorators');
    final links = index.uses[path] ?? [];
    final bool cave = index.caveBiomes.contains(path);
    return stack([
      objectsEditor(f, 'Vegetation and objects', cave: cave),
      for (final file
          in links
              .where((Link link) => !link.trail.contains('place'))
              .map((e) => e.to)
              .toSet()
              .where(
                (p) => p.startsWith('procedural/') || p.startsWith('objects/'),
              ))
        rowItem(
          'Design ${nameOf(file).full}',
          () => geographyFile(file),
          leading: fileIcon(file),
          text: nameOf(file).full,
          trailing: ArcaneIcon.externalLink(size: IconSize.xs),
        ),
      bar([
        if (cave)
          action(
            'Add cave growth',
            () => pickChoice(
              'Cave growth',
              '',
              Choices.of([
                for (final MapEntry<String, Json> e in caveGrowth.entries)
                  Choice(e.key, words('${e.value['partOf'] ?? IrisDecorator.partOf}'.toLowerCase())),
              ]),
              (String s) => addDecorator(f, caveGrowth[s]!),
              art: (Choice choice) {
                final Json first = (caveGrowth[choice.key]!['palette'] as List<Json>).first;
                return blockIcon(first['block'], 32, blockStates(first['block'], first['data']));
              },
            ),
          )
        else
          action(
            'Add ground cover',
            () => pickChoice(
              'Ground cover',
              '',
              Choices.of([
                for (final e in groundCover.entries)
                  Choice(e.key, e.value.$2.join(' · ')),
              ]),
              (s) => addDecorator(f, coverRecipe(s)),
            ),
          ),
        if (rows is List && rows.isNotEmpty)
          tool('All decorators', () => f.open('decorators')),
      ]),
      ...decoratorRows(f, 'Cover', cave: cave),
    ], gap: 5);
  }
}
