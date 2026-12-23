part of 'studio.dart';

const List<String> _caveWaterTabs = <String>['Cave pools', 'Crevasses'];

extension _CaveWaterEditor on _Studio {
  /// The files whose cave water applies to the one the water editor is on.
  CaveWaterScopes caveWater(_WaterState ui) =>
      CaveWaterScopes(ui.source, ui.resolved!.path.where((String file) => file == ui.file || !file.startsWith('biomes/')));

  /// The place a room is shown in: the biome itself, or one that takes its
  /// water from the region or dimension.
  CaveHome caveRoomHome(_WaterState ui) {
    if (ui.file.startsWith('biomes/')) return homeOf(index, loadKey(ui.file));
    final String region = ui.file.startsWith('regions/') ? loadKey(ui.file) : '';
    final List<String> biomes = caveRoomBiomes(ui);
    final String? own = ui.roomBiome ?? biomes.where((String biome) {
      final Json policy = objectOrEmpty(pack.read('biomes/$biome.json')['hydrologyPolicy']);
      return policy['cavePools'] == null && policy['crevasses'] == null;
    }).firstOrNull;
    if (region.isNotEmpty || own == null) return (biome: own ?? '', region: region);
    return homeOf(index, own);
  }

  List<String> caveRoomBiomes(_WaterState ui) => <String>[
    for (final String file in index.byType['biomes'] ?? const <String>[])
      if (index.caveBiomes.contains(file) &&
          (!ui.file.startsWith('regions/') || WaterPolicy(index, file, const <String, String>{}).path.contains(ui.file)))
        loadKey(file),
  ];

  Widget caveRoomRow(_WaterState ui) {
    const String bare = 'Bare stone';
    final List<String> biomes = caveRoomBiomes(ui);
    final String shown = caveRoomHome(ui).biome;
    return choiceRow(
      'Room biome',
      shown.isEmpty ? bare : shown,
      Choices.of(<Choice>[
        const Choice(bare),
        for (final String biome in biomes) Choice(biome, '', 'biomes/$biome.json'),
      ]),
      (String biome) => setState(() => ui.roomBiome = biome == bare ? '' : biome),
      title: 'Shown in',
    );
  }

  /// Turns the water of the dimension on.
  Widget _startWater(String name, CaveWaterScopes scopes, [void Function(Json hydrology)? also]) => bar([
    action(
      name,
      () => mutate((Json root) {
        if (root['useMantle'] == false) root['useMantle'] = true;
        if (root['disabledComponents'] case final List<dynamic> off) off.remove('RIVER_HYDROLOGY');
        final Json hydrology = root.putIfAbsent('hydrology', () => <String, dynamic>{}) as Json;
        hydrology['enabled'] = true;
        also?.call(hydrology);
      }, resource: scopes.dimension),
      primary: true,
    ),
  ]);

  /// Every pool value is taken over from the place around it on its own.
  Widget cavePoolControls(_Fields policy, CaveWaterScopes scopes) {
    final _Fields pools = policy.child('cavePools', prefix: 'Pool');
    final Json local = objectOrEmpty(pools.object);
    (Object, String)? given(String key) => scopes.pool(key);
    num usual(String key, num fallback) => numberOr(given(key)?.$1, fallback);
    Widget row(String key, Widget control) =>
        inherited(pools, key, local.containsKey(key), control, from: local.containsKey(key) ? null : given(key)?.$2);
    Widget number(String key, num fallback, {String? title}) =>
        row(key, pools.number(key, usual(key, fallback), title: title));
    Widget range(String key, List<num> fallback, {required num min, required num max}) {
      final Object? value = given(key)?.$1;
      return row(
        key,
        pools.pair(
          key,
          switch (value) {
            <dynamic>[final num least, final num most] => <num>[least, most],
            final num one => <num>[one, one],
            _ => fallback,
          },
          min: min,
          max: max,
        ),
      );
    }

    List<Widget> palette(String key, String title) => cavePalette(pools, key, title, given(key));
    final num depth = usual('maxDepth', IrisCavePools.maxDepth);
    return stack([
      if (!scopes.fillsPools)
        _startWater('Fill cave pools', scopes, (Json hydrology) {
          final Json underground = hydrology.putIfAbsent('underground', () => <String, dynamic>{}) as Json;
          (underground.putIfAbsent('cavePools', () => <String, dynamic>{}) as Json)['enabled'] = true;
        }),
      number('density', IrisCavePools.density),
      number('streamChance', IrisCavePools.streamChance, title: 'Streams'),
      group('Shape'),
      number('minArea', IrisCavePools.minArea, title: 'Smallest'),
      number('maxArea', IrisCavePools.maxArea, title: 'Largest'),
      range('radius', <num>[IrisCavePools.radius, IrisCavePools.radius],
          min: IrisCavePools.radiusRange.min, max: IrisCavePools.radiusRange.max),
      number('maxDepth', IrisCavePools.maxDepth, title: 'Depth'),
      range('freeboard', IrisCavePools.freeboard, min: 0, max: math.max(0, depth - 1)),
      number('cut', CavePoolUnset.cut, title: 'Cut into floor'),
      if (usual('cut', CavePoolUnset.cut) > 0) number('steps', CavePoolUnset.steps),
      inherited(
        policy,
        'fluid',
        policy.get('fluid') != null,
        waterFluidRow(policy, scopes.hydrology, fallback: scopes.poolFluid),
      ),
      ...palette('bed', 'Bed'),
      ...palette('rim', 'Rim'),
      if (given('rim') != null) number('rimWidth', CavePoolUnset.rimWidth, title: 'Rim width'),
      ...palette('crust', 'Crust'),
      if (given('crust') != null) number('crustCover', CavePoolUnset.crustCover, title: 'Crust cover'),
      row(
        'decorators',
        waterPlantsEditor(pools, allowEmpty: true),
      ),
      if (!local.containsKey('decorators'))
        if (given('decorators')?.$1 case final List<dynamic> plants when plants.isNotEmpty)
          bar(<Widget>[
            for (final Json plant in plants.whereType<Json>())
              if (plant['palette'] case <dynamic>[final Json first, ...]) blockIcon('${first['block']}', 24, blockStates('${first['block']}', first['data'])),
          ]),
    ], gap: 6);
  }

  /// A crevasse policy is taken over whole, so the first edit copies all of it.
  Widget crevasseControls(_Fields policy, CaveWaterScopes scopes) {
    final bool local = policy.get('crevasses') != null;
    final (Json value, String file)? given = scopes.crevasses;
    if (given == null) {
      return stack([
        group('Crevasses'),
        bar([action('Add crevasses', () => policy.set('crevasses', <String, dynamic>{}))]),
      ], gap: 6);
    }
    final _Fields crack = policy.whole('crevasses', Schemas.copy(given.$1) as Json, prefix: 'Crevasse');
    final Json shown = given.$1;
    num at(String key, num usual) => numberOr(shown[key], usual);
    List<num> span(Json from, String key, List<num> usual) => switch (from[key]) {
      <dynamic>[final num least, final num most] => <num>[least, most],
      _ => usual,
    };
    List<Widget> palette(_Fields owner, Json from, String key, String title) =>
        cavePalette(owner, key, title, from[key] == null ? null : (from[key] as Object, given.$2));
    final _Fields bottom = crack.child('bottom', prefix: 'Bottom');
    final Json floor = objectOrEmpty(shown['bottom']);
    final Object? fluid = floor['fluid'], fill = floor['fill'];
    return stack([
      if (!scopes.flows) _startWater('Open crevasses', scopes),
      Row(
        children: [
          Expanded(child: group('Crevasses')),
          if (local)
            tool('Remove crevasses', () => policy.set('crevasses', null), icon: ArcaneIcon.x)
          else
            tool('Crevasses from ${loadKey(given.$2)}', () => openResource(given.$2), icon: ArcaneIcon.cornerDownRight),
        ],
      ),
      crack.number('chance', at('chance', IrisCrevasses.chance)),
      crack.pair('length', span(shown, 'length', IrisCrevasses.length), min: IrisCrevasses.MIN_LENGTH, max: IrisCrevasses.MAX_LENGTH),
      crack.pair('width', span(shown, 'width', IrisCrevasses.width), min: IrisCrevasses.MIN_WIDTH, max: IrisCrevasses.MAX_WIDTH),
      crack.pair('depth', span(shown, 'depth', IrisCrevasses.depth), min: IrisCrevasses.MIN_DEPTH, max: IrisCrevasses.MAX_DEPTH),
      crack.number('forkChance', at('forkChance', IrisCrevasses.forkChance), title: 'Side cracks'),
      ...palette(crack, shown, 'lid', 'Lid'),
      if (shown['lid'] != null) crack.number('lidCover', at('lidCover', IrisCrevasses.lidCover), title: 'Lid cover'),
      ...palette(crack, shown, 'walls', 'Walls'),
      rule(),
      if (fill == null)
        Row(
          spacing: 2,
          children: [
            Expanded(
              child: waterFluidRow(bottom, scopes.hydrology, fallback: fluid == null ? 'None' : '$fluid', title: 'Fluid at the bottom'),
            ),
            if (fluid != null) tool('Drain the bottom', () => bottom.set('fluid', null), icon: ArcaneIcon.x),
          ],
        ),
      if (fluid == null) ...palette(bottom, floor, 'fill', 'Fill'),
      if (fluid != null || fill != null)
        bottom.pair('depth', span(floor, 'depth', IrisCrevasseBottom.depth),
            title: fluid == null ? 'Fill depth' : 'Fluid depth', min: IrisCrevasseBottom.MIN_DEPTH, max: IrisCrevasseBottom.MAX_DEPTH),
      ...palette(bottom, floor, 'floor', 'Floor'),
    ], gap: 6);
  }

  /// Blocks to pick, or those of the place around it until it has its own.
  List<Widget> cavePalette(_Fields owner, String key, String title, (Object value, String file)? given) {
    final Object? own = owner.get(key);
    final _Fields palette = owner.child(key, prefix: '${owner.prefix} $key');
    if (own is String) {
      return <Widget>[
        group(title),
        Row(children: [
          Expanded(child: rowItem(own, () => openResource('$own.json'))),
          tool('Clear ${owner.name(key)}', () => owner.set(key, null), icon: ArcaneIcon.x),
        ]),
      ];
    }
    if (own == null && given != null) {
      final Object value = given.$1;
      final Object? blocks = value is String && pack.files.containsKey('$value.json')
          ? pack.read('$value.json')['palette']
          : objectOrEmpty(value)['palette'];
      return <Widget>[
        Row(
          spacing: 3,
          children: [
            Expanded(child: group(title)),
            if (blocks is List)
              for (final Json block in blocks.whereType<Json>().take(4))
                blockIcon('${block['block']}', 22, blockStates('${block['block']}', block['data'])),
            tool('Change ${owner.name(key)}', () => owner.set(key, value is Json ? Schemas.copy(value) : <String, dynamic>{'palette': blocks}),
                icon: ArcaneIcon.pencil),
            tool('${owner.name(key)} from ${loadKey(given.$2)}', () => openResource(given.$2), icon: ArcaneIcon.cornerDownRight),
          ],
        ),
      ];
    }
    final Object? blocks = palette.get('palette');
    return <Widget>[
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: palette.blocks(title: title, required: true, weighted: true)),
          if (own != null) tool('Clear ${owner.name(key)}', () => owner.set(key, null), icon: ArcaneIcon.undo2),
        ],
      ),
      if (blocks is List && blocks.length > 1) palette.style('style', IrisMaterialPalette.style, title: '$title pattern'),
    ];
  }
}
