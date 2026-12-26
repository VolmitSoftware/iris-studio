part of 'studio.dart';

/// Where the regions and biomes of a file lie, and what it assigns to them.
extension _GeographyDesign on _Studio {
  Widget geographyDesign(double w, double h) {
    final Json doc = pack.read(path);
    final f = _Fields(this, doc);
    final dimension = fileType == 'dimensions', biome = fileType == 'biomes';
    final bool elsewhere = fileType == 'regions' && doc.containsKey('land');
    geography.update(this, path);
    final WorldMap? map = geography.map;
    final wide = w >= 680;
    final height = wide ? math.max(150.0,h - (dimension ? 98 : 140)) : math.max(150.0,h*.5);
    final title = dimension
        ? 'Region assignments'
        : 'Biome assignments';
    return splitView(
      w,
      h,
      biome ? _ResourcePreview(this, pack, path, seed,
          h, false, embedded: true,
          key: ValueKey(path)) : inset(
        stack([
          Row(children:[
            Expanded(child:label(nameOf(path).title,bold:true)),
            if (dimension)
              tool('Create region', () => createRegion(path))
            else if (!biome && !elsewhere)
              tool('Create biome', () => planBiome(path)),
            tool('Fit map',()=>setState((){
              geography.fit++;
              geography.area=(x:0,z:0,span:3072.0);
            }),icon:ArcaneIcon.maximize),
            tool('Save as template', () => saveTemplate(path),icon:ArcaneIcon.save),
          ]),
          rule(),
          if (!dimension && !biome)
            bar([
              for (final (key, title) in [
                ('BIOME_LAND', 'Land'),
                ('BIOME_SEA', 'Sea'),
                ('CAVE_LAND', 'Cave'),
              ])
                tool(
                  title,
                  () => setState(() => geography.layer = key),
                  active: geography.layer == key,
                ),
          ]),
          if (geography.error.isNotEmpty) problemLine(geography.error, geography.problem),
          if (map != null)
            LayoutBuilder(builder:(_,bounds)=>_FieldView(map.image,title,bounds.maxWidth,height,
              (x:map.request.x,z:map.request.z,span:map.request.scale*map.request.size),
              (area)=>setState(()=>geography.area=area),
              key:ValueKey((path,geography.fit)),overscan:1.28))
          else if (geography.error.isEmpty)
            _RegionLoader('Sampling…',height),
          hint(
            [title,?map?.progress,'Seed $seed'].join('   ·   '),
          ),
        ],gap:7),
      ),
      stack([
        f.text('name'),
          if (map != null)
            bar([
              for (final Share share in map.shares.take(12))
                if (pack.files.containsKey(share.subject.path))
                  _Press(
                    'Locate ${share.subject.path}',
                    () => geographyFile(share.subject.path),
                    child: _shareLabel(share),
                  )
                else
                  _shareLabel(share),
            ]),
          if (biome) vegetationEditor(f),
          rule(),
        if (dimension) ...[
          assignmentList(f, 'regions', 'Regions'),
          group('World settings'),
          buildLimits(f),
          f.options('environment', IrisDimension.environment),
          f.toggle('decorate', IrisDimension.decorate),
          f.toggle('carvingEnabled', IrisDimension.carvingEnabled),
          group('Geography'),
          f.number('landChance', IrisDimension.landChance),
          f.number('continentZoom', IrisDimension.continentZoom),
          f.number('regionZoom', IrisDimension.regionZoom),
          f.number('biomeZoom', IrisDimension.biomeZoom),
          f.number('landZoom', IrisDimension.landZoom),
          f.number('seaZoom', IrisDimension.seaZoom),
          f.style('regionStyle', IrisDimension.regionStyle),
          f.style('continentalStyle', IrisDimension.continentalStyle),
          f.style('caveBiomeStyle', IrisDimension.caveBiomeStyle, title: 'Cave biomes'),
        ] else ...[
          f.number('rarity', biome ? IrisBiome.rarity : IrisRegion.rarity),
          if (!biome) ...[
            loadPart(_LaterPart.land, 28, () => land_desk.drawRegionLand(this)),
            if (!elsewhere) ...[
              for (final (key, title) in [
                ('landBiomes', 'Land biomes'),
                ('seaBiomes', 'Sea biomes'),
                ('shoreBiomes', 'Shore biomes'),
                ('caveBiomes', 'Cave biomes'),
              ])
                assignmentList(f, key, title),
              group('Biome scale'),
              f.number('landBiomeZoom', IrisRegion.landBiomeZoom),
              f.number('seaBiomeZoom', IrisRegion.seaBiomeZoom),
              f.number('shoreBiomeZoom', IrisRegion.shoreBiomeZoom),
              f.number('caveBiomeZoom', IrisRegion.caveBiomeZoom),
              f.number('shoreMinimumWidth', IrisRegion.shoreMinimumWidth, title: 'Shore width'),
            ],
          ] else ...[
            f.options('derivative', IrisBiome.derivative, title: 'Biome'),
            f.options(
              'vanillaDerivative',
              '${f.get('derivative', IrisBiome.derivative)}',
              title: 'Vanilla biome',
            ),
            terrainEditor(f),
            f.references('caves', 'caves', single: 'cave'),
            assignmentList(f, 'children', index.caveBiomes.contains(path) ? 'Rooms' : 'Children'),
            if (f.get('children') case <dynamic>[_, ...]) ...[
              f.number('childShrinkFactor', IrisBiome.childShrinkFactor, title: 'Shrink'),
              f.style('childStyle', IrisBiome.childStyle, title: 'Child'),
            ],
          ],
          if (!elsewhere) climateEditor(f),
        ],
        rule(),
        assistant(fileType),
      ], gap: 7),
      width: (w*.32).clamp(350.0,470.0),
      id: 'geography-$path',
    );
  }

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
    final rows = f.get('generators');
    return stack([
      group('Terrain offsets'),
      if (rows is List)
        for (final (i, entry) in rows.indexed)
          if (entry is Json) ...[
            f
                .child('generators')
                .child(i, prefix: 'Terrain ${i + 1}')
                .reference('generator', 'generators', optional: false),
            for (final (String key, num fallback) in const [
              ('min', IrisBiomeGeneratorLink.min),
              ('max', IrisBiomeGeneratorLink.max),
            ])
              f
                  .child('generators')
                  .child(i, prefix: 'Terrain ${i + 1}')
                  .number(key, fallback),
            if (pack.files.containsKey('generators/${entry["generator"]}.json'))
              bar([
                action(
                  'Edit noise ${i + 1}',
                  () => openResource('generators/${entry["generator"]}.json', section: 'Design'),
                ),
              ]),
          ] else
            rowItem('$entry', () => f.open('generators')),
      bar([
        action(
          'Add generator',
          () => f.addReference(
            'generators',
            'generators',
            unique: false,
            wrap: (key) => {'generator': key, 'min': 2, 'max': 8},
          ),
        ),
      ]),
    ], gap: 4);
  }

  Widget vegetationEditor(_Fields f) {
    final rows = f.get('decorators');
    final links = index.uses[path] ?? [];
    final bool cave = index.caveBiomes.contains(path);
    return stack([
      group('Vegetation and objects'),
      ...placementRows(f, cave: cave),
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
