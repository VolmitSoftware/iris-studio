part of 'studio.dart';

/// A cave, a noise profile or one of its fields, cut open. Changes come in from the editor.
extension _CavePicture on _Studio {
  Widget cavePicture(double w, double h) =>
      splitView(w, h, caveScene(h, pack.read(path)), cavePosition(), width: 302, id: 'caves-$path');

  /// Where the sample is taken.
  Widget cavePosition() {
    final _CaveState ui = caveUI;
    final bool shape = fileType == 'caves' && pack.read(path)['noise'] == null;
    return stack(<Widget>[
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
      if (shape)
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
    ], gap: 7);
  }

  Widget caveHomeRow(_CaveState ui) {
    const String map = 'Cave map';
    final String home = caveHome(ui)?.biome ?? '';
    final Set<String> users = <String>{for (final String biome in biomesUsing(index, path)) 'biomes/$biome.json'};
    return homeRow('Cave biome', map, home, <String>[
      ...users,
      for (final String file in index.byType['biomes'] ?? const <String>[])
        if (!users.contains(file)) file,
    ], (String biome) => ui.home = biome, detail: (String file) => users.contains(file) ? 'Uses this cave' : '');
  }

  /// Where a cave is shown: in one of [files], or in [nowhere].
  Widget homeRow(
    String name,
    String nowhere,
    String home,
    List<String> files,
    void Function(String biome) update, {
    String Function(String file)? detail,
  }) {
    final String file = 'biomes/$home.json';
    return choiceButton(
      name,
      home.isEmpty ? nowhere : nameOf(file).full,
      () => pickChoice(
        'Shown in',
        home.isEmpty ? nowhere : file,
        Choices.of(<Choice>[Choice(nowhere), ...fileChoices(files, detail: detail).items]),
        (String choice) => setState(() => update(choice == nowhere ? '' : loadKey(choice))),
      ),
      title: 'Shown in',
    );
  }

  Widget caveScene(double h, Json doc, {List<Widget> tools = const <Widget>[]}) {
    final _CaveState ui = caveUI;
    final bool named = fileType == 'caves';
    ui.prepare(this, pack, path, named ? doc : <String, dynamic>{'noise': doc}, seed);
    final CaveVolume? cube = ui.volume;
    if (cube == null) {
      return _RegionLoader(ui.problem.isEmpty ? 'Sampling…' : ui.problem, math.max(206.0, h * .54),
          failed: ui.problem.isNotEmpty);
    }
    final axis = ui.axis;
    final slice = ui.slice;
    final current = switch (axis) {
      CavePlane.x => 'Z ${cube.z + slice}',
      CavePlane.z => 'X ${cube.x + slice}',
      _ => 'Y ${cube.y + slice}',
    };
    return inset(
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
          ...tools,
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
          if (named) ?needsIris(),
        ]),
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
            'No openings in this sample.',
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
                  nameOf('biomes/$key.json').title,
                  () => follow('biomes/$key.json'),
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
              ? 'Iris${ui.channel == 'Blocks' ? ' shape, sketched blocks' : ''}   ·   ${ui.together ? "Combined carving" : nameOf(path).title}   ·   seed ${cube.seed}'
              : 'Sketch   ·   seed ${cube.seed}',
        ),
      ], gap: 6),
    );
  }
}
