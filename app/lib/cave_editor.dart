part of 'studio.dart';

class _CaveState {
  String tab = 'Shape', channel = 'Geometry', file = '';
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
  CaveVolume? get volume => together && combined != null ? combined : design;
  void prepare(_Studio app, Pack pack, String path, Json doc, int seed) {
    if (file != path) {
      file = path;
      design = null;
      y = 0;
      final depth = doc['depth'];
      if (depth is Json) {
        y = ((caveNumber(depth['min'], CaveDepth.min) + caveNumber(depth['max'], CaveDepth.max)) / 2)
            .round();
      }
      if (doc['noise'] is Json) y = 0;
      tab = doc.containsKey('noise') ? 'Profile' : 'Shape';
      channel = 'Geometry';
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
    final visual = (
      volume,
      combined,
      axis,
      axis == CavePlane.cutaway ? null : slice,
      channel,
    );
    if (visual != render) {
      if (axis == CavePlane.cutaway) {
        openings = volume.openings(channel, other: combined);
      } else {
        image = volume.render(axis, slice, channel: channel, other: combined);
      }
      render = visual;
      readout.text = '';
    }
  }
}

/// The noise of a cave without one, which CaveNoise.smooth picks in Iris.
const Json _smoothNoise = <String, dynamic>{'style': 'SIMPLEX'};

extension _CaveEditor on _Studio {
  void createCave() => pickChoice(
    'Cave templates',
    '',
    Choices.of([
      for (final e in caveTemplates.entries)
        Choice(e.key, e.value.keys.map(words).join(' · ')),
    ]),
    (s) => newResource(type: 'caves', initial: caveTemplates[s]),
  );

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
        ui.channel = 'Geometry';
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

  Widget caveValue(
    _Fields owner,
    String key,
    Object fallback, {
    ({num min, num max})? limits,
    String? title,
  }) {
    final raw = owner.get(key, fallback);
    final name = owner.name(key);
    if (raw is Json) {
      final group = owner.whole(key, raw, prefix: name);
      return stack([
        bar([
          label(title ?? words(key), bold: true),
          tool(
            'Fix $name',
            () => owner.set(key, plain(caveNumber(raw, fallback))),
          ),
          if (owner.get(key) != null)
            tool('Edit $name', () => group.open(), icon: ArcaneIcon.pencil),
        ]),
        group.number('min', raw['min'] ?? CaveValue.min, min: limits?.min, max: limits?.max),
        group.number('max', raw['max'] ?? CaveValue.max, min: limits?.min, max: limits?.max),
        if (caveNumber(raw['min'], CaveValue.min) > caveNumber(raw['max'], CaveValue.max))
          hint('Minimum exceeds maximum.'),
        group.style('style', _smoothNoise, title: 'Range'),
      ], gap: 5);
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
          room.style('style', _smoothNoise, title: 'Room'),
          section(room, 'pillars', <String, dynamic>{}),
          if (pillars.object is Json) ...[
            caveValue(pillars, 'spacing', CavePillars.spacing, limits: CavePillars.spacingRange),
            caveValue(pillars, 'thickness', CavePillars.thickness, limits: CavePillars.thicknessRange),
            caveValue(pillars, 'flare', CavePillars.flare, limits: CavePillars.flareRange),
            if (pillars.get('vertical') != null) ...[
              caveValue(pillars, 'vertical', pillars.get('vertical'), limits: CavePillars.verticalRange),
              tool('Continuous pillars', () => pillars.set('vertical', null)),
            ] else
              tool(
                'Break pillars vertically',
                () => pillars.set('vertical', 32),
              ),
            pillars.style('style', _smoothNoise, title: 'Pillars'),
          ],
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
            () => run(() async {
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
                  ui.channel = 'Geometry';
                }),
                active: ui.together == combined,
              ),
          ]),
        if (viewError.isNotEmpty) hint(viewError),
        bar([
          for (final plane in CavePlane.values)
            tool(
              plane.title,
              () => setState(() {
                if (axis == CavePlane.cutaway && slice == 63 && plane != axis) {
                  ui.slice = 32;
                }
                if (axis != plane && plane == CavePlane.cutaway) ui.slice = 63;
                ui.axis = plane;
              }),
              active: axis == plane,
              tab: true,
            ),
        ], gap: 2),
        bar([
          for (final item in [
            'Geometry',
            'Biome',
            if (cube.density != null) 'Density',
            if (ui.combined != null && ui.design!.exact) 'Difference',
          ])
            tool(
              item,
              () => setState(() {
                ui.channel = item;
                if (item == 'Difference') ui.together = false;
              }),
              active: ui.channel == item,
            ),
          hint('64³   $current'),
        ], gap: 4),
        LayoutBuilder(
          builder: (_, bounds) {
            final side = math.min(bounds.maxWidth, math.max(206.0, h * .54));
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
              final text = cube.describe(axis, u, v, slice);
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
        if (axis == CavePlane.cutaway && !ui.openings!.hasOpenings)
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
        else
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
              ? 'Iris   ·   ${ui.together ? "Combined carving" : loadKey(path)}   ·   seed ${cube.seed}'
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
