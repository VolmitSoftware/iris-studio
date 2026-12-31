part of 'studio.dart';

class _WaterState {
  String tab = 'Climate', file = '', view = 'Channel';
  int tier = 1, revision = 0;

  /// The settings of the dimension that were open last. A biome or region has fewer.
  String _worldTab = 'Climate';
  final via = <String, String>{};
  Object? key, modelKey;
  Model? model;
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
  String get fileName => '${source.key}-${underground ? "cave-fluids" : "water"}';
  bool get room => view == 'Cave room';
  bool get material => view == 'Channel' || view == 'Pond' || room;
  PreviewLink? link;
  late final cameras = <String, SliceCamera>{};
  WaterPolicy? resolved;
  _FieldArea currentArea(int cx, int cz) {
    final RegionGrid grid = RegionGrid.of(source);
    return area ??= grid.area(grid.at(cx * 16), grid.at(cz * 16));
  }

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
      if (file.startsWith('dimensions/')) {
        _worldTab = tab;
      } else if (file.isNotEmpty && target.startsWith('dimensions/')) {
        tab = _worldTab;
      }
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
    key = next;
    resolved = WaterPolicy(app.index, file, via);
    final root = resolved!.path.last;
    _source = root.startsWith('dimensions/') && root != app.pack.dimension
        ? terrainSource(app.pack, root)
        : app.pack;
  }
}

/// What the water editor shows beside its settings.
extension _WaterPicture on _Studio {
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
        this, ui.source, seed, regionGrid.at(area.x), regionGrid.at(area.z),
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
          'Cave room of ${nameOf(ui.file).title}',
          camera: 'room/${ui.file}',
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
        sketch: true,
        save: saveAs('${pack.key}-water'),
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
                '${nameOf(ui.file).title}  /  ${ui.view}',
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

  String waterWindow(String file) => 'Water/$file';

  /// Opens the water of [file], with the rivers that the map shows.
  void editWaterAt(String file) {
    final bool onMap = tab == 'Maps';
    openResource(file, section: 'Design', part: 'Water');
    if (!onMap) return;
    final _WaterState ui = openWater();
    if (ui.file == file || !waterWindows.containsValue(ui)) {
      ui
        ..area = (x: mapX, z: mapZ, span: mapScale * 512)
        ..measuredRegion = null
        ..view = 'Map';
    }
  }

  /// The state of the editor on screen, or of its picture in a window.
  _WaterState openWater() {
    final _WaterState? detached = waterWindows[waterWindow(path)];
    if (detached != null) {
      waterUI = detached;
    } else if (waterWindows.containsValue(waterUI)) {
      waterUI = _WaterState();
    }
    return waterUI;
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
      group('Effective policy', flush: true),
      bar([
        for (final resource in policy.path.reversed)
          tool(
            nameOf(resource).title,
            () => openResource(resource, section: 'Design', part: 'Water'),
            active: resource == path,
          ),
      ]),
      for (final item in policy.parents.entries)
        if (item.value.length > 1)
          fileRow(
            'Inside ${nameOf(item.key).title}',
            policy.viaValue(item.key),
            item.value,
            (String file) => setState(() => waterUI.via[item.key] = file),
          ),
      hint(
        'Rainfall ×${range(dry.rain, wet.rain)}     Pond density ×${range(dry.ponds, wet.ponds)}     Drawdown ${dry.drawdown == wet.drawdown ? dry.drawdown : "${wet.drawdown}–${dry.drawdown}"} blocks',
      ),
      if (!flagOr(hydro['enabled'], IrisHydrology.enabled))
        hint('Hydrology off'),
      if (policy.values['streams'] == 'BLOCK')
        hint('No streams start here'),
      if (policy.values['ponds'] == 'BLOCK')
        hint('No ponds or lakes start here'),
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
                () => openResource(e.value, section: 'Design', part: 'Water'),
                text: nameOf(e.value).title,
                height: 24,
              ),
            ),
          ],
        ),
    ], gap: 5);
  }
}
