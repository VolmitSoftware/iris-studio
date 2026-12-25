part of 'studio.dart';

const double _mapMargin = 1.35;
const String _areaPanel = 'Objects in view';

/// The room that the layers take beside each other, with the way into Pack.
const double _layerTabs = 980;

/// The maps of this revision, each with what it was drawn from.
typedef _KeptMap = ({Pack pack, int seed, bool exact, WorldMap map});
const int _mapLimit = 16;

extension _WorldMaps on _Studio {
  MapLayer get mapLayer => layerNamed(layer)!;
  bool get onMap => tab == 'Maps' && view == mapView;
  bool get rivers => layer == 'RIVER';
  double get _maxMapScale => rivers ? 16 : 64;

  /// The samples across a map that [mapScale] counts, whatever draws it.
  int get _mapSamples => rivers ? 512 : 448;

  /// Rivers cannot show as much as the other layers. They keep their own zoom.
  double get _shownScale => mapScale.clamp(.25, _maxMapScale);
  bool get _nativeMap => host.hasEngine && (useBundledMaps || rivers);
  bool get canRenderMaps => _nativeMap || previewLink?.supportsMaps == true;

  /// Another layer of the same place.
  void showLayer(String id) {
    if (onMap && id == layer) return;
    leaveScreen();
    setState(() {
      if (layer != id) {
        measured = null;
        highlighted = null;
        expandedRegions.clear();
        layer = id;
        _followLayer();
      }
      tab = 'Maps';
      view = mapView;
      viewError = message = hover = '';
      mobileMenu = false;
    });
    _refreshMap();
  }

  void _refreshMap() {
    final bool water = pendingWaterMap;
    if (water || !_mapIsCurrent) renderMap(force: water);
  }

  bool get _mapIsCurrent => switch (world) {
    final WorldMap map? =>
      map.complete && worldSeed == seed && map.exact == canRenderMaps && map.request.matches(mapRequest()),
    null => false,
  };

  /// [onPart] gets the map as it becomes finer.
  Future<WorldMap> sampleMap(MapRequest request, Report report, void Function(WorldMap part) onPart) async {
    final Pack source = pack;
    final int targetSeed = seed;
    final PreviewLink? link = previewLink;
    if (_nativeMap) return host.map(source, targetSeed, request, report: report);
    if (link != null && link.supportsMaps) {
      report('Drawing ${mapLayer.name}');
      return link.map(source, targetSeed, request);
    }
    report('Drawing ${mapLayer.name}');
    _mapJob?.cancel();
    final CaveWater? pools = explorer?.poolsFor(source, targetSeed);
    final SketchJob<WorldMap> job = _mapJob = sketches.map(source, targetSeed, request, pools: pools, onPart: onPart);
    return KeptSketches.of(sketches).keepMap(targetSeed, job, pools: pools);
  }

  /// A small sketch stands in until the map is there. Where both are drawn on the page, only
  /// the one that was asked for first comes first.
  Future<void> _sketchFirst(MapRequest request) async {
    final int id = _requestId, targetSeed = seed;
    try {
      final SketchJob<WorldMap> job = _firstMapJob =
          sketches.map(pack, seed, request);
      final WorldMap map = await job.result;
      if (!mounted || _requestId != id || world != null) return;
      setState(() {
        world = map;
        worldSeed = targetSeed;
      });
    } on Object {
      // Invalid input is diagnosed by the engine, which is authoritative.
    }
  }

  /// The map on screen, when an edit left everything it shows unchanged.
  WorldMap? get _unchangedMap {
    final WorldMap? map = world;
    if (map == null || history == null || canRenderMaps || worldSeed != seed) return null;
    if (map.request.highlight != null || map.request.region != null) return null;
    return KeptSketches.of(sketches).map(pack, seed, map.request, pools: explorer?.poolsFor(pack, seed));
  }

  MapRequest mapRequest() {
    final double side = showSide && !narrow ? panelWidth : 0;
    final double width = math.max(1, winWidth - inspectorWidth(winWidth - side) - side);
    final double height = math.max(1, winHeight - 64 - _editorRow);
    final double size = math.max(height, width) * _mapMargin;
    final int samples = rivers ? 512 : canRenderMaps ? 640 : 448;
    return MapRequest(
      layer,
      visibleWidth: rivers ? 1 : width / size,
      visibleHeight: rivers ? 1 : height / size,
      region: layer == 'REGION' ? regionPreview : null,
      highlight: highlighted,
      x: mapX,
      z: mapZ,
      scale: _shownScale * _mapSamples / samples,
      size: samples,
      shading: shading,
      borders: borders,
      water: water,
      display: pickView ? display : 'PICKS',
    );
  }

  bool get pendingWaterMap {
    final LiveRegion? terrain = explorer;
    return onMap && history != null &&
        (rivers || layer == 'BIOME' && water && display == 'PICKS' && (terrain?.exact != true || _nativeMap)) &&
        terrain != null && terrain.waterChanged &&
        terrain.input?.pack == pack && terrain.input?.seed == seed;
  }

  /// A kept map of [request]. Another size of the window shows another part of the same samples.
  WorldMap? _keptMap(MapRequest request) {
    for (final _KeptMap kept in mapCache.reversed) {
      if (kept.pack != pack || kept.seed != seed || kept.exact != canRenderMaps) continue;
      final WorldMap map = kept.map;
      if (map.request.matches(request)) {
        mapCache
          ..remove(kept)
          ..add(kept);
        return map;
      }
      // Iris counts the picks of the visible part.
      if (map.picks.isNotEmpty || !map.request.matches(_withPart(request, map.request))) continue;
      return WorldMap(request, map.image, map.labels, map.subjects,
          exact: map.exact, heights: map.heights, waterMaterials: map.waterMaterials, missing: map.missing);
    }
    return canRenderMaps
        ? null
        : KeptSketches.of(sketches).map(pack, seed, request, pools: explorer?.poolsFor(pack, seed));
  }

  static MapRequest _withPart(MapRequest r, MapRequest part) => MapRequest(
    r.layer,
    region: r.region, highlight: r.highlight, structure: r.structure,
    visibleWidth: part.visibleWidth, visibleHeight: part.visibleHeight,
    x: r.x, z: r.z, size: r.size, scale: r.scale,
    shading: r.shading, borders: r.borders, water: r.water, display: r.display,
  );

  void _keepMap(WorldMap map) {
    mapCache
      ..removeWhere((_KeptMap kept) =>
          kept.pack != pack || kept.seed != seed || kept.exact != canRenderMaps || kept.map.request.matches(map.request))
      ..add((pack: pack, seed: seed, exact: canRenderMaps, map: map));
    if (mapCache.length > _mapLimit) mapCache.removeAt(0);
  }

  void renderMap({bool force = false}) {
    if (!onMap || history == null) return;
    if (pendingWaterMap) {
      explorer!.waterChanged = false;
      // A late region can finish while its surface map is visible, so both layers with water go.
      mapCache.removeWhere((_KeptMap kept) =>
          kept.map.request.layer == 'RIVER' || kept.map.request.layer == 'BIOME' && kept.map.request.water);
      force = true;
    }
    mapScale = (mapScale.clamp(.25, 64) * 1000).round() / 1000;
    final MapRequest request = mapRequest();
    final MapRequest? previous = world?.request;
    if (previous == null || previous.x != request.x || previous.z != request.z ||
        previous.scale != request.scale || previous.size != request.size ||
        previous.layer != request.layer || previous.region != request.region) {
      measured = null;
    }
    final int targetSeed = seed;
    void show(WorldMap map) {
      world = map;
      worldSeed = targetSeed;
      if (measured != null) measured = map.measure(measured!.box);
      if (map.complete) host.mapReady(map);
    }

    if (!force) {
      if (_keptMap(request) case final WorldMap kept?) {
        if (generating) cancelGeneration();
        setState(() => show(kept));
        return;
      }
    }
    if (world?.request.layer != layer || world?.request.region != request.region || worldSeed != seed) {
      world = null;
      hover = '';
    }
    final bool first = world == null && !rivers && canRenderMaps;
    generateView<WorldMap>((Report report) async {
      final int id = _requestId;
      final Pack source = pack;
      if (first) unawaited(_sketchFirst(_smallRequest(request)));
      bool active() => mounted && _requestId == id && history?.current == source;
      void part(WorldMap frame) => setState(() => show(frame));
      return followWater(
        sample: () => sampleMap(request, report, (WorldMap frame) {
          if (active()) part(frame);
        }),
        active: active,
        progressive: _nativeMap,
        partial: part,
      );
    }, (WorldMap map) {
      _firstMapJob?.cancel();
      if (map.complete) _keepMap(map);
      show(map);
    });
  }

  static MapRequest _smallRequest(MapRequest r) => MapRequest(
    r.layer,
    region: r.region, highlight: r.highlight, visibleWidth: r.visibleWidth, visibleHeight: r.visibleHeight,
    x: r.x, z: r.z, size: 320, scale: r.scale * r.size / 320,
    shading: r.shading, borders: r.borders, water: r.water,
  );

  List<Widget> mapOverlays({bool immediate = true}) {
    Widget toggle(String key, String name, IconData icon, bool active, String tip) =>
        tool(name, () => toggleOverlay(key, immediate: immediate),
          icon: icon, active: active, tip: '$name ($key) · $tip');
    return <Widget>[
      toggle('G', 'Grid', ArcaneIcon.hash, grid, 'Block coordinates at this scale'),
      toggle('S', 'Shading', ArcaneIcon.contrastIcon, shading, 'Light from the northwest'),
      toggle('B', 'Borders', ArcaneIcon.squareDashed, borders, 'Outlines between regions'),
      if (layer == 'BIOME')
        toggle('W', 'Water', ArcaneIcon.waves, water, 'Water over biome colors'),
    ];
  }

  void toggleOverlay(String key, {bool immediate = true}) {
    setState(() {
      if (key == 'G') grid = !grid;
      if (key == 'S') shading = !shading;
      if (key == 'B') borders = !borders;
      if (key == 'W') water = !water;
    });
    if (immediate && key != 'G') renderMap();
  }

  void centerRivers() {
    mapX = (cx - cx % 32) * 16 + 256;
    mapZ = (cz - cz % 32) * 16 + 256;
    mapScale = 1;
    highlighted = null;
    measured = null;
  }

  /// The rivers of the region that is open in 3D.
  void showRivers() {
    setState(centerRivers);
    showLayer('RIVER');
  }

  void inspectRiverRegion(WorldMap map, MapBounds? bounds) {
    final (int x, int z) = map.regionAt(bounds);
    openMapRegion(x, z);
  }

  /// Opens region r.[x].[z] in 3D.
  void openMapRegion(int x, int z) {
    cx = x * 32;
    cz = z * 32;
    numbers
      ..remove('Region X')
      ..remove('Region Z');
    explorer?.terrainSlice = null;
    closePanel();
    showView(regionView);
  }

  void resetMap() {
    mapScale = 4;
    mapX = mapZ = 0;
    if (rivers) centerRivers();
    renderMap();
  }

  void zoom(double factor) {
    mapScale = (_shownScale * factor).clamp(.25, _maxMapScale);
    wheelTimer?.cancel();
    wheelTimer = Timer(const Duration(milliseconds: 170), () {
      if (mounted && history != null && onMap) renderMap();
    });
  }

  void mapPosition() {
    numbers.clear();
    invalid.clear();
    panel(
      'Map position',
      (double w, double h) => scroll(
        stack(<Widget>[
          bar(<Widget>[
            number('World seed', seed, (num v) => seed = v.toInt()),
            number('Block X', mapX, (num v) => mapX = v.toInt(), min: -30000000, max: 30000000),
            number('Block Z', mapZ, (num v) => mapZ = v.toInt(), min: -30000000, max: 30000000),
            number('Blocks per pixel', _shownScale, (num v) => mapScale = v.toDouble(),
                decimal: true, min: .25, max: _maxMapScale),
          ]),
          bar(<Widget>[
            if (canRenderMaps && pickView)
              for (final String choice in <String>['PICKS', 'NOISE', 'BOTH'])
                tool(words(choice.toLowerCase()), () => setState(() => display = choice), active: choice == display),
            ...mapOverlays(immediate: false),
          ]),
          bar(<Widget>[
            action('Go to position', invalid.isEmpty ? () {
              closePanel();
              renderMap();
            } : null, primary: true),
            action('Reset zoom', () {
              closePanel();
              resetMap();
            }),
            if (world?.complete == true && !generating)
              action('Save map', () => run(() async {
                await host.save('${pack.key}-${mapLayer.name}.png', mapPixels(world!).png());
              })),
          ]),
        ]),
        h,
      ),
      height: 262,
    );
  }

  void chooseLayer() => panel('Map layer', (double w, double h) => scroll(
    stack(<Widget>[
      for (final MapLayer item in studioLayers) ...<Widget>[
        if (item == studioLayers.firstWhere((MapLayer other) => other.load)) rule(),
        rowItem(item.name, () {
          closePanel();
          showLayer(item.id);
        }, leading: art(item.icon), trailing: keycap(item.key), active: item.id == layer),
      ],
    ], gap: 0),
    h,
  ), height: 370);

  Widget _layers(double w) => w < _layerTabs
      ? Row(children: <Widget>[
          _Press('Map layer', chooseLayer, outlined: true, padding: 7, child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 6,
            children: <Widget>[
              art(mapLayer.icon),
              label(mapLayer.name),
              ArcaneIcon.chevronDown(size: IconSize.xs),
            ],
          )),
        ])
      : tabLine(<Widget>[
          for (final MapLayer item in studioLayers) ...<Widget>[
            if (item == studioLayers.firstWhere((MapLayer other) => other.load)) divider(),
            tool(item.name, () => showLayer(item.id),
                active: item.id == layer, tab: true, height: _editorHeader, padding: 8,
                tip: '${item.name} (${item.key})'),
          ],
        ]);

  Widget worldMap(double w, double h) => stack(<Widget>[
    worldHeader(w, _layers(w), room: w < _layerTabs ? null : (w - _layerTabs + 130).clamp(130, 240)),
    rule(),
    _worldMap(w, math.max(1, h - _editorRow)),
  ], gap: 0);

  Widget _worldMap(double totalWidth, double h) {
    final double inspector = inspectorWidth(totalWidth);
    final double w = totalWidth - inspector;
    final WorldMap? map = world;
    // At one block per pixel, Rivers shows every column of the same MCA
    // region as the world viewer. The legend measures that full square.
    final double mapWidth = rivers ? math.min(w, h) : w;
    final double mapHeight = rivers ? mapWidth : h;
    return Stack(
      clipOverflow: true,
      children: <Widget>[
        SizedBox(width: totalWidth, height: h),
        if (map != null)
          Positioned(
            left: (w - mapWidth) / 2,
            top: (h - mapHeight) / 2,
            width: mapWidth,
            height: mapHeight,
            child: _field(map, mapWidth, mapHeight, totalWidth),
          ),
        if (map == null && generating && rivers)
          Positioned(left: 0, top: 0, width: w, height: h, child: Center(child: stack(<Widget>[
            _RegionLoader(activity, 100),
            Center(child: tool('Cancel', () => setState(cancelGeneration))),
          ])))
        else if (map == null || viewError.isNotEmpty)
          Positioned(left: 12, right: 12 + inspector, top: 0, bottom: 0, child: Center(child: _mapState(w, h))),
        if (map != null) ...<Widget>[
          Positioned(left: 6, bottom: 6, child: _mapTools(map, w, inspector, totalWidth)),
          if (!map.exact || previewLink != null || !map.complete)
            Positioned(left: 6, top: 6, child: island(inset(
              label(
                !map.complete && (rivers || map.exact)
                    ? (generating ? 'Planning water…' : rivers ? 'Partial coverage' : 'Some rivers are missing')
                    : canRenderMaps && !map.exact && generating
                    ? '${map.source}  ·  Refining…'
                    : map.source,
                size: 12,
              ),
              x: 5,
              y: 3,
            ))),
          if (inspector > 0) ...<Widget>[
            Positioned(right: inspector - 6, top: 0, width: 6, height: h,
                child: paneDivider(areaOpen ? _areaPanel : 'Legend', inspector, h, areaOpen ? 280 : 240, totalWidth - 350)),
            Positioned(right: 0, top: 0, width: inspector - 6, height: h, child: mapSide(map, inspector - 6, h, objects: areaOpen)),
          ],
        ],
      ],
    );
  }

  Widget _field(WorldMap map, double width, double height, double totalWidth) {
    final MapRequest r = map.request;
    (int, int) block(_Coordinate point) => (
      (r.x + (point.x - r.size / 2) * r.scale).floor(),
      (r.z + (point.z - r.size / 2) * r.scale).floor(),
    );
    return _FieldView(
      mapPixels(map),
      '${mapLayer.name} map',
      width,
      height,
      (x: r.x, z: r.z, span: r.scale * r.size),
      (_FieldArea area) {
        mapX = area.x;
        mapZ = area.z;
        mapScale = area.span / _mapSamples;
        renderMap();
      },
      size: r.size,
      grid: grid,
      overscan: rivers ? 1 : _mapMargin,
      handle: mapHandle,
      minSpan: _mapSamples * .25,
      maxSpan: _mapSamples * _maxMapScale,
      select: (MapBounds? box) {
        setState(() {
          measured = box == null ? null : map.measure(box);
          if (box != null) legend = true;
        });
        if (box != null && inspectorWidth(totalWidth) == 0) {
          panel('Selection', (_, double height) => mapInspector(map, height));
        }
      },
      selection: measured?.box ?? _spotMark(map),
      pick: (_Coordinate point) {
        final MapSubject? pick = map.at(point.x.floor(), point.z.floor());
        final (int x, int z) = block(point);
        pickSpot(x, z, file: pick?.path);
      },
      hover: (_Coordinate point) {
        final int i = point.x.floor(), j = point.z.floor();
        final (int x, int z) = block(point);
        final Int16List? heights = map.heights;
        final int? y = i < r.size && j < r.size && heights != null ? heights[j * r.size + i] : null;
        final MapSubject? cell = map.at(i, j);
        final String? water = cell == null ? null : map.waterMaterials?[j * r.size + i]?.split('[').first.replaceFirst('minecraft:', '');
        final String what = <String>[if (cell != null) subjectName(cell), ?water].join(' · ');
        final String text = '$what   X $x   Z $z${y == null ? '' : '   Y $y'}';
        if (!readout.show(text)) setState(() {});
      },
    );
  }

  /// Why there is no map, and the way to one.
  Widget _mapState(double w, double h) => Container(
    constraints: BoxConstraints(maxWidth: math.min(w - 40, 510)),
    child: island(
      inset(
        stack(<Widget>[
          Row(spacing: 8, children: <Widget>[art(mapLayer.icon, size: 24), heading(mapLayer.name)]),
          if (generating) ...<Widget>[
            hint('$activity  ·  ${watch.elapsed.inSeconds}s'),
            bar(<Widget>[action('Cancel', () => setState(cancelGeneration))]),
          ] else ...<Widget>[
            if (viewError.isNotEmpty)
              scroll(problemLine(viewError, viewProblem), math.min(130, h * .35)),
            bar(<Widget>[action('Refresh', renderMap, primary: true)]),
          ],
        ]),
        x: 8,
        y: 8,
      ),
      border: true,
    ),
  );

  /// Whether the objects of the area are beside the map.
  bool get areaOpen => viewPictures.areaOpen;

  void showArea(bool open) {
    setState(() => viewPictures.areaOpen = open);
    // The map gets another width. Iris would count its picks again for that.
    if (world?.picks.isEmpty == true) renderMap();
  }

  Widget areaSide(WorldMap map, double w, double h) => loadPart(_LaterPart.objects, h, () => area_desk.drawArea(this, map, w, h));

  Widget _mapTools(WorldMap map, double width, double inspector, double totalWidth) => island(Row(
    mainAxisSize: MainAxisSize.min,
    children: <Widget>[
      tool('Zoom in', () => zoom(.5), icon: ArcaneIcon.plus),
      tool('Zoom out', () => zoom(2), icon: ArcaneIcon.minus),
      tool('Position', mapPosition, icon: ArcaneIcon.crosshair, tip: 'Map position and seed'),
      if (width > 350)
        tool('Legend', () {
          if (narrow || totalWidth < 610) {
            panel('Map legend', (double w, double h) => mapSide(map, w, h));
          } else if (areaOpen) {
            legend = true;
            showArea(false);
          } else {
            setState(() => legend = !legend);
          }
        }, active: inspector > 0 && !areaOpen, icon: ArcaneIcon.panelRight),
      if (width > 350)
        tool(_areaPanel, () {
          if (narrow || totalWidth < 610) {
            panel(_areaPanel, (double w, double h) => world == null ? const SizedBox.shrink() : areaSide(world!, w, h));
          } else {
            showArea(!areaOpen);
          }
        }, active: inspector > 0 && areaOpen, icon: ArcaneIcon.treePine),
      if (winWidth < 940 && width > 450)
        tool('Refresh', () => renderMap(force: true), icon: ArcaneIcon.refreshCw),
      if (!rivers && host.hasEngine && width > 390)
        tool('Draw with Iris', () {
          useBundledMaps = !useBundledMaps;
          renderMap();
        }, active: useBundledMaps, icon: ArcaneIcon.cpu),
      if (width > 570)
        label('   ${(map.request.scale * map.request.size / _mapSamples).toStringAsFixed(2)} blocks/px  ',
            size: 11, muted: true),
    ],
  ));
}
