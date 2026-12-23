part of 'studio.dart';

class _CaveState {
  String tab = 'Shape', channel = 'Blocks', file = '';
  final _Readout readout = _Readout();
  int x = 0, y = 0, z = 0, offset = 0, slice = 63;
  CavePlane axis = CavePlane.cutaway;
  bool region = true;
  RegionVolume? openings;
  Pixels Function()? frame;
  Object? revision, render, sampled;
  Object? _spot;
  PreviewInputs? _inputs;
  String problem = '';
  final LatestSketch<CaveVolume> _shape = LatestSketch<CaveVolume>();
  CaveVolume? design, combined;
  bool together = false;
  Pixels? image;

  /// The pillar form whose settings are open.
  int form = -1;

  /// The cave biome the blocks are shown in. Empty asks the region map.
  String? home;
  final LatestSketch<CaveScene> _dressing = LatestSketch<CaveScene>();
  CaveScene? scene;
  CaveVolume? _dressed;
  CaveHome? _place;
  Pack? _dressedIn;
  CaveVolume? get volume => together && combined != null ? combined : design;
  void prepare(_Studio app, Pack pack, String path, Json doc, int seed) {
    if (file != path) {
      file = path;
      design = null;
      scene = null;
      home = null;
      form = -1;
      y = CaveLook.of(pack, path)?.at?.y ?? 0;
      tab = doc.containsKey('noise') ? 'Profile' : 'Shape';
      channel = 'Blocks';
      if (axis == CavePlane.cutaway) slice = CaveVolume.n - 1;
    }
    final key = (pack, path, x, y, z, seed, offset);
    if (revision != key) {
      revision = key;
      final Object spot = (path, x, y, z, seed, offset);
      // A volume from Iris goes with every edit, a sketch only with its inputs.
      final bool current = spot == _spot && design?.exact == false && (_inputs?.matches(pack) ?? false);
      if (!current || _shape.busy) {
        final CavePosition at = CavePosition(path, x: x, y: y, z: z, offset: offset);
        _shape.ask(() => app.sketches.cave(pack, seed, at, doc), (CaveVolume cube) {
          if (!app.mounted || file != path || sampled == revision) return;
          app.setState(() {
            design = cube;
            problem = '';
            _spot = spot;
            _inputs = _shape.inputs;
          });
        }, (Object error) {
          if (!app.mounted || revision != key) return;
          app.setState(() {
            design = null;
            problem = error is FormatException ? error.message : '$error';
          });
        });
      }
      combined = null;
      together = false;
      readout.text = '';
      if (channel == 'Difference' ||
          (channel == 'Density' && design?.density == null)) {
        channel = 'Geometry';
      }
    }
    final volume = this.volume;
    if (volume == null) return;
    if (channel == 'Density' && volume.density == null) channel = 'Geometry';
    if (channel == 'Blocks') _dress(app, pack, seed, volume, together ? null : app.caveHome(this), doc);
    final CaveScene? dressed = scene;
    final visual = (
      volume,
      combined,
      axis,
      axis == CavePlane.cutaway ? null : slice,
      channel,
      channel == 'Blocks' ? (dressed, app.widget.atlas) : null,
    );
    if (visual != render) {
      if (channel == 'Blocks') {
        if (dressed != null) {
          if (axis == CavePlane.cutaway) {
            openings = dressed.volume;
          } else {
            image = dressed.slice(app.widget.atlas, axis, slice);
          }
        }
      } else if (axis == CavePlane.cutaway) {
        openings = volume.openings(channel, other: combined);
      } else {
        image = volume.render(axis, slice, channel: channel, other: combined);
      }
      render = visual;
      readout.text = '';
    }
  }

  void _dress(_Studio app, Pack pack, int seed, CaveVolume volume, CaveHome? place, Json doc) {
    if (identical(volume, _dressed) && place == _place && (identical(pack, _dressedIn) || !_dressing.busy && (_dressing.inputs?.matches(pack) ?? false))) {
      return;
    }
    _dressed = volume;
    _place = place;
    _dressedIn = pack;
    final CaveVolume shown = volume.exact && place != null ? volume.painted(doc) : volume;
    _dressing.ask(() => app.sketches.dress(pack, seed, shown, home: place), (CaveScene next) {
      if (!app.mounted || !identical(volume, this.volume)) return;
      app.setState(() {
        if (scene == null && axis == CavePlane.cutaway) slice = next.roof;
        scene = next;
      });
    }, (Object error) {
      if (!app.mounted || !identical(volume, _dressed)) return;
      app.setState(() {
        channel = 'Geometry';
        app.message = error is FormatException ? error.message : '$error';
      });
    });
  }

  /// The highest layer the cutaway starts with. Rock over a room would hide it.
  int get _roof => channel == 'Blocks' ? scene?.roof ?? CaveVolume.n - 1 : CaveVolume.n - 1;

  void look(String next) {
    final bool cut = axis == CavePlane.cutaway && (next == 'Blocks') != (channel == 'Blocks');
    channel = next;
    if (cut) slice = _roof;
  }

  void turn(CavePlane plane) {
    if (plane == axis) return;
    if (plane == CavePlane.cutaway) {
      slice = _roof;
    } else if (axis == CavePlane.cutaway) {
      slice = CaveVolume.n ~/ 2;
    }
    axis = plane;
  }
}

/// The noise of a cave without one, which CaveNoise.smooth picks in Iris.
const Json _smoothNoise = <String, dynamic>{'style': 'SIMPLEX'};

extension _CaveEditor on _Studio {
  void createCave() {
    Json? pillars(String name) => caveTemplates[name]!['cavern']?['pillars'];
    pickChoice(
      'Cave templates',
      '',
      Choices.of(<Choice>[
        for (final MapEntry<String, Json> e in caveTemplates.entries)
          Choice(e.key, <String>[
            for (final String part in const <String>['cavern', 'tunnel', 'noise'])
              if (e.value.containsKey(part)) words(part),
            for (final Json form in pillars(e.key)?['forms'] ?? const <Json>[]) words('${form['shape']}'.toLowerCase()),
          ].join(' · ')),
      ]),
      (String s) => newResource(type: 'caves', initial: caveTemplates[s]),
      art: (Choice choice) {
        final Json? standing = pillars(choice.key);
        return SizedBox(
          width: 57,
          height: 57,
          child: standing == null
              ? Center(child: art('caves', size: 28))
              : picture(pillarPicture(standing['forms'][0], standing['thickness'], size: 57), width: 57, height: 57, alt: ''),
        );
      },
      artHeight: 64,
    );
  }

  void sampleCave({bool combined = false}) {
    final ui = caveUI, source = pack, key = ui.revision;
    final point = CavePosition(
      combined ? null : path,
      x: ui.x,
      y: ui.y,
      z: ui.z,
      offset: combined ? 0 : ui.offset,
    );
    generateView<CaveVolume>(
      (report) => renderTool(
        CaveTool(seed, point),
        report,
        () => host.cave(source, seed, point, report: report),
      ),
      (cube) {
        if (key != ui.revision) return;
        if (combined) {
          ui.combined = cube;
        } else {
          ui.design = cube;
          ui.sampled = key;
        }
        ui.together = combined;
      },
    );
  }

  void useCave() {
    final cave = path;
    selectAsset(
      'Place ${loadKey(cave)}',
      [
        for (final type in caveHosts)
          ...?index.byType[type],
      ],
      '',
      (file) {
        var mode = pack.read(file)['caveMode'] ?? IrisDimension.caveMode;
        panel(
          'Cave assignment',
          (w, h) => scroll(
            stack([
              heading(file),
              hint(
                'Choose how this host combines its shapes with inherited caves.',
              ),
              bar([
                for (final value in IrisEnums.Mode)
                  tool(
                    value,
                    () => setState(() => mode = value),
                    active: mode == value,
                  ),
              ]),
              if (mode == 'DISABLE')
                hint('This mode clears inherited shapes and skips this list.'),
              bar([
                action('Assign cave', () {
                  closePanel();
                  try {
                    final next = pack.placeCave(cave, file, mode: mode);
                    change(() => history!.edit(next));
                  } catch (e) {
                    setState(() => message = e.toString());
                  }
                }, primary: true),
              ]),
            ]),
            h,
          ),
        );
      },
    );
  }

  CaveHome? caveHome(_CaveState ui) {
    final String? biome = ui.home ?? biomesUsing(index, ui.file).firstOrNull;
    return biome == null || biome.isEmpty ? null : homeOf(index, biome);
  }

  /// A number, or a range of them. Pillars pick [each] their own value from a
  /// range, so only there it needs no noise.
  Widget caveValue(
    _Fields owner,
    String key,
    Object fallback, {
    ({num min, num max})? limits,
    String? title,
    bool each = false,
  }) {
    final raw = owner.get(key, fallback);
    final name = owner.name(key);
    if (raw is Json) {
      final group = owner.whole(key, raw, prefix: name);
      final bool styled = !each || raw['style'] != null;
      Widget end(String key, num usual) => Expanded(
        child: group.number(key, raw[key] ?? usual, title: words(key), min: limits?.min, max: limits?.max, width: 31),
      );
      return stack([
        Row(
          children: [
            Expanded(child: label(title ?? words(key), size: 12, muted: true)),
            if (!styled)
              tool('Vary $name by place', () => group.set('style', _smoothNoise), icon: ArcaneIcon.waves),
            if (owner.get(key) != null)
              tool('Edit $name', () => group.open(), icon: ArcaneIcon.pencil),
            tool(
              'Fix $name',
              () => owner.set(key, plain(caveNumber(raw, fallback))),
              icon: ArcaneIcon.slidersHorizontal,
              active: true,
            ),
          ],
        ),
        Row(spacing: 7, children: [end('min', CaveValue.min), end('max', CaveValue.max)]),
        if (caveNumber(raw['min'], CaveValue.min) > caveNumber(raw['max'], CaveValue.max))
          hint('Minimum exceeds maximum.'),
        if (styled) group.style('style', _smoothNoise, title: 'Range'),
      ], gap: 4);
    }
    return Row(
      spacing: 2,
      children: [
        Expanded(
          child: owner.number(
            key,
            raw,
            title: title,
            min: limits?.min,
            max: limits?.max,
            width: 98,
          ),
        ),
        tool(
          'Vary $name',
          () => owner.set(key, {'min': raw, 'max': raw}),
          icon: ArcaneIcon.slidersHorizontal,
        ),
      ],
    );
  }

  Widget caveControls(Json doc) {
    final ui = caveUI, root = _Fields(this, doc);
    final profile = fileType == 'snippet/cave-profile' || doc['noise'] != null;
    final field = fileType == 'snippet/cave-field-module';
    final tabs = field
        ? ['Module']
        : profile
        ? ['Profile', 'Modules', 'Position']
        : ['Shape', 'Limits', 'Fluids', 'Position'];
    if (!tabs.contains(ui.tab)) ui.tab = tabs.first;
    final cave = doc.containsKey('noise') ? root.child('noise') : root;
    final room = root.child('cavern', prefix: 'Cavern'),
        pillars = room.child('pillars', prefix: 'Pillars'),
        tunnel = root.child('tunnel', prefix: 'Tunnel');
    final spacing = tunnel.child('spacing', prefix: 'Spacing');
    final Json dimension = pack.read(pack.dimension);
    final WorldHeight world = WorldHeight.read(dimension, pack);
    Widget section(_Fields f, String key, Json value) {
      final enabled = f.get(key) != null;
      final label = words(key);
      final removable =
          key == 'pillars' || (doc['cavern'] != null && doc['tunnel'] != null);
      return Row(
        children: [
          Expanded(child: heading(label)),
          if (enabled)
            tool('Edit $label', () => f.open(key), icon: ArcaneIcon.pencil),
          if (!enabled || removable)
            tool(
              '${enabled ? 'Remove' : 'Add'} $key',
              () => f.set(key, enabled ? null : value),
              icon: enabled ? ArcaneIcon.x : ArcaneIcon.plus,
            ),
        ],
      );
    }

    List<Widget> heights(_Fields f, Json fallback, {String? bottom, String? top}) {
      final Json range = f.get('verticalRange') == null
          ? fallback
          : const <String, dynamic>{'min': IrisRange.min, 'max': IrisRange.max};
      final _Fields row = f.whole('verticalRange', fallback);
      return [
        row.number('min', range['min'], title: bottom),
        row.number('max', range['max'], title: top),
      ];
    }

    Widget module(_Fields f) => stack([
      f.style('style', IrisCaveFieldModule.style),
      f.number('weight', IrisCaveFieldModule.weight),
      f.number('threshold', IrisCaveFieldModule.threshold),
      f.toggle('invert', IrisCaveFieldModule.invert),
      ...heights(f, IrisCaveFieldModule.verticalRange, bottom: 'Bottom offset', top: 'Top offset'),
    ], gap: 6);
    final modules = cave.get('modules');
    return stack([
      bar([
        for (final name in tabs)
          tool(
            name,
            () => setState(() => ui.tab = name),
            active: ui.tab == name,
            tab: true,
            padding: 7,
          ),
      ], gap: 2),
      if (field)
        module(cave)
      else if (ui.tab == 'Position') ...[
        group('Sample center'),
        for (final key in ['X', 'Y', 'Z'])
          inspectorField(
            'Cave $key',
            switch (key) {
              'X' => ui.x,
              'Y' => ui.y,
              _ => ui.z,
            },
            (v) => setState(() {
              if (key == 'X') {
                ui.x = v;
              } else if (key == 'Y') {
                ui.y = v;
              } else {
                ui.z = v;
              }
            }),
            title: key,
            min: -30000000,
            max: 30000000,
          ),
        if (!profile)
          inspectorField(
            'Seed offset',
            ui.offset,
            (v) => setState(() => ui.offset = v),
          ),
        bar([
          tool(
            'Map center',
            () => setState(() {
              ui.x = mapX;
              ui.z = mapZ;
            }),
          ),
          tool(
            'Origin',
            () => setState(() {
              ui.x = ui.y = ui.z = ui.offset = 0;
            }),
          ),
        ]),
        if (!profile)
          hint('The seed offset affects only the named shape in this preview.'),
      ] else if (profile && cave.object is String)
        rowItem('Open profile', () => openResource('${cave.object}.json'))
      else if (ui.tab == 'Profile') ...[
        if (fileType != 'caves' || cave.get('enabled', IrisCaveProfile.enabled) != true)
          cave.toggle('enabled', IrisCaveProfile.enabled)
        else
          hint(
            'Named noise profiles stay enabled. Remove the assignment to disable this one.',
          ),
        if (fileType == 'caves') root.reference('biome', 'biomes'),
        group('Height above floor'),
        ...heights(cave, IrisCaveProfile.verticalRange),
        cave.number('surfaceClearance', IrisCaveProfile.surfaceClearance),
        cave.toggle('allowSurfaceBreak', IrisCaveProfile.allowSurfaceBreak),
        group('Density'),
        cave.style('baseDensityStyle', IrisCaveProfile.baseDensityStyle, title: 'Base'),
        cave.number('baseWeight', IrisCaveProfile.baseWeight),
        cave.style('detailDensityStyle', IrisCaveProfile.detailDensityStyle, title: 'Detail'),
        cave.number('detailWeight', IrisCaveProfile.detailWeight),
        cave.style('warpStyle', IrisCaveProfile.warpStyle, title: 'Warp'),
        cave.number('warpStrength', IrisCaveProfile.warpStrength),
        cave.number('thresholdBias', IrisCaveProfile.thresholdBias),
        cave.number('sampleStep', IrisCaveProfile.sampleStep),
        cave.toggle('adaptiveSampling', IrisCaveProfile.adaptiveSampling),
        bar([tool('Profile settings', () => cave.open())]),
      ] else if (ui.tab == 'Modules') ...[
        bar([
          action(
            'Add module',
            () => chooseNoise(
              IrisCaveFieldModule.style['style'],
              (id) => cave.append('modules', {
                'style': {'style': id},
              }),
            ),
          ),
        ]),
        if (modules is List)
          for (final (i, v) in modules.indexed) ...[
            Row(
              children: [
                Expanded(child: heading('Module ${i + 1}')),
                tool(
                  'Module settings',
                  () => cave.child('modules').open(i),
                  icon: ArcaneIcon.pencil,
                ),
                tool(
                  'Remove module',
                  () => cave.removeAt('modules', i),
                  icon: ArcaneIcon.x,
                ),
              ],
            ),
            if (v is Json)
              module(cave.child('modules').child(i, prefix: 'Module ${i + 1}'))
            else
              rowItem('$v', () => openResource('$v.json')),
          ],
      ] else if (ui.tab == 'Limits') ...[
        group('Absolute world Y'),
        if (doc['depth'] == null)
          bar([
            action(
              'Limit depth',
              () => root.set('depth', {'min': -48, 'max': 30}),
            ),
          ])
        else ...[
          caveValue(
            root.child('depth'),
            'min',
            CaveDepth.min,
            title: 'Bottom',
          ),
          caveValue(root.child('depth'), 'max', CaveDepth.max, title: 'Top'),
          tool('All heights', () => root.set('depth', null)),
        ],
        caveValue(root, 'fade', IrisCave.fade, limits: IrisCave.fadeRange),
        root.toggle('opensToSurface', IrisCave.opensToSurface),
        caveValue(
          root,
          'surfaceClearance',
          IrisCave.surfaceClearance,
          limits: IrisCave.surfaceClearanceRange,
          title: 'Cover',
        ),
        caveValue(root, 'ceilingFade', IrisCave.ceilingFade, limits: IrisCave.ceilingFadeRange),
        root.number('priority', IrisCave.priority),
        if (doc.containsKey('seed')) ...[
          root.number('seed', seed),
          tool('Seed from cave key', () => root.set('seed', null)),
        ] else
          tool('Set explicit seed', () => root.set('seed', seed)),
        root.reference('biome', 'biomes'),
      ] else if (ui.tab == 'Fluids') ...[
        root.toggle('allowFluid', IrisCave.allowFluid),
        root.options('fluid', IrisCave.fluid),
        root.number('fluidLevel', world.sea),
        root.number(
          'fluidMinDepthBelowSurface',
          IrisCave.fluidMinDepthBelowSurface,
          title: 'Min cover',
        ),
        root.toggle('fluidRequiresFloor', IrisCave.fluidRequiresFloor),
        rule(),
        root.toggle('allowLava', IrisCave.allowLava),
        root.number(
          'lavaLevel',
          world.floor + numberOr(dimension['caveLavaHeight'], IrisDimension.caveLavaHeight),
        ),
        tool(
          'Inherit fluid levels',
          () => root.update(
            (d) => d
              ..remove('fluidLevel')
              ..remove('lavaLevel'),
          ),
        ),
        hint('Lava below its cutoff takes priority over pockets.'),
      ] else ...[
        section(root, 'cavern', <String, dynamic>{}),
        if (room.object is Json) ...[
          caveValue(room, 'size', CaveCavern.size, limits: CaveCavern.sizeRange),
          caveValue(room, 'height', CaveCavern.height, limits: CaveCavern.heightRange),
          caveValue(room, 'coverage', CaveCavern.coverage, limits: CaveCavern.coverageRange),
          caveValue(room, 'roughness', CaveCavern.roughness, limits: CaveCavern.roughnessRange),
          room.number('terraces', CaveCavern.terraces, width: 98),
          room.style('style', _smoothNoise, title: 'Room'),
          section(room, 'pillars', <String, dynamic>{}),
          if (pillars.object is Json) ...pillarControls(pillars),
        ],
        rule(),
        section(root, 'tunnel', <String, dynamic>{}),
        if (tunnel.object is Json) ...[
          caveValue(tunnel, 'width', CaveTunnel.width, limits: CaveTunnel.widthRange),
          if (tunnel.get('height') != null) ...[
            caveValue(tunnel, 'height', tunnel.get('height'), limits: CaveTunnel.heightRange),
            tool('Round tunnel', () => tunnel.set('height', null)),
          ] else
            tool(
              'Set tunnel height',
              () => tunnel.set('height', tunnel.get('width', CaveTunnel.width)),
            ),
          spacing.number(
            'horizontal',
            CaveTunnelSpacing.horizontal,
            title: 'Horizontal gap',
          ),
          spacing.number(
            'vertical',
            CaveTunnelSpacing.vertical,
            title: 'Vertical gap',
          ),
          caveValue(tunnel, 'verticalWarp', CaveTunnel.verticalWarp, limits: CaveTunnel.verticalWarpRange),
          tunnel.style('warp', _smoothNoise, title: 'Warp'),
          if (tunnel.get('coverage') is Json) ...[
            caveValue(
              tunnel.child('coverage'),
              'share',
              CaveTunnelCoverage.share,
              limits: CaveTunnelCoverage.shareRange,
            ),
            caveValue(
              tunnel.child('coverage'),
              'softness',
              CaveTunnelCoverage.softness,
              limits: CaveTunnelCoverage.softnessRange,
            ),
            tunnel.child('coverage').style('style', _smoothNoise, title: 'Coverage'),
          ] else ...[
            tunnel.number('coverage', CaveTunnelCoverage.share),
            tool(
              'Shape coverage',
              () => tunnel.set('coverage', {
                'share': tunnel.get('coverage', CaveTunnelCoverage.share),
              }),
            ),
          ],
        ],
      ],
    ], gap: 7);
  }

  Widget caveHomeRow(_CaveState ui) {
    const String map = 'Cave map';
    final Set<String> users = <String>{...biomesUsing(index, path)};
    final String home = caveHome(ui)?.biome ?? '';
    return choiceRow(
      'Cave biome',
      home.isEmpty ? map : home,
      Choices(() => <Choice>[
        const Choice(map),
        for (final String biome in users) Choice(biome, 'Uses this cave', 'biomes/$biome.json'),
        for (final String file in index.byType['biomes'] ?? const <String>[])
          if (!users.contains(loadKey(file))) Choice(loadKey(file), '', file),
      ], known: (String _) => true),
      (String biome) => setState(() => ui.home = biome == map ? '' : biome),
      title: 'Shown in',
    );
  }

  Widget caveDesigner(double w, double h, Json doc) {
    final ui = caveUI, named = fileType == 'caves';
    ui.prepare(this, pack, path, named ? doc : {'noise': doc}, seed);
    final cube = ui.volume;
    if (cube == null) {
      return splitView(
        w,
        h,
        _RegionLoader(ui.problem.isEmpty ? 'Sampling…' : ui.problem, math.max(206.0, h * .54),
            failed: ui.problem.isNotEmpty),
        caveControls(doc),
        width: 344,
        id: 'caves-$path',
      );
    }
    final axis = ui.axis;
    final slice = ui.slice;
    final current = switch (axis) {
      CavePlane.x => 'Z ${cube.z + slice}',
      CavePlane.z => 'X ${cube.x + slice}',
      _ => 'Y ${cube.y + slice}',
    };
    final scene = inset(
      stack([
        previewToolbar([
          if (canSampleTools && named) ...[
            action(
              'Sample design',
              generating ? null : sampleCave,
              primary: true,
            ),
            action(
              'Combined carving',
              generating ? null : () => sampleCave(combined: true),
            ),
          ],
          action('Cave templates', createCave),
          if (named) action('Assign cave', useCave),
          tool(
            'Save cave image',
            ui.channel == 'Blocks' && ui.scene == null ? null : () => run(() async {
              await host.save(
                '${loadKey(path).split("/").last}-cave.png',
                (axis == CavePlane.cutaway ? ui.frame!() : ui.image!).png(),
              );
            }),
            icon: ArcaneIcon.download,
          ),
        ], available: named),
        if (ui.combined != null)
          bar([
            for (final combined in [false, true])
              tool(
                combined ? 'Combined' : 'Design',
                () => setState(() {
                  ui.together = combined;
                  if (ui.channel == 'Difference') ui.look('Geometry');
                }),
                active: ui.together == combined,
              ),
          ]),
        if (viewError.isNotEmpty) hint(viewError),
        bar([
          for (final plane in CavePlane.values)
            tool(
              plane.title,
              () => setState(() => ui.turn(plane)),
              active: axis == plane,
              tab: true,
            ),
        ], gap: 2),
        bar([
          for (final item in [
            'Blocks',
            'Geometry',
            'Biome',
            if (cube.density != null) 'Density',
            if (ui.combined != null && ui.design!.exact) 'Difference',
          ])
            tool(
              item,
              () => setState(() {
                ui.look(item);
                if (item == 'Difference') ui.together = false;
              }),
              active: ui.channel == item,
            ),
          hint('64³   $current'),
        ], gap: 4),
        if (ui.channel == 'Blocks' && !ui.together) caveHomeRow(ui),
        LayoutBuilder(
          builder: (_, bounds) {
            final side = math.min(bounds.maxWidth, math.max(206.0, h * .54));
            if (ui.channel == 'Blocks' && ui.scene == null) return _RegionLoader('Sampling…', side);
            if (axis == CavePlane.cutaway) {
              return _TerrainView(
                key: ValueKey(path),
                area: ui.openings,
                minimal: true,
                initial: cube.y + slice,
                atlas: widget.atlas,
                height: side,
                caption: 'Cave volume',
                example: false,
                capture: (pixels) => ui.frame = pixels,
                save: (_) {},
              );
            }
            void point(double x, double y) {
              final u = (x * 64).floor().clamp(0, 63),
                  v = (y * 64).floor().clamp(0, 63);
              final (int a, int b, int c) = axis.position(u, v, slice);
              final text = <String>[
                cube.describe(axis, u, v, slice),
                if (ui.channel == 'Blocks') words(ui.scene!.block(a, b, c).split('[').first.split(':').last),
              ].join('   ·   ');
              if (!ui.readout.show(text)) setState(() {});
            }

            return TerrainFrame.still(
              ui.image!,
              side,
              'Cave volume',
              (path, axis),
              pick: point,
              hover: point,
            ).widget();
          },
        ),
        Row(
          spacing: 5,
          children: [
            tool(
              'Previous slice',
              slice == 0 ? null : () => setState(() => ui.slice--),
              icon: ArcaneIcon.chevronLeft,
            ),
            Expanded(
              child: Slider(
                label: 'Cave slice',
                min: 0,
                max: 63,
                value: slice.toDouble(),
                onChanged: (n) => setState(() => ui.slice = n.round()),
              ),
            ),
            tool(
              'Next slice',
              slice == 63 ? null : () => setState(() => ui.slice++),
              icon: ArcaneIcon.chevronRight,
            ),
            label(current, size: 12, mono: true),
          ],
        ),
        if (cube.counts[CaveCell.rock.index] + cube.counts[CaveCell.pillar.index] == CaveVolume.total)
          hint(
            'No openings in this sample. Move the sample or change the depth.',
          ),
        if (ui.readout.text.isNotEmpty)
          _ReadoutLabel(ui.readout, (text) => label(text, mono: true, size: 12, wrap: true)),
        if (ui.channel == 'Difference')
          hint(
            'Mint · shared opening   Gold · design only   Pink · combined only',
          )
        else if (ui.channel == 'Density')
          hint('Blue · low density   Red · high density')
        else if (ui.channel == 'Biome')
          bar([
            for (final (i, key) in cube.biomes.indexed)
              if (key.isNotEmpty)
                rowItem(
                  key,
                  () => openResource('biomes/$key.json'),
                  leading: swatch(cube.biomeColors[i]),
                ),
            if (cube.biomes.where((s) => s.isNotEmpty).isEmpty)
              hint('No biome assignment in this sample.'),
          ])
        else if (ui.channel == 'Geometry')
          bar([
            for (final cell in CaveCell.values)
              if (cube.counts[cell.index] > 0)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 5,
                  children: [
                    swatch(cell.rgb),
                    label(
                      '${cell.title}  ${cube.counts[cell.index]}',
                      size: 11,
                    ),
                  ],
                ),
          ], gap: 12),
        hint(
          cube.exact
              ? 'Iris${ui.channel == 'Blocks' ? ' shape, sketched blocks' : ''}   ·   ${ui.together ? "Combined carving" : loadKey(path)}   ·   seed ${cube.seed}'
              : 'Shape sketch · approximate spacing, openings and fluids. Sample in Iris for generated caves.',
        ),
        for (final link in index.usedBy[path] ?? const <Link>[])
          rowItem(
            link.from,
            () => openResource(
              link.from,
              trail: link.trail.take(link.trail.length - 1).toList(),
            ),
            leading: fileIcon(link.from),
          ),
      ], gap: 6),
    );
    return splitView(
      w,
      h,
      scene,
      caveControls(doc),
      width: 344,
      id: 'caves-$path',
    );
  }
}
