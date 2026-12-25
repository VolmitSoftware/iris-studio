part of 'studio.dart';

class _CaveState {
  String tab = 'Shape', channel = 'Blocks', file = '';
  final _Readout readout = _Readout();
  int x = 0, y = 0, z = 0, offset = 0, slice = 63;

  /// Whether the center is chosen. A cave starts where it shows well.
  bool placed = false;

  /// The seed and the offset that the center was found for. Another one may be solid there.
  Object? _found;
  CavePlane axis = CavePlane.cutaway;
  RegionVolume? openings;
  Object? revision, render, sampled;
  Object? _spot;
  PreviewInputs? _inputs;
  String problem = '';

  /// What Iris found, where [problem] is about a file of the pack.
  NoiseProblem? found;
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
      x = y = z = offset = 0;
      placed = false;
      _found = null;
      tab = doc.containsKey('noise') ? 'Profile' : 'Shape';
      channel = 'Blocks';
      if (axis == CavePlane.cutaway) slice = CaveVolume.n - 1;
    }
    if (_found != null && _found != (seed, offset)) placed = false;
    Object spotNow() => (path, placed ? (x, y, z) : null, seed, offset);
    final Object spot = spotNow(), key = (pack, spot);
    if (revision != key) {
      revision = key;
      // A volume from a world goes with every edit, one alone only with its inputs.
      final bool current = spot == _spot && design?.ground != null && (_inputs?.matches(pack) ?? false);
      if (!current || _shape.busy) {
        final CavePosition at = placed ? CavePosition(path, x: x, y: y, z: z, offset: offset) : CavePosition.open(path, offset: offset);
        _shape.ask(() => app.sketches.cave(pack, seed, at, doc), (CaveVolume cube) {
          if (!app.mounted || file != path || sampled == revision || at.open && placed) return;
          app.setState(() {
            design = cube;
            problem = '';
            found = null;
            _spot = spot;
            if (at.open) {
              move(x: cube.x + CaveVolume.n ~/ 2, y: cube.y + CaveVolume.n ~/ 2, z: cube.z + CaveVolume.n ~/ 2);
              _found = (seed, offset);
              _spot = spotNow();
              if (revision == key) revision = (pack, _spot);
            }
            _inputs = _shape.inputs;
          });
          app.heard('Cave $path', pack);
        }, (Object error) {
          if (!app.mounted || revision != key) return;
          app.setState(() {
            design = null;
            problem = problemText(error);
            found = error is NoiseProblem ? error : null;
          });
          app.heard('Cave $path', pack, problem, found);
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
    final CaveVolume shown = volume.ground == null && place != null ? volume.painted(doc) : volume;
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
        app.message = problemText(error);
      });
    });
  }

  /// The highest layer the cutaway starts with. Rock over a room would hide it.
  int get _roof => channel == 'Blocks' ? scene?.roof ?? CaveVolume.n - 1 : CaveVolume.n - 1;

  void move({int? x, int? y, int? z}) {
    this.x = x ?? this.x;
    this.y = y ?? this.y;
    this.z = z ?? this.z;
    placed = true;
    _found = null;
  }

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
      'Place ${nameOf(cave).title}',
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
              heading(nameOf(file).full),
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
                    setState(() => message = problemText(e));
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
      else if (ui.tab == 'Position')
        cavePosition()
      else if (profile && cave.object is String)
        rowItem('Open profile', () => openResource('${cave.object}.json'))
      else if (ui.tab == 'Profile') ...[
        if (fileType != 'caves' || cave.get('enabled', IrisCaveProfile.enabled) != true)
          cave.toggle('enabled', IrisCaveProfile.enabled),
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

  Widget caveDesign(double w, double h) {
    final Json doc = pack.read(path);
    return splitView(
      w,
      h,
      caveScene(h, tools: <Widget>[
        action('Cave templates', createCave),
        if (fileType == 'caves') action('Assign cave', useCave),
      ]),
      caveControls(doc),
      width: 344,
      id: 'caves-$path',
    );
  }
}
