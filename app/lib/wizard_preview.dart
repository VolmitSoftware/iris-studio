part of 'studio.dart';

class _WizardState {
  Object? version, visual;
  final LatestSketch<CaveScene> _shape = LatestSketch<CaveScene>();
  final LatestSketch<BlockSketch> _ground = LatestSketch<BlockSketch>();
  Pack? pack;
  RegionGrid get grid => pack == null ? const RegionGrid() : RegionGrid.of(pack!);
  Pixels? image;
  Model? model;
  RegionVolume? caves;
  int? cut;
  /// The camera of each model, with its cut. Structures have several models in one step.
  final Map<(int, Object?), _ModelPreview> cameras = <(int, Object?), _ModelPreview>{};
  Object? subject;
  late final placement = _PlacementState();
  /// Whether an invalid name shows. An empty one waits until the author moves on.
  bool named = false;

  /// The region the views open with, and the design and seed it was found for.
  (int, int) home = (0, 0);
  Object? _homeOf;
  MapWorker? _homing;
  bool _searching = false;

  /// Finds [home] while the camera is untouched. False until it is known.
  bool settle(_Studio app, Creation draft) {
    if (_camera != null) return true;
    final Object place = (draft.base, app.seed);
    if (_homeOf == place) return !_searching;
    _homeOf = place;
    home = (0, 0);
    _searching = true;
    _homing?.cancel();
    _homing ??= app.host.createMapWorker();
    unawaited(_search(app, pack!, app.seed, _homing).then(((int, int) found) {
      if (!app.mounted || _homeOf != place) return;
      app.setState(() {
        home = found;
        _searching = false;
      });
    }));
    return false;
  }

  static Future<(int, int)> _search(_Studio app, Pack source, int seed, MapWorker? worker) async {
    try {
      return openingRegion(
        source,
        await (worker?.map(source, seed, nearbyLand) ??
            app.sketches.map(source, seed, nearbyLand).result),
      );
    } catch (_) {
      return (0, 0);
    }
  }

  _FieldArea? _camera;
  _FieldArea camera(int step) =>
      _camera ?? (x: grid.middle(home.$1), z: grid.middle(home.$2), span: step == 7 ? 512.0 : 3072.0);
  void move(_FieldArea area) {
    _camera = area;
    selection = null;
    selectedRegion = null;
    placement.area = null;
  }

  void measure(WorldMap frame, MapBounds? box) {
    final r = frame.request;
    move((x: r.x, z: r.z, span: r.scale * r.size));
    selection = box;
    selectedRegion = box == null ? null : frame.regionAt(box, grid);
  }

  void fit() => move(grid.area(rx, rz));
  MapBounds? selection;
  (int, int)? selectedRegion;
  int get rx => selectedRegion?.$1 ?? grid.at(camera(7).x);
  int get rz => selectedRegion?.$2 ?? grid.at(camera(7).z);
  bool singleTree = false;
  bool caveRegion = false;
  // The wizard rebuilds its scroll pane for each step. Keep one stream and
  // its two cameras with the draft while the user compares the same MCA.
  late final terrain = _DraftTerrain(retain: true);
  void release() {
    _homing?.cancel();
    terrain.release();
  }

  /// Whether Studio drew the model itself, so Iris can place other blocks.
  bool get sketch => file == 'layers' || file == 'layout';

  final terrainSteps = <int>{};
  String biomeLayer = 'BIOME_LAND';
  String waterLayer = 'RIVER';
  bool shade = true;
  List<String> issues = [];
  String description = '', error = '', regionQuery = '', file = '';
  Landmark? landmark;
  bool distribution = false, allNames = false;
  void prepare(_Studio app, Creation draft, bool valid) {
    final key = draft.fingerprint;
    if (!valid) {
      pack = null;
      version = null;
      issues = [];
      return;
    }
    if (key == version) return;
    pack = draft.sketch();
    version = key;
    final report = app.inspector.index(pack!);
    issues = report.exportErrors.toList();
  }

  void draw(_Studio app, Creation d, int step) {
    final current = (
      d.fingerprint,
      pack != null,
      step,
      landmark,
      distribution,
      app.seed,
    );
    if (visual == current) return;
    final (kept, level) = step == 8 && d.caves ? (caves, cut) : (null, null);
    final Model? known = step == 6 && file == 'layers' ? model : null;
    visual = current;
    error = '';
    description = 'Terrain sketch';
    final source = pack;
    subject = null;
    model = null;
    caves = null;
    cut = null;
    image = null;
    Pixels diagram() => app.landscape.diagram(d);
    if (source == null) {
      image = diagram();
      return;
    }
    final biome = source.read('biomes/starter.json');
    try {
      if (step == 2) {
        description = 'Vertical section   ·   world Y';
        image = heightDiagram(d);
      } else if (step == 6) {
        model = known;
        file = 'layers';
        description = 'Surface layers';
        _ground.ask(() => app.sketches.blocks(source, d.seed, BlockRequest.layers(biome['layers'] as List<dynamic>)), (BlockSketch ground) {
          if (!app.mounted || visual != current) return;
          app.setState(() {
            model = ground.model;
            description = 'Surface layers   ·   ${counted(ground.model.materials.length, 'material')}';
          });
        }, (Object problem) {
          if (!app.mounted || visual != current) return;
          app.setState(() {
            image = diagram();
            error = problemText(problem);
          });
        });
      } else if (step == 8 && d.caves) {
        caves = kept;
        cut = level;
        description = '${d.caveTemplate}   ·   cutaway';
        final CaveLook look = CaveLook.of(source, 'caves/halls.json')!;
        _shape.ask(() => look.job(app.sketches, app.seed), (CaveScene scene) {
          if (!app.mounted || visual != current) return;
          app.setState(() {
            caves = scene.volume;
            cut = scene.volume.floor + scene.roof;
          });
        }, (problem) {
          if (!app.mounted || visual != current) return;
          app.setState(() {
            caves = null;
            image = diagram();
            error = problemText(problem);
          });
        });
      } else if (step == 9 && d.trees) {
        final recipe = Recipe(source.read('procedural/trees/canopy.json'));
        model = Growth(source, recipe, d.seed, 0).model();
        file = 'tree';
        description = 'Tree sketch   ·   ${counted(d.branches, 'branch', 'branches')}';
      } else if (step == 10 && landmark != null) {
        final item = landmark!;
        subject = item.id;
        model = app.objectUI.fixed(item.variants.first).model;
        file = item.id;
        description = '${item.name}   ·   ${counted(item.variants.length, 'model')}';
      } else if (step == 10 && d.template != null) {
        subject = d.template;
        final Json layout = source.read('structures/${d.templateKey}.json')['layout'] as Json;
        final StructureReplay objects = LayoutObjects(source).sketch(layout, app.seed);
        // A dungeon has rooms that it builds itself, and no objects.
        model = objects.steps.isEmpty
            ? layoutSketches(source, layout, app.seed).first.$2()
            : objects.model(objects.steps.length - 1);
        file = 'layout';
        description = '${d.template}   ·   sketch';
      } else if (step == 10 && d.model != null) {
        subject = d.model;
        model = app.objectUI.fixed(d.model!).model;
        file = 'landmark';
        description = 'Imported landmark';
      } else {
        image = diagram();
      }
    } on FormatException catch (e) {
      model = null;
      image = diagram();
      error = e.message;
    }
  }

  Pixels heightDiagram(Creation d) {
    final canvas = im.Image(width: 486, height: 440, numChannels: 4);
    int y(int level) =>
        401 -
        ((level - d.floor) * 367 / (d.ceiling - d.floor)).round().clamp(0, 367);
    final (int low, int high) = d.heights;
    void stripe(int from, int to, int color) {
      final start = y(to), end = y(from);
      if (start > end) return;
      fillOpaque(canvas, 35, start, 235, end, color);
    }

    stripe(d.floor, d.ceiling, 0x506883);
    if (!d.end) {
      stripe(d.floor, d.sea + low, 0x686264);
      stripe(d.sea + low, d.sea + high, 0x60a265);
    }
    if (d.base.roof) {
      stripe(d.ceiling - (d.sea + low - d.floor), d.ceiling, 0x686264);
    }
    if (d.end || d.base == Foundation.skylands) stripe(d.skyBottom, d.skyTop, d.end ? 0xd9dc9c : 0x8fca7c);
    if (!d.end) stripe(d.sea, d.sea, d.fluid == 'lava' ? 0xff6935 : 0x55aafa);
    final labels = [
      ('Floor', d.floor),
      ('Ceiling', d.ceiling),
      if (!d.end) ...[
        ('Sea level', d.sea),
        ('High', d.sea + high),
        ('Low', d.sea + low),
      ],
      if (d.end || d.base == Foundation.skylands) ('Islands', d.skyTop),
    ]..sort((a, b) => b.$2.compareTo(a.$2));
    int previous = 0;
    for (final (i, (name, height)) in labels.indexed) {
      final py = y(height);
      final label = py.clamp(previous + 30, 401 - 30 * (labels.length - i - 1));
      previous = label;
      final white = im.ColorRgb8(241, 246, 255);
      im.drawLine(
        canvas,
        x1: 216,
        y1: py,
        x2: 264,
        y2: label,
        color: white,
        thickness: 2,
      );
      fillOpaque(canvas, 264, label - 14, 480, label + 13, 0x323a46);
      PictureFont.large.write(canvas, '$name  $height', 270, label - 14, 0xf1f6ff);
    }
    return Pixels.of(canvas);
  }
}

extension _WizardPreview on _Studio {
  Widget wizardPreview(Creation d, bool ready, double sceneHeight) {
    final ui = wizardUI;
    if (ui.landmark == null &&
        d.landmarks.isNotEmpty &&
        d.template == null &&
        d.model == null) {
      ui.landmark = d.catalog!.landmarks[d.landmarks.first];
    }
    final bool sample = step <= 1;
    final distribution = step == 10 && d.hasStructures && ui.distribution;
    final fields = switch (step) {
      3 => {'Height': 'HEIGHT'},
      4 => {'Regions': 'REGION'},
      5 => {'Land': 'BIOME_LAND', 'Sea': 'BIOME_SEA', 'Surface': 'BIOME'},
      6 => {'Layers': ''},
      7 => {'Map': 'RIVER', 'Surface': 'BIOME', 'Height': 'HEIGHT'},
      8 => {if (d.caves) 'Shape': ''},
      _ => const <String, String>{},
    };
    final layer = switch (step) {
      5 => ui.biomeLayer,
      7 => ui.waterLayer,
      _ => fields.values.firstOrNull,
    };
    final caveRegion = step == 8 && ui.caveRegion;
    final in3D =
        ui.terrainSteps.contains(step) || caveRegion || step == 8 && !d.caves;
    final landscape =
        step == 11 ||
        in3D ||
        step == 9 && !(d.trees && ui.singleTree) ||
        step == 10 && ui.landmark == null && d.template == null && d.model == null;
    final live =
        ready &&
        ui.pack != null &&
        (landscape || layer != null && layer.isNotEmpty || distribution);
    final stream = ui.terrain.region;
    if (!(live && (landscape || layer == 'RIVER')) &&
        stream != null &&
        (!stream.ready ||
            stream.input?.pack != ui.pack ||
            stream.input?.seed != seed)) {
      ui.terrain.release();
    }
    final area = ui.camera(step);
    if (!sample && !live) ui.draw(this, d, step);
    final preview = ui.image;
    final source = ui.pack;
    final names = [
      for (final f in source?.files.keys ?? const <String>[])
        if (f.startsWith('biomes/')) f,
    ].length;
    final regions = d.regions.length + 1 + d.habitats.length;
    return stack([
      Row(
        children: [
          Expanded(child: heading(d.name.isEmpty ? d.base.title : d.name)),
        ],
      ),
      if (step == 10 && d.hasStructures)
        tabRow(
          ['Model', 'Distribution'],
          ui.distribution ? 'Distribution' : 'Model',
          (s) => ui.distribution = s == 'Distribution',
        ),
      if (fields.isNotEmpty || step == 8)
        bar([
          for (final entry in fields.entries)
            tool(
              entry.key,
              () => setState(() {
                ui.terrainSteps.remove(step);
                if (step == 8) ui.caveRegion = false;
                if (step == 5) ui.biomeLayer = entry.value;
                if (step == 7) ui.waterLayer = entry.value;
              }),
              tab: true,
              active: !in3D && layer == entry.value,
              padding: 6,
            ),
          if (step == 8)
            tool(
              'Region caves',
              () => setState(() => ui.caveRegion = true),
              tab: true,
              active: caveRegion,
              tip:
                  'Show enclosed air, water and lava in region ${ui.rx}, ${ui.rz}',
              padding: 6,
            ),
          tool(
            step == 8 ? 'Terrain' : '3D',
            () => setState(() {
              if (step == 8) ui.caveRegion = false;
              ui.terrainSteps.add(step);
            }),
            tab: true,
            active: in3D && !caveRegion,
            tip: 'Open region ${ui.rx}, ${ui.rz} in 3D',
            padding: 6,
          ),
          if (!in3D && layer != null && layer.isNotEmpty) ...[
            tool(
              'Grid',
              () => setState(() => grid = !grid),
              active: grid,
              icon: ArcaneIcon.hash,
            ),
            if (layer == 'HEIGHT' || layer == 'RIVER')
              tool(
                'Shading',
                () => setState(() => ui.shade = !ui.shade),
                icon: ArcaneIcon.contrastIcon,
                active: ui.shade,
                tip: 'Light slopes from the northwest',
              ),
            tool(
              'Fit current region',
              () => setState(ui.fit),
              icon: ArcaneIcon.maximize,
              tip: 'Fit region ${ui.rx}, ${ui.rz} to the map',
            ),
          ],
        ], gap: 2),
      if (step == 9 && d.trees)
        tabRow(
          ['Region', 'Tree'],
          ui.singleTree ? 'Tree' : 'Region',
          (s) => ui.singleTree = s == 'Tree',
        ),
      if (live && !ui.settle(this, d) && (!host.hasEngine || landscape || distribution || layer == 'RIVER'))
        _RegionLoader('Sampling…', sceneHeight)
      else if (live && landscape)
        _DraftWorld(
          this,
          source!,
          seed,
          ui.rx,
          ui.rz,
          d.base.roof && !caveRegion ? d.sea + d.heights.$2 + 2 : null,
          cavities: caveRegion,
          height: sceneHeight,
          caption: switch (step) {
            3 => 'Geography region',
            4 => 'Region terrain',
            5 => 'Biome terrain',
            6 => 'Material terrain',
            7 => 'Water region',
            8 =>
              caveRegion ? 'Underground region caves' : 'Underground terrain',
            9 => 'Vegetation region',
            10 => 'Structure region',
            _ => 'Review region',
          },
        )
      else if (live && distribution)
        placementField(source!, ui.placement, '*', sceneHeight)
      else if (live) ...[
        _DraftField(
          this,
          source!,
          seed,
          sceneHeight,
          MapRequest(
            layer!,
            size: 512,
            x: area.x,
            z: area.z,
            scale: area.span / 512,
            borders: step == 4,
            shading: (layer == 'HEIGHT' || layer == 'RIVER') && ui.shade,
            water: layer == 'RIVER',
          ),
          searching: !ui.settle(this, d),
        ),
        hint(
          '3D and Review open region ${ui.rx}, ${ui.rz} at the center of the ${ui.selection == null ? "map" : "selection"}.',
        ),
      ] else if (sample) ...[
        templateRegion(d.base, 265),
        ...regionStatus(d.base),
      ] else ...[
        if (ui.caves case final caves?)
          _TerrainView(
            area: caves,
            initial: ui.cut,
            atlas: widget.atlas,
            height: sceneHeight,
            caption: 'Underground cutaway',
            example: false,
            minimal: true,
            sketch: true,
            save: saveAs('${source?.key ?? 'review'}-caves'),
          )
        else if (ui.model case final model?)
          ui.cameras
              .putIfAbsent((step, ui.subject), _ModelPreview.new)
              .show(this, model, ui.description, sceneHeight, initial: ui.cut, file: ui.file, sketch: ui.sketch)
        else if (preview != null)
          TerrainFrame.still(
            preview,
            step == 2 ? 298 : 245,
            ui.description,
            step,
          ).widget()
        else
          _RegionLoader('Sampling…', sceneHeight),
        hint(ui.description),
        if (ui.error.isNotEmpty) failure(ui.error),
      ],
      rule(),
      if (d.name.isNotEmpty) label(d.base.title, bold: true),
      hint(_heightsOf(d)),
      if (source != null)
        hint(
          '$regions ${regions == 1 ? "region" : "regions"}   /   $names ${names == 1 ? "biome" : "biomes"}',
        ),
    ], gap: 7);
  }

  Widget wizardAssignments(Creation d) {
    final land = ['starter', ...d.biomes.keys];
    return stack([
      group('Land biomes by region'),
      for (final (i, region) in ['starter', ...d.regions].indexed) ...[
        Row(
          children: [
            Expanded(child: label(d.regionName(region), bold: true)),
            if (d.assignments.containsKey(region))
              tool(
                'Reset ${d.regionName(region)}',
                () => setState(() => d.assignments.remove(region)),
                icon: ArcaneIcon.rotateCcw,
              ),
          ],
        ),
        bar([
          for (final key in land)
            tool(
              d.biomeName(key),
              () {
                final chosen = d.assigned(region, i, land).toSet();
                if (chosen.contains(key)) {
                  if (chosen.length == 1) return;
                  chosen.remove(key);
                } else {
                  chosen.add(key);
                }
                setState(() => d.assignments[region] = chosen);
              },
              active: d.assigned(region, i, land).contains(key),
              tip: 'Toggle ${d.biomeName(key)} in ${d.regionName(region)}',
            ),
        ]),
      ],
    ], gap: 5);
  }
}
