part of 'studio.dart';

String _fileOf(String snippet) => snippet.endsWith('.json') ? snippet : '$snippet.json';

List<dynamic> _blocksOf(Json? layer) => layer?['palette'] is List ? layer!['palette'] as List<dynamic> : const <dynamic>[];

/// The materials of a file as a cross-section. Changes come in from the editor.
extension _PalettePicture on _Studio {
  Widget palettePicture(double w, double h) {
    final _Materials shown = openMaterials(pack.read(path));
    return splitView(
      w,
      h,
      paletteScene(h, shown),
      materialFacts(shown),
      width: 302,
      id: 'palette-$path-${shown.channel}-${shown.layer}',
      keepScene: true,
    );
  }

  /// What the chosen layer is made of.
  Widget materialFacts(_Materials shown) {
    final Json? layer = shown.layers.isEmpty ? null : resolveMaterial(pack, shown.layers[shown.layer]);
    final List<Json> blocks = <Json>[
      for (final Object? entry in _blocksOf(layer))
        if (resolveMaterial(pack, entry) case final Json block) block,
    ];
    final int total = blocks.fold<int>(0, (int sum, Json block) => sum + weightOf(block));
    final Json usual = shown.thickness ? IrisBiomePaletteLayer.style : IrisMaterialPalette.style;
    Widget fact(String name, String value) => Row(
      spacing: 6,
      children: <Widget>[
        SizedBox(width: 98, child: label(name, size: 12, muted: true)),
        Expanded(child: label(value, size: 12)),
      ],
    );
    return stack(<Widget>[
      heading(shown.multiple ? 'Layer ${shown.layer + 1}' : shown.channels[shown.channel]!),
      if (layer != null) ...<Widget>[
        if (shown.thickness)
          fact('Thickness', _thickness(layer)),
        fact('Zoom', '${layer['zoom'] ?? plain(shown.thickness ? IrisBiomePaletteLayer.zoom : IrisMaterialPalette.zoom)}'),
        fact('Noise', summary(layer['style'] ?? usual)),
        rule(),
        for (final Json block in blocks)
          rowItem(
            blockWithState(block),
            () => inspectBlock(blockWithState(block)),
            text: blockName(blockWithState(block)),
            leading: blockIcon(blockWithState(block), 30),
            height: 36,
            trailing: label('${(weightOf(block) * 100 / math.max(1, total)).toStringAsFixed(1)}%', size: 11, muted: true),
          ),
      ],
    ], gap: 7);
  }

  String _thickness(Json layer) {
    final Object low = layer['minHeight'] ?? IrisBiomePaletteLayer.minHeight;
    final Object high = layer['maxHeight'] ?? IrisBiomePaletteLayer.maxHeight;
    return '$low${high == low ? '' : '–$high'} ${low == 1 && high == 1 ? 'block' : 'blocks'}';
  }

  /// Samples the channel that is chosen in [doc].
  _Materials openMaterials(Json doc) {
    final ui = paletteUI;
    final channels = switch (fileType) {
      'biomes' => _biomeChannels,
      'dimensions' => _dimensionChannels,
      _ => const {'': 'Palette'},
    };
    final channel = channels.containsKey(ui.channel)
        ? ui.channel
        : channels.keys.first;
    final multiple = const [
      'layers',
      'seaLayers',
      'caveCeilingLayers',
    ].contains(channel);
    final thickness =
        fileType == 'biomes' || fileType == 'snippet/biome-palette';
    final layers = layersFor(doc, channel);
    final layerIndex = ui.layer
        .clamp(0, math.max(0, layers.length - 1))
        .toInt();
    final String signature = jsonEncode(<dynamic>[
      path,
      channel,
      layers,
      seed,
      ui.salt,
      if (ui.solo) layerIndex,
    ]);
    final int? solo = ui.solo ? layerIndex : null;
    final Object subject = (path, channel);
    if (ui.subject != subject) {
      ui.subject = subject;
      ui.sketch.close();
      ui.sketch = LatestSketch<BlockSketch>();
      ui.sample = null;
    }
    if (ui.signature != signature || ui.pack != pack && ui.sketch.inputs?.matches(pack) != true) {
      final Pack source = pack;
      final int worldSeed = seed + ui.salt;
      final BlockRequest request = BlockRequest.layers(layers, channel: channel, layer: solo);
      ui.sketch.ask(() => sketches.blocks(source, worldSeed, request), (BlockSketch sample) {
        if (!mounted) return;
        setState(() {
          ui.sample = sample;
          ui.error = '';
          ui.problem = null;
        });
        heard('Palette $subject', source);
      }, (Object problem) {
        if (!mounted) return;
        setState(() {
          ui.sample = null;
          ui.error = problemText(problem);
          ui.problem = problem is NoiseProblem ? problem : null;
        });
        heard('Palette $subject', source, ui.error, ui.problem);
      });
    }
    ui
      ..pack = pack
      ..signature = signature;
    if (ui.sample case final BlockSketch sample?) {
      final String target = path;
      final int salt = ui.salt;
      toolModel.bind(pack, seed, 'Palette cross-section', sample.model, (Pack source, int worldSeed) async {
        final List<dynamic> stack = layersFor(source.read(target), channel);
        final BlockRequest request = BlockRequest.layers(stack, channel: channel, layer: solo);
        return (await sketches.blocks(source, worldSeed + salt, request).result).model;
      }, kind: 'palette', sketch: true);
    }
    return (
      channels: channels,
      channel: channel,
      multiple: multiple,
      thickness: thickness,
      layers: layers,
      layer: layerIndex,
    );
  }

  Widget paletteScene(double h, _Materials shown, {List<Widget> tools = const <Widget>[]}) {
    final _PaletteState ui = paletteUI;
    final (:String channel, :bool thickness, :List<dynamic> layers, layer: int layerIndex, channels: _, multiple: _) = shown;
    final BlockSketch? sample = ui.sample;
    Widget layerRow(int i) {
      final entry = resolveMaterial(pack, layers[i]);
      final list = entry?['palette'];
      return _Press(
        'Layer ${i + 1}',
        () => setState(() => ui.layer = i),
        fill: true,
        height: 46,
        active: i == layerIndex,
        child: Row(
          spacing: 6,
          children: [
            label('${i + 1}', muted: true, size: 12),
            if (list is List)
              for (final item in list.take(3))
                if (resolveMaterial(pack, item) case final Json block)
                  blockIcon(blockWithState(block), 34),
            Expanded(
              child: label(
                entry == null
                    ? 'Missing layer'
                    : layers[i] is String
                    ? nameOf(_fileOf(layers[i] as String)).title
                    : summary(list),
                size: 12,
              ),
            ),
            if (thickness)
              label(_thickness(entry ?? const <String, dynamic>{}), muted: true, size: 11),
          ],
        ),
      );
    }

    return inset(
      stack([
        bar([
          for (final entry in shown.channels.entries)
            tool(
              entry.value,
              () => setState(() => ui.select(entry.key)),
              active: entry.key == channel,
              tab: true,
            ),
        ], gap: 2),
        if (sample == null)
          ui.error.isEmpty ? _RegionLoader('Sampling…', math.max(172.0, h * .49)) : problemLine(ui.error, ui.problem)
        else if (sample.model.voxels.isNotEmpty)
          if (!previewDetached) toolModel.preview(this, math.max(172.0, h * .49)) else const SizedBox.shrink()
        else
          SizedBox(
            height: 140,
            child: Center(
              child: hint('No material'),
            ),
          ),
        bar([
          if (layers.length > 1)
            tool(
              'Only this layer',
              () => setState(() => ui.solo = !ui.solo),
              active: ui.solo,
            ),
          tool('Resample', () => setState(() => ui.salt++),icon:ArcaneIcon.repeat),
        ]),
        hint('Sketch   ·   seed ${seed + ui.salt}'),
        if (sample != null && sample.unresolved.isNotEmpty)
          hint('Unresolved material references · ${sample.unresolved.length}'),
        rule(),
        bar([
          heading(shown.channels[channel]!),
          ...tools,
        ]),
        for (var i = 0; i < layers.length; i++) layerRow(i),
      ], gap: 5),
      x: 14,
      y: 10,
    );
  }
}
