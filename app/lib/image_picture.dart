part of 'studio.dart';

/// An image or an image map with its place in the world. Changes come in from the editor.
extension _ImagePicture on _Studio {
  Widget imagePicture(double w, double h) {
    final Json? doc = path.endsWith('.png') ? null : pack.read(path);
    final (MapBindings bindings, Json? current) = openImage(doc);
    final Widget scene = imageScene(h, doc);
    if (doc == null) return scroll(scene, h, id: 'png-$path');
    return splitView(w, h, scene, imageFacts(bindings, current), width: 302, id: 'image-$path');
  }

  /// The colors of the open map and what they stand for, and the places that use it.
  Widget imageFacts(MapBindings bindings, Json? current) {
    final _ImageState ui = imageUI;
    final ImageField? field = ui.field;
    final PngSource? source = ui.source;
    final List<Json> uses = <Json>[
      for (final Json entry in bindings.items) if (entry['map'] == loadKey(path)) entry,
    ];
    String? drawing(String target) =>
        ui.channel == 'SURFACE_BLOCK' ? null : '${ui.channel == 'REGION' ? 'regions' : 'biomes'}/$target.json';
    return stack(<Widget>[
      if (field != null && source != null && field.categorical) ...<Widget>[
        group(counted(field.legend.length, 'legend entry', 'legend entries')),
        for (final MapEntry<int, String> entry in field.legend.entries.take(64))
          rowItem(
            rgbKey(entry.key),
            switch (drawing(entry.value)) {
              null => () => inspectBlock(entry.value),
              final String file => pack.files.containsKey(file) ? () => follow(file) : null,
            },
            text: switch (drawing(entry.value)) {
              null => blockName(entry.value),
              final String file => nameOf(file).title,
            },
            leading: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 6,
              children: <Widget>[
                swatch(entry.key, 22),
                if (ui.channel == 'SURFACE_BLOCK') blockIcon(entry.value, 26),
              ],
            ),
            height: 36,
            trailing: label('${source.colours[entry.key] ?? 0} px', size: 11, muted: true),
          ),
        if (field.legend.length > 64) hint('First 64 colors'),
      ],
      group('Used in ${nameOf(ui.dimension).title}'),
      if (uses.isEmpty) hint('Not used'),
      for (final Json use in uses)
        rowItem(
          'Binding ${use['key']}',
          () => setState(() => ui.binding = '${use['key']}'),
          text: '${use['key']}',
          active: use == current,
          trailing: label('${use['application'] ?? IrisImageMapBinding.application}', muted: true, size: 11),
        ),
      if (current?['masks'] case final List<dynamic> masks)
        for (final Object? mask in masks)
          if (mask is Json) hint('Mask   ${nameOf('image-maps/${mask['map']}.json').title}'),
    ], gap: 6);
  }

  String rawImage(Json? doc) => doc == null ? path : 'images/${doc['source']}.png';

  /// Samples the open image in the dimension chosen for it, with the binding that uses it.
  (MapBindings, Json?) openImage(Json? doc) {
    final _ImageState ui = imageUI;
    if (!pack.files.containsKey(ui.dimension)) ui.dimension = pack.dimension;
    final MapBindings bindings = MapBindings(pack.read(ui.dimension));
    final Iterable<Json> matches = bindings.items.where((Json entry) => entry['map'] == loadKey(path));
    final Json? current =
        matches.where((Json entry) => entry['key'] == ui.binding).firstOrNull ?? matches.firstOrNull;
    ui.binding = '${current?['key'] ?? IrisImageMapBinding.key}';
    if (ui.file != path && current != null && colorApplications.contains(current['application'])) {
      ui.channel = current['application'] as String;
    }
    ui.load(pack, path, doc, bindings, current);
    return (bindings, current);
  }

  void sampleImage(ImagePreview world) {
    final ui = imageUI;
    final request = NoiseRequest(
      path,
      size: 480,
      x: world.center.x.round(),
      z: world.center.z.round(),
      span: (world.step * world.size).clamp(4, 65536).toDouble(),
    );
    generateView<Float32List>(
      (report) => renderTool(
        NoiseTool(seed, request),
        report,
        () => host.noise(pack, seed, request, report: report),
      ),
      (samples) {
        if (ui.preview != world || path != request.path) return;
        ui.sampleGrid = request;
        ui.sample = NoiseGrid(samples, request.size);
        ui.sampleImage = ui.sample!.image(
          colours: world.field.heights
              ? NoiseColours.terrain
              : NoiseColours.grayscale,
        );
      },
    );
  }

  /// The pixels of the source and where they land in the world. [choose] gets the color of a
  /// pressed pixel.
  Widget imageScene(
    double h,
    Json? doc, {
    List<Widget> tools = const <Widget>[],
    void Function(int? color)? choose,
  }) {
    final ui = imageUI,
        source = ui.source,
        field = ui.field,
        world = ui.preview;
    final String raw = rawImage(doc);
    void read(int i, int j, {PlanePoint? location}) {
      if (source == null) return;
      final inside = i >= 0 && i < source.width && j >= 0 && j < source.height;
      final rgb = inside ? source.rgb(i, j) : null;
      final sample =
          location ?? field?.placement.world(i.toDouble(), j.toDouble());
      var result = inside ? 'Pixel $i, $j   ${rgbKey(rgb!)}' : 'Outside image';
      if (inside) result += '   α ${source.opacity(i, j).toStringAsFixed(3)}';
      if (field != null && sample != null) {
        final x = sample.x, z = sample.z;
        result += '   X ${x.toStringAsFixed(2)}  Z ${z.toStringAsFixed(2)}';
        try {
          result += field.categorical
              ? '   ${field.target(x, z) ?? 'Unassigned'}'
              : field.heights
              ? '   Y ${field.height(x, z).toStringAsFixed(2)}'
              : '   Weight ${field.sample(x, z).toStringAsFixed(3)}';
          if (world != null && world.masks.layers.isNotEmpty) {
            result += '   Mask ${world.masks.weight(x, z).toStringAsFixed(3)}';
          }
        } on FormatException catch (e) {
          result += '   ${e.message}';
        }
      }
      setState(() {
        ui.readout = result;
        choose?.call(rgb);
      });
    }

    Widget sourceArea(double width) {
      if (source == null) return hint('No image');
      final factor = math.min(
        width / source.width,
        math.min(440.0, h * .57) / source.height,
      );
      return TerrainFrame.still(PngImage(source.bytes),source.height*factor,'Source pixels',raw,
        pick:(u,v)=>read((u*source.width).floor(),(v*source.height).floor())).widget();
    }

    Widget resultArea(double width) {
      if (world == null || field == null) {
        return hint('Choose a compatible type.');
      }
      final side = math.min(width, math.min(440.0, h * .57));
      return Center(
        child: Surface(
          world.pixels,
          side,
          side,
          'World sampling',
          pick: (x, y) {
            final p = world.worldAt(x / side, y / side);
            final pt = field.placement.image(p.x, p.z);
            read(pt.x.floor(), pt.z.floor(), location: p);
          },
          drag: (x, z) => setState(() {
            ui.x -= x * world.step * world.size / side;
            ui.z -= z * world.step * world.size / side;
          }),
          wheel: (delta) => setState(
            () => ui.zoom = (ui.zoom * (delta > 0 ? .8 : 1.25)).clamp(.125, 64),
          ),
        ).widget(),
      );
    }

    return inset(
      stack([
        previewToolbar([
          if (world != null && !world.field.categorical && canSampleTools)
            action(
              'Sample with Iris',
              generating ? null : () => sampleImage(world),
              primary: true,
            ),
          ...tools,
          if (source != null)
            tool(
              'Save source',
              () => run(() async {
                await host.save(raw.split('/').last, source.bytes);
              }),
            ),
          if (world != null)
            tool(
              'Save interpretation',
              () => run(() async {
                await host.save(
                  '${loadKey(path).split("/").last}-world.png',
                  world.pixels.png(),
                );
              }),
              icon: ArcaneIcon.download,
            ),
          if (world != null && !world.field.categorical) ?needsIris(),
        ]),
        if (viewError.isNotEmpty) hint(viewError),
        if (ui.issue.isNotEmpty) hint(ui.issue),
        if (source != null) ...[
          label(
            '${nameOf(raw).title}   ·   ${source.width} × ${source.height}   ·   ${source.depth}-bit ${source.layout}',
            muted: true,
            wrap: true,
            size: 12,
          ),
          LayoutBuilder(
            builder: (_, bounds) {
              final w = bounds.maxWidth;
              final compact = w < 490 || world == null;
              final width = compact ? w : (w - 10) / 2;
              final children = [
                stack([heading('Source pixels'), sourceArea(width)], gap: 5),
                if (world != null)
                  stack([heading('World sampling'), resultArea(width)], gap: 5),
              ];
              return compact
                  ? stack(children)
                  : Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 10,
                      children: [for (final c in children) Expanded(child: c)],
                    );
            },
          ),
          if (world != null)
            bar([
              tool(
                'Chunks',
                () => setState(() => ui.chunks = !ui.chunks),
                active: ui.chunks,
              ),
              tool(
                'Regions grid',
                () => setState(() => ui.regions = !ui.regions),
                active: ui.regions,
              ),
              tool(
                'World boundary',
                () => setState(() => ui.border = !ui.border),
                active: ui.border,
              ),
              tool('Reset view', () => setState(ui.reset)),
            ]),
          if (ui.sampleGrid case final grid?) ...[
            rule(),
            bar([
              heading('Iris samples'),
              hint('X ${grid.x}   Z ${grid.z}   ${grid.span.round()} blocks'),
              tool(
                'Close samples',
                () => setState(ui.clearSample),
                icon: ArcaneIcon.x,
              ),
            ]),
            hint(
              'Normalized source before masks and overlays   ·   ${ui.sample!.min.toStringAsFixed(4)} – ${ui.sample!.max.toStringAsFixed(4)}',
            ),
            TerrainFrame.still(ui.sampleImage!,math.min(360, h * .42),
              'Iris normalized source',path).widget(),
          ],
          if (ui.readout.isNotEmpty) label(ui.readout, mono: true, size: 12, wrap: true),
          if (field != null) ...[
            rule(),
            if (field.categorical)
              hint(
                '${counted(field.legend.length, 'legend entry', 'legend entries')}   ·   ${counted(field.unknown, 'unknown pixel')}   ·   ${field.conflicts} ambiguous',
              )
            else if (field.heights)
              hint(
                'Y ${field.min} to ${field.max}   ·   offset ${field.shift}',
              ),
            hint(
              '${field.sampling}   ·   ${field.bounds}   ·   ${field.placement.scale} blocks/pixel',
            ),
            for (final message in field.diagnostics)
              label(
                message,
                color: paint.warning,
                wrap: true,
                size: 12,
              ),
          ],
          if (doc == null)
            for (final String map in <String>{
              for (final Link link in index.usedBy[raw] ?? const <Link>[]) link.from,
            })
              rowItem(nameOf(map).title, () => follow(map), leading: fileIcon(map), tip: map),
        ],
      ], gap: 8),
    );
  }
}
