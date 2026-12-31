part of 'studio.dart';

/// A place of the world that was clicked, and the files behind what is there.
class _Spot {
  final Pack pack;
  final int seed, x, z;

  /// By the layer of the map that shows them.
  final Map<String, String> files = <String, String>{};
  _Spot(this.pack, this.seed, this.x, this.z);
}

extension _WorldSpot on _Studio {
  static const List<String> _spotLayers = <String>['BIOME', 'REGION', 'CAVE_LAND'];

  bool get inRegion => tab == 'Maps' && view == regionView;

  /// The layer whose thing a click is about. Rivers belong to the dimension.
  String get _asked => switch (view) {
    regionView => regionCaves ? 'CAVE_LAND' : 'BIOME',
    _ => switch (layer) {
      'REGION' || 'CAVE_LAND' || 'BIOME_LAND' || 'BIOME_SEA' || 'RIVER' => layer,
      _ => 'BIOME',
    },
  };

  /// What the world on screen is about: what was clicked, or else all of it.
  String get worldThing {
    if (pack.files.containsKey(picked)) return picked;
    final String region = 'regions/$regionPreview.json';
    return onMap && layer == 'REGION' && pack.files.containsKey(region) ? region : pack.dimension;
  }

  void pick(String file) => setState(() => picked = picked == file ? '' : file);

  /// The thing at block ([x], [z]). The map already knows its [file].
  void pickSpot(int x, int z, {String? file}) {
    final _Spot next = _Spot(pack, seed, x, z);
    if (file != null && pack.files.containsKey(file)) next.files[_asked] = file;
    setState(() {
      spot = next;
      picked = next.files[_asked] ?? '';
    });
    unawaited(_lookAround(next));
  }

  void clearSpot() => setState(() {
    spot = null;
    picked = '';
  });

  /// The same place in another layer.
  void _followLayer() =>
      picked = spot?.files[_asked] ?? (_asked == 'RIVER' ? null : spot?.files['BIOME'] ?? spot?.files['REGION']) ?? '';

  /// An edit or another seed can change what is at the spot.
  void followSpot() {
    final _Spot? old = spot;
    if (old == null || old.pack == pack && old.seed == seed) return;
    final _Spot next = spot = _Spot(pack, seed, old.x, old.z);
    unawaited(_lookAround(next));
  }

  Future<void> _lookAround(_Spot at) async {
    for (final String layer in <String>{if (_asked != 'RIVER') _asked, ..._spotLayers}) {
      if (at.files.containsKey(layer)) continue;
      try {
        final WorldMap map = await _sampleSpot(at, layer);
        if (!mounted || !identical(spot, at)) return;
        final String? file = map.at(map.request.size ~/ 2, map.request.size ~/ 2)?.path;
        if (file == null || !pack.files.containsKey(file)) continue;
        setState(() {
          at.files[layer] = file;
          // The pack has no file for a biome of another dimension, only the region that takes its land there.
          if (picked.isEmpty && (layer == _asked || layer == 'REGION' && _asked == 'BIOME')) picked = file;
        });
      } catch (_) {
        // The map says what is wrong with the pack. A spot without a thing is empty.
      }
    }
  }

  Future<WorldMap> _sampleSpot(_Spot at, String layer) {
    final MapRequest request = MapRequest(layer,
        x: at.x, z: at.z, size: 8, scale: 1, shading: false, borders: false, water: false);
    final bool exact = onMap ? world?.exact == true : explorer?.exact == true;
    final PreviewLink? link = previewLink;
    if (exact && host.hasEngine) return host.map(at.pack, at.seed, request);
    if (exact && link != null && link.supportsMaps) return link.map(at.pack, at.seed, request);
    return sketches.map(at.pack, at.seed, request).result;
  }

  /// The place of the last click on [map].
  MapBounds? _spotMark(WorldMap map) {
    final _Spot? at = spot;
    if (at == null) return null;
    final MapRequest r = map.request;
    final int x = ((at.x + .5 - r.x) / r.scale + r.size / 2).floor();
    final int z = ((at.z + .5 - r.z) / r.scale + r.size / 2).floor();
    if (x < 2 || z < 2 || x > r.size - 3 || z > r.size - 3) return null;
    return MapBounds(x - 2, z - 2, x + 3, z + 3);
  }

  /// The things at the spot, and the structures and objects they place.
  Map<PackKind, List<String>> _thingsAt(_Spot at) {
    final Set<String> here = <String>{...at.files.values, pack.dimension};
    final Set<String> found = <String>{...here}, seen = <String>{};
    final List<String> open = here.toList();
    while (open.isNotEmpty) {
      for (final Link link in index.uses[open.removeLast()] ?? const <Link>[]) {
        final String to = link.to;
        if (!pack.files.containsKey(to) || !seen.add(to)) continue;
        switch (to.split('/').first) {
          case 'snippet':
            open.add(to);
          case 'structures' || 'objects' || 'procedural':
            found.add(to);
        }
      }
    }
    return sortedThings(found);
  }

  /// The biome or region that was clicked, with all that stands there.
  Widget spotPanel(_Spot at, double w, double h) => part(
    (index.names, at, at.files.length, picked, w, h, things('spot').changes),
    () => stack(<Widget>[
      Container(
        height: _editorHeader,
        padding: const EdgeInsets.only(left: 10, right: 4),
        child: Row(children: <Widget>[
          Expanded(child: label('X ${at.x}   Z ${at.z}', bold: true, size: 12)),
          if (!inRegion)
            tool('View in 3D', () => openMapRegion(regionGrid.at(at.x), regionGrid.at(at.z)), icon: ArcaneIcon.box),
          tool('Clear place', clearSpot, icon: ArcaneIcon.x),
        ]),
      ),
      rule(),
      thingList('spot', _thingsAt(at), picked, (String file) => openResource(file, section: 'Design'), math.max(1, h - _editorRow)),
    ], gap: 0),
  );

  /// The header of the map and the region: what they show, the [tools] for that, and the
  /// way to the thing that was clicked.
  Widget worldHeader(double w, Widget left, {List<Widget> tools = const <Widget>[], String? window}) => viewHeader(<Widget>[
    Expanded(child: left),
    if (onMap && rivers)
      action('Edit water', () => editWaterAt(pack.dimension))
    else if (pack.files.containsKey(picked))
      _Press(
        'Open ${nameOf(picked).full}',
        () => openResource(picked, section: 'Design'),
        outlined: true,
        child: Row(mainAxisSize: MainAxisSize.min, spacing: 6, children: <Widget>[
          fileIcon(picked),
          Container(constraints: BoxConstraints(maxWidth: w < 500 ? 70 : 180), child: label(nameOf(picked).full)),
        ]),
      ),
    ...tools,
  ], window: window);

  /// The region in 3D, or only its caves.
  Widget worldRegion(double w, double h) {
    final bool caves = regionCaves;
    followSpot();
    final String window = caves ? _caveWindow : _worldWindow;
    final double body = math.max(1, h - _editorRow);
    final _Spot? at = spot;
    final double side = at == null || w < 760 ? 0 : paneWidth('Place', 270, 220, w - 480);
    return stack(<Widget>[
      worldHeader(w, tabLine(<Widget>[
        for (final bool each in const <bool>[false, true])
          tool(each ? 'Caves' : 'World', () => showRegion(caves: each),
              active: caves == each, tab: true, height: _editorHeader, padding: 8),
      ]), window: window),
      rule(),
      if (windows.containsKey(window))
        _poppedOut(window, body)
      else if (at != null && w < 760)
        stack(<Widget>[
          scroll(regionExplorer(w, body - 200, caves: caves), body - 200, id: window),
          rule(),
          spotPanel(at, w, 199),
        ], gap: 0)
      else
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: <Widget>[
          Expanded(child: scroll(regionExplorer(w - side, body, caves: caves), body, id: window)),
          if (at != null) ...<Widget>[
            paneDivider('Place', side, body, 220, w - 480),
            Container(width: side - 6, height: body, color: paint.panel, child: spotPanel(at, side - 6, body)),
          ],
        ]),
    ], gap: 0);
  }

  /// What a view shows while its picture has a window of its own.
  Widget _poppedOut(String window, double h) => SizedBox(
    height: h,
    child: Center(child: action('Dock', () => dock(window))),
  );

  /// A region that is still being drawn stops with the last view of it. A finished one stays.
  void restRegion() {
    final LiveRegion? old = explorer;
    if (old == null || old.input == null || old.ready || old.error != null || live != null) return;
    if (windows.containsKey(_worldWindow) || windows.containsKey(_caveWindow)) return;
    explorer = old.rested();
    old.dispose();
  }
}
